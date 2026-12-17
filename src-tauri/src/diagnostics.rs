use crate::adb::scan_devices;
use crate::engine::{EngineSource, EngineState};
use crate::session::{build_quality_args, AppState, MirrorConfig};
use regex::Regex;
use serde::Serialize;
use std::collections::VecDeque;
use std::sync::LazyLock;
use tauri::State;

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct FriendlyError {
    pub code: &'static str,
    pub message: &'static str,
    pub primary_action: &'static str,
    pub secondary_action: Option<&'static str>,
    pub can_copy_report: bool,
}

pub fn classify(raw: &str) -> FriendlyError {
    let text = raw.trim().to_ascii_lowercase();
    let has = |patterns: &[&str]| patterns.iter().any(|p| text.contains(p));
    let blocked = has(&[
        "os error 225",
        "windows defender",
        "windows security",
        "quarantin",
        "contains a virus",
    ]) || (text.contains("bundled")
        && has(&[
            "access denied",
            "access is denied",
            "permission denied",
            "os error 5)",
        ]))
        || text.lines().any(|line| {
            line.contains("scrcpy-server")
                && [
                    "missing",
                    "not found",
                    "does not exist",
                    "no such file",
                    "cannot",
                    "could not",
                    "failed",
                    "denied",
                    "inaccessible",
                    "not a regular file",
                ]
                .iter()
                .any(|p| line.contains(p))
        });
    let (code, message, primary_action) = if blocked {
        (
            "engine_blocked",
            "Mirroring engine was blocked by Windows Security.",
            "how_to_fix",
        )
    } else if has(&["unauthorized", "not authorized"]) {
        (
            "unauthorized",
            "Unlock your phone and tap Allow on the USB prompt.",
            "retry",
        )
    } else if text.is_empty()
        || text == "list of devices attached"
        || has(&[
            "no device",
            "no adb device",
            "could not find any adb device",
            "could not find adb device",
            "device not found",
            "no connected device",
        ])
        || (text.contains("device '") && text.contains("' not found"))
    {
        (
            "no_device",
            "Phone not detected. Check your USB cable, enable USB Debugging, or install the USB driver.",
            "setup_guide",
        )
    } else if has(&[
        "connection failed",
        "failed to connect",
        "cannot connect",
        "connection refused",
        "offline",
        "daemon",
        "adb conflict",
        "adb reverse",
        "reverse tunnel",
        "reverse-tunnel",
        "socket forward",
    ]) || text.lines().any(|line| {
        line.replace("[server]", "")
            .replace("scrcpy-server", "")
            .contains("server")
    }) {
        (
            "connection_stuck",
            "Connection blocked or stuck. Try resetting the connection.",
            "reset_connection",
        )
    } else {
        (
            "unknown",
            "Mirroring couldn't start. Try resetting the connection or copy the error details.",
            "reset_connection",
        )
    };
    FriendlyError {
        code,
        message,
        primary_action,
        secondary_action: (code == "no_device").then_some("retry"),
        can_copy_report: true,
    }
}

#[derive(Default, Clone)]
pub struct Diagnostics {
    pub attempts: Vec<&'static str>,
    lines: VecDeque<String>,
    terminal: Option<FriendlyError>,
}

impl Diagnostics {
    pub fn new(attempts: Vec<&'static str>) -> Self {
        Self {
            attempts,
            ..Self::default()
        }
    }
    pub fn push(&mut self, line: &str, target: &str) {
        if line.trim().is_empty() {
            return;
        }
        // A long stack trace must not evict a reason to suppress retries.
        let error = classify(line);
        if matches!(error.code, "unauthorized" | "no_device" | "engine_blocked") {
            self.terminal = Some(error);
        }
        let line = if line.contains("[server] INFO: Device:") {
            "[server] INFO: Device: <model-redacted>".to_owned()
        } else {
            sanitize(line, &[target])
        };
        if self.lines.len() == 40 {
            self.lines.pop_front();
        }
        self.lines.push_back(line.chars().take(2048).collect());
    }

    pub fn terminal_error(&self) -> Option<FriendlyError> {
        self.terminal.clone()
    }

    pub fn tail(&self, count: usize) -> String {
        self.lines
            .iter()
            .skip(self.lines.len().saturating_sub(count))
            .cloned()
            .collect::<Vec<_>>()
            .join("\n")
    }
}

fn sanitize(text: &str, serials: &[&str]) -> String {
    static HOME: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?i)(?:[a-z]:)?[\\/]+(?:users|home)[\\/]+[^\\/\r\n]+").unwrap()
    });
    static IP: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r"(?:[0-9]{1,3}\.){3}[0-9]{1,3}(:[0-9]+)?").unwrap());
    static CONTEXT: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(
            r#"(?i)(--serial[= ]|\bserial[:= ]+|\bdevice ['"]|\((?:usb|tcpip)\)\s+| -s )[^\s'"]+"#,
        )
        .unwrap()
    });
    static TOKEN: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"\b[a-zA-Z0-9_-]{7,}\b").unwrap());
    static ROW: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?m)^\s*\S+([ \t]+(?:device|unauthorized|offline|recovery|bootloader|sideload|no permissions)\b)").unwrap()
    });
    let mut clean = HOME.replace_all(text, "<home-redacted>").into_owned();
    clean = IP.replace_all(&clean, "<ip-redacted>").into_owned();
    for serial in serials.iter().filter(|s| !s.is_empty()) {
        clean = clean.replace(serial, "<serial-redacted>");
    }
    let clean = ROW.replace_all(&clean, "<serial-redacted>$1");
    let clean = CONTEXT.replace_all(&clean, "${1}<serial-redacted>");
    TOKEN
        .replace_all(&clean, |m: &regex::Captures| {
            let token = &m[0];
            if token.bytes().any(|b| b.is_ascii_digit()) {
                "<serial-redacted>".to_owned()
            } else {
                token.to_owned()
            }
        })
        .into_owned()
}

#[tauri::command]
pub async fn build_error_report(
    engine: State<'_, EngineState>,
    state: State<'_, AppState>,
    options: MirrorConfig,
) -> Result<String, String> {
    let engine = engine.inner().clone();
    let (diagnostics, target) = state.diagnostics();
    tauri::async_runtime::spawn_blocking(move || {
        let status = engine.active_status();
        let mode = match status.active_source {
            EngineSource::Bundled => "Built-in Engine",
            EngineSource::SystemPath => "System PATH",
            EngineSource::Unavailable => "Unavailable",
        };
        let scan = scan_devices(&engine);
        let mut devices = String::new();
        let mut serials = vec![
            target.as_deref().unwrap_or_default(),
            options.serial.as_deref().unwrap_or_default(),
        ];
        match &scan {
            Ok(list) if list.is_empty() => devices.push_str("No devices"),
            Ok(list) => {
                for device in list {
                    serials.push(&device.serial);
                    let state = match device.state.as_str() {
                        s @ ("device" | "offline" | "unauthorized" | "recovery" | "bootloader"
                        | "sideload" | "no permissions") => s,
                        _ => "unknown",
                    };
                    devices.push_str(&format!("<serial-redacted> {state}\n"));
                }
            }
            Err(err) => devices.push_str(classify(err).code),
        }
        // Only render typed switches and validated quality flags. Never include paths or targets.
        let quality = build_quality_args(options.quality, options.custom_quality.as_ref())
            .unwrap_or_default()
            .join(" ");
        let logs = sanitize(&diagnostics.tail(20), &serials);
        let version = |value: Option<String>| {
            value
                .filter(|s| {
                    s.starts_with(|c: char| c.is_ascii_digit())
                        && s.chars().all(|c| c.is_ascii_digit() || ".- ()".contains(c))
                })
                .unwrap_or_else(|| "unknown".into())
        };
        format!(
            concat!(
                "Mirandro {} ({} {})\nEngine: {}\nscrcpy: {}\nadb: {}\nADB devices:\n{}\n",
                "Options: {:?} {:?} {} dim={} stay_awake={} audio={} camera_audio={} ",
                "rotation={} flip={} record={}\nAttempts: {}\nLogs:\n{}"
            ),
            env!("CARGO_PKG_VERSION"),
            std::env::consts::OS,
            std::env::consts::ARCH,
            mode,
            version(status.scrcpy_version),
            version(status.adb_version),
            devices.trim_end(),
            options.mirror_mode,
            options.quality,
            quality,
            options.turn_screen_off,
            options.stay_awake,
            options.audio_enabled,
            options.camera_audio,
            options.camera_rotation,
            options.camera_flip,
            options.record_enabled,
            diagnostics.attempts.join(" -> "),
            logs
        )
    })
    .await
    .map_err(|_| "Could not build the error report.".to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_device_and_daemon_errors() {
        for (input, code, action) in [
            ("adb: device unauthorized", "unauthorized", "retry"),
            ("no devices/emulators found", "no_device", "setup_guide"),
            ("List of devices attached\n\n", "no_device", "setup_guide"),
            ("", "no_device", "setup_guide"),
            ("Could not find any ADB device", "no_device", "setup_guide"),
            ("ADB conflict", "connection_stuck", "reset_connection"),
            ("device offline", "connection_stuck", "reset_connection"),
            (
                "server version mismatch",
                "connection_stuck",
                "reset_connection",
            ),
            ("Connection failed", "connection_stuck", "reset_connection"),
            (
                "[server] ERROR: Unexpected codec",
                "unknown",
                "reset_connection",
            ),
        ] {
            let error = classify(input);
            assert_eq!(error.code, code);
            assert_eq!(error.primary_action, action);
            assert_eq!(
                error.secondary_action,
                (code == "no_device").then_some("retry")
            );
            assert!(error.can_copy_report);
        }
    }

    #[test]
    fn identifies_blocked_engines_without_matching_normal_server_push() {
        for input in [
            "Windows Defender",
            "os error 225",
            "Bundled scrcpy-server missing",
            "cannot stat scrcpy-server: No such file",
            "Bundled engine: Access is denied.",
            "scrcpy-server integrity check failed",
        ] {
            let error = classify(input);
            assert_eq!(error.code, "engine_blocked");
            assert_eq!(error.primary_action, "how_to_fix");
        }
        assert_eq!(
            classify("scrcpy-server: 1 file pushed\nERROR: unauthorized").code,
            "unauthorized"
        );
    }

    #[test]
    fn log_tail_is_bounded_by_lines_and_characters() {
        let mut d = Diagnostics::default();
        for i in 0..60 {
            d.push(&i.to_string(), "");
        }
        assert_eq!(d.lines.len(), 40);
        assert_eq!(d.tail(20).lines().next(), Some("40"));
        d.push(&"é".repeat(4000), "");
        assert_eq!(d.lines.back().unwrap().chars().count(), 2048);
    }

    #[test]
    fn terminal_failure_survives_ring_eviction() {
        let mut logs = Diagnostics::default();
        logs.push("device unauthorized", "");
        for _ in 0..41 {
            logs.push("adb reverse failed", "");
        }
        assert_eq!(logs.terminal_error().unwrap().code, "unauthorized");
    }

    #[test]
    fn redacts_identifiers_in_report_logs() {
        let lan = [192, 168, 7, 42].map(|x| x.to_string()).join(".");
        let vpn = [100, 90, 80, 70].map(|x| x.to_string()).join(".");
        let home = ["", "Users", "alice", "folder"].join("/");
        let logs = format!(
            r"R5CT123EXAMPLE offline
{lan}:5555 {vpn}
{home} C:\Users\alice\scrcpy
--serial=EXAMPLE device 'xyz' unauthorized
short device"
        );
        let clean = sanitize(&logs, &["short"]);
        for private in [
            "R5CT123EXAMPLE",
            &lan,
            &vpn,
            "alice",
            "EXAMPLE",
            "xyz",
            "short",
        ] {
            assert!(!clean.contains(private), "{clean}");
        }
        assert_eq!(clean.matches("<ip-redacted>").count(), 2);
        assert_eq!(clean.matches("<home-redacted>").count(), 2);
        assert!(clean.contains("<serial-redacted> offline"));
        assert!(clean.contains("unauthorized"));
    }
}
