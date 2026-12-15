use crate::adb::{probe_tcp_blocking, validate_serial, TCP_PROBE_TIMEOUT};
use crate::process::{
    self, locate_binary, resolve_binary, run_command_with_timeout, CommandOutput,
};
use crate::session::{
    build_quality_args, extract_error_line, resolve_target, terminate_child_slot_gracefully,
    MirrorConfig,
};
use serde::{Deserialize, Serialize};
use std::ffi::OsStr;
use std::io::{BufRead, BufReader, Read};
use std::process::Child;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};
use tauri::State;

pub const PROTECTED_VPN_PACKAGE: &str = "com.tailscale.ipn";

const ADB_LIST_PACKAGES_TIMEOUT: Duration = Duration::from_secs(10);
const LAUNCH_STARTUP_CHECK_WINDOW: Duration = Duration::from_millis(280);
const LAUNCH_STARTUP_POLL: Duration = Duration::from_millis(35);
const REAPER_POLL_INTERVAL: Duration = Duration::from_millis(250);

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct LaunchAppResult {
    pub package_name: String,
    pub target: String,
    pub pid: u32,
    pub message: String,
}

type TrackedChild = Arc<Mutex<Option<Child>>>;

#[derive(Clone, Default)]
pub struct AppsState {
    children: Arc<Mutex<Vec<TrackedChild>>>,
}

impl AppsState {
    pub fn new() -> Self {
        Self {
            children: Arc::new(Mutex::new(Vec::new())),
        }
    }

    fn register(&self, child: TrackedChild) {
        let mut guard = self.children.lock().unwrap_or_else(|e| e.into_inner());
        guard.retain(|slot| slot.lock().map(|c| c.is_some()).unwrap_or(false));
        guard.push(child);
    }

    fn unregister(&self, child: &TrackedChild) {
        let mut guard = self.children.lock().unwrap_or_else(|e| e.into_inner());
        guard.retain(|slot| !Arc::ptr_eq(slot, child));
    }

    /// Gracefully terminate any tracked virtual display `scrcpy` windows on app exit.
    pub fn shutdown_blocking(&self) {
        let active: Vec<TrackedChild> = {
            let mut guard = self.children.lock().unwrap_or_else(|e| e.into_inner());
            std::mem::take(&mut *guard)
        };

        for slot in active {
            terminate_child_slot_gracefully(&slot);
        }
    }
}

pub fn is_protected_package(package_name: &str) -> bool {
    package_name.trim().eq_ignore_ascii_case(PROTECTED_VPN_PACKAGE)
}

/// Validate an Android package name for safe use with `scrcpy --start-app=<pkg>`.
///
/// Explicitly rejects flag prefixes (`-`), scrcpy force-stop/search prefixes (`+`, `?`),
/// whitespace, and control characters.
pub fn validate_package_name(raw: &str) -> Result<String, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("Package name cannot be empty.".to_string());
    }
    if trimmed.starts_with('-') || trimmed.starts_with('+') || trimmed.starts_with('?') {
        return Err("Package name cannot start with '-', '+', or '?'.".to_string());
    }
    if !trimmed.contains('.')
        || trimmed.starts_with('.')
        || trimmed.ends_with('.')
        || trimmed.contains("..")
    {
        return Err("Invalid Android package name format.".to_string());
    }
    if !trimmed
        .chars()
        .all(|c| c.is_ascii_alphanumeric() || c == '.' || c == '_')
    {
        return Err("Package name contains invalid characters.".to_string());
    }
    Ok(trimmed.to_string())
}

/// Parse stdout from `adb shell pm list packages -3`, returning deduplicated package names
/// sorted alphabetically.
pub fn parse_pm_list_packages(output: &str) -> Vec<String> {
    let mut packages: Vec<String> = output
        .lines()
        .filter_map(|raw_line| {
            let line = raw_line.trim();
            let pkg = line.strip_prefix("package:")?.trim();
            validate_package_name(pkg).ok()
        })
        .collect();

    packages.sort_by(|a, b| {
        a.to_ascii_lowercase()
            .cmp(&b.to_ascii_lowercase())
            .then_with(|| a.cmp(b))
    });
    packages.dedup();
    packages
}

/// Build validated `scrcpy` CLI arguments to launch an Android app in its own virtual display.
pub fn build_virtual_display_args(
    config: &MirrorConfig,
    package_name: &str,
) -> Result<Vec<String>, String> {
    let valid_package = validate_package_name(package_name)?;
    let target = resolve_target(config)?;

    if is_protected_package(&valid_package) && target.telemetry_target.is_wifi() {
        return Err(format!(
            "Launching {PROTECTED_VPN_PACKAGE} in a virtual display over a remote/Wi-Fi session is blocked to protect your active VPN connection."
        ));
    }

    let quality_flags = build_quality_args(config.quality, config.custom_quality.as_ref())?;

    let mut args = Vec::with_capacity(12);
    args.push(target.flag);
    args.push("--new-display".to_string());
    args.push(format!("--start-app={valid_package}"));
    args.extend(quality_flags);

    if config.stay_awake {
        args.push("--stay-awake".to_string());
    }
    if !config.audio_enabled {
        args.push("--no-audio".to_string());
    }

    args.push(format!("--window-title=Mirandro · {valid_package}"));
    args.push("--pause-on-exit=false".to_string());
    args.push("--no-terminal-title".to_string());

    Ok(args)
}

fn combined_output(output: &CommandOutput) -> String {
    let stdout = output.stdout.trim();
    let stderr = output.stderr.trim();
    match (stdout.is_empty(), stderr.is_empty()) {
        (false, true) => stdout.to_string(),
        (true, false) => stderr.to_string(),
        (false, false) => format!("{stdout} ({stderr})"),
        (true, true) => String::new(),
    }
}

fn spawn_error_drainer<R: Read + Send + 'static>(
    reader: R,
    last_error: Arc<Mutex<Option<String>>>,
) {
    thread::spawn(move || {
        let buffered = BufReader::new(reader);
        for line_result in buffered.lines() {
            let Ok(line) = line_result else {
                break;
            };
            if let Some(detail) = extract_error_line(&line) {
                if let Ok(mut guard) = last_error.lock() {
                    *guard = Some(detail);
                }
            }
        }
    });
}

#[tauri::command]
pub async fn list_installed_apps(serial: String) -> Result<Vec<String>, String> {
    let clean_serial = validate_serial(&serial)?;

    tauri::async_runtime::spawn_blocking(move || {
        let adb = resolve_binary("adb");
        let output = run_command_with_timeout(
            &adb,
            [
                "-s",
                clean_serial.as_str(),
                "shell",
                "pm",
                "list",
                "packages",
                "-3",
            ],
            ADB_LIST_PACKAGES_TIMEOUT,
        )
        .map_err(|err| err.to_string())?;

        if !output.success {
            let details = combined_output(&output);
            return Err(if details.is_empty() {
                "Failed to query installed apps from device.".to_string()
            } else {
                format!("Failed to list installed apps: {details}")
            });
        }

        Ok(parse_pm_list_packages(&output.stdout))
    })
    .await
    .map_err(|err| format!("Installed apps query task failed: {err}"))?
}

#[tauri::command]
pub async fn launch_app_virtual_display(
    state: State<'_, AppsState>,
    config: MirrorConfig,
    package_name: String,
) -> Result<LaunchAppResult, String> {
    let apps_state = state.inner().clone();
    let valid_package = validate_package_name(&package_name)?;
    let target = resolve_target(&config)?;
    let args = build_virtual_display_args(&config, &valid_package)?;

    tauri::async_runtime::spawn_blocking(move || {
        if let Some((host, port)) = target.tcp_probe_target {
            let probe = probe_tcp_blocking(&host, port, TCP_PROBE_TIMEOUT);
            if !probe.reachable {
                return Err(probe.message);
            }
        }

        let scrcpy_bin = resolve_binary("scrcpy");
        let adb_bin = locate_binary("adb");
        let mut env_pairs: Vec<(&str, &OsStr)> = Vec::new();
        if let Some(ref adb_path) = adb_bin {
            env_pairs.push(("ADB", adb_path.as_os_str()));
        }

        let mut child = process::spawn_long_lived(&scrcpy_bin, &args, &env_pairs).map_err(|err| {
            if err.kind() == std::io::ErrorKind::NotFound {
                "scrcpy executable was not found on PATH.".to_string()
            } else {
                format!("Failed to launch virtual display: {err}")
            }
        })?;

        let pid = child.id();
        let last_error = Arc::new(Mutex::new(None::<String>));

        if let Some(stdout) = child.stdout.take() {
            spawn_error_drainer(stdout, Arc::clone(&last_error));
        }
        if let Some(stderr) = child.stderr.take() {
            spawn_error_drainer(stderr, Arc::clone(&last_error));
        }

        // Wait briefly to catch immediate startup errors (device offline, unsupported flag, etc.).
        let check_deadline = Instant::now() + LAUNCH_STARTUP_CHECK_WINDOW;
        while Instant::now() < check_deadline {
            match child.try_wait() {
                Ok(Some(status)) => {
                    thread::sleep(Duration::from_millis(50));
                    let captured = last_error.lock().ok().and_then(|g| g.clone());
                    if status.success() {
                        return Ok(LaunchAppResult {
                            package_name: valid_package.clone(),
                            target: target.label,
                            pid,
                            message: format!("Launched {valid_package}."),
                        });
                    }
                    let detail = captured.unwrap_or_else(|| match status.code() {
                        Some(code) => format!("scrcpy exited with status {code}."),
                        None => "scrcpy terminated unexpectedly.".to_string(),
                    });
                    return Err(format!("Failed to launch {valid_package}: {detail}"));
                }
                Ok(None) => thread::sleep(LAUNCH_STARTUP_POLL),
                Err(err) => {
                    let _ = child.kill();
                    let _ = child.wait();
                    return Err(format!("Failed to monitor virtual display process: {err}"));
                }
            }
        }

        let child_slot: TrackedChild = Arc::new(Mutex::new(Some(child)));
        apps_state.register(Arc::clone(&child_slot));

        let reaper_state = apps_state.clone();
        let reaper_slot = Arc::clone(&child_slot);
        thread::spawn(move || loop {
            let finished = {
                let mut slot = reaper_slot.lock().unwrap_or_else(|e| e.into_inner());
                match slot.as_mut() {
                    Some(proc_child) => match proc_child.try_wait() {
                        Ok(Some(_)) | Err(_) => {
                            slot.take();
                            true
                        }
                        Ok(None) => false,
                    },
                    None => true,
                }
            };
            if finished {
                reaper_state.unregister(&reaper_slot);
                break;
            }
            thread::sleep(REAPER_POLL_INTERVAL);
        });

        Ok(LaunchAppResult {
            package_name: valid_package.clone(),
            target: target.label,
            pid,
            message: format!("Launched {valid_package} in a virtual display."),
        })
    })
    .await
    .map_err(|err| format!("Virtual display launch task failed: {err}"))?
}

#[cfg(test)]
mod tests {
    use super::{
        build_virtual_display_args, is_protected_package, parse_pm_list_packages,
        validate_package_name, PROTECTED_VPN_PACKAGE,
    };
    use crate::session::{MirrorConfig, MirrorMode, QualityPreset};

    fn base_config() -> MirrorConfig {
        MirrorConfig {
            serial: Some("DEV00123456".to_string()),
            wifi_host: None,
            wifi_port: None,
            quality: QualityPreset::Balanced,
            custom_quality: None,
            mirror_mode: MirrorMode::Display,
            turn_screen_off: true,
            stay_awake: true,
            audio_enabled: true,
            record_enabled: false,
            record_dir: None,
            record_path: None,
        }
    }

    #[test]
    fn parses_and_sorts_pm_list_packages_output() {
        let sample = "\
\r\n\
package:org.mozilla.firefox\r\n\
package:com.whatsapp\r\n\
WARNING: linker noise line ignored\r\n\
package:com.spotify.music\r\n\
package:com.whatsapp\r\n\
package:com.android.vending\r\n\
package:com.tailscale.ipn\r\n\
package:\r\n\
package:invalid-no-dot\r\n\
";

        let parsed = parse_pm_list_packages(sample);
        assert_eq!(
            parsed,
            vec![
                "com.android.vending",
                "com.spotify.music",
                "com.tailscale.ipn",
                "com.whatsapp",
                "org.mozilla.firefox",
            ]
        );
    }

    #[test]
    fn validates_package_names_and_blocks_unsafe_prefixes() {
        assert_eq!(
            validate_package_name("  org.mozilla.firefox  ").as_deref(),
            Ok("org.mozilla.firefox")
        );
        assert_eq!(
            validate_package_name("com.example.my_app2").as_deref(),
            Ok("com.example.my_app2")
        );

        assert!(validate_package_name("").is_err());
        assert!(validate_package_name("firefox").is_err());
        assert!(validate_package_name("+com.tailscale.ipn").is_err());
        assert!(validate_package_name("?firefox").is_err());
        assert!(validate_package_name("--record=evil.mkv").is_err());
        assert!(validate_package_name("com.example;rm -rf /").is_err());
        assert!(validate_package_name("com..example").is_err());
    }

    #[test]
    fn builds_virtual_display_scrcpy_args_and_guards_vpn_over_wifi() {
        let usb_args = build_virtual_display_args(&base_config(), "org.mozilla.firefox")
            .expect("valid USB virtual display launch");
        assert_eq!(
            usb_args,
            vec![
                "--serial=DEV00123456",
                "--new-display",
                "--start-app=org.mozilla.firefox",
                "--max-size=1080",
                "--video-bit-rate=3M",
                "--max-fps=60",
                "--stay-awake",
                "--window-title=Mirandro · org.mozilla.firefox",
                "--pause-on-exit=false",
                "--no-terminal-title",
            ]
        );

        assert!(is_protected_package(PROTECTED_VPN_PACKAGE));
        assert!(!is_protected_package("org.mozilla.firefox"));

        // Launching com.tailscale.ipn over a Wi-Fi / remote target must be blocked.
        let wifi_config = MirrorConfig {
            serial: Some("198.51.100.42:5555".to_string()),
            ..base_config()
        };
        let blocked = build_virtual_display_args(&wifi_config, PROTECTED_VPN_PACKAGE);
        assert!(blocked.is_err());

        // Direct wifi_host target must also block com.tailscale.ipn.
        let direct_wifi = MirrorConfig {
            serial: None,
            wifi_host: Some("198.51.100.42".to_string()),
            wifi_port: Some(5555),
            ..base_config()
        };
        assert!(build_virtual_display_args(&direct_wifi, PROTECTED_VPN_PACKAGE).is_err());
    }
}
