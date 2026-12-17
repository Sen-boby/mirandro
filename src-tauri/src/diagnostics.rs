use crate::adb::{looks_like_wifi_serial, AdbDevice};
use crate::engine::{EngineSource, EngineStatus};
use crate::session::{build_quality_args, MirrorConfig};
use regex::Regex;
use serde::Serialize;
use std::collections::VecDeque;
use std::sync::{Arc, LazyLock, Mutex};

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
    let stuck = (
        "connection_stuck",
        "Connection blocked or stuck. Try resetting the connection.",
        "reset_connection",
    );
    let (code, message, primary_action) = if text.contains("offline") {
        stuck
    } else if blocked {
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
            "select an adb device",
            "no authorized device",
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
        stuck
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

pub type DeviceScan = Result<Vec<AdbDevice>, String>;

fn device_summary(scan: &DeviceScan, target: &str) -> String {
    match scan {
        Err(err) => format!("Scan failed ({})", classify(err).code),
        Ok(list) if list.is_empty() => "No devices".into(),
        Ok(list) => list
            .iter()
            .map(|device| {
                let state = match device.state.as_str() {
                    s @ ("device" | "offline" | "unauthorized" | "recovery" | "bootloader"
                    | "sideload" | "no permissions") => s,
                    _ => "unknown",
                };
                let selected = if device.serial == target {
                    " (selected)"
                } else {
                    ""
                };
                format!("<serial-redacted> {state}{selected}")
            })
            .collect::<Vec<_>>()
            .join("\n"),
    }
}

fn options_summary(options: &MirrorConfig) -> String {
    let transport = match options
        .serial
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(serial) if looks_like_wifi_serial(serial) => "Wi-Fi",
        Some(_) => "USB",
        None if options
            .wifi_host
            .as_deref()
            .is_some_and(|s| !s.trim().is_empty()) =>
        {
            "Wi-Fi"
        }
        None => "No target",
    };
    // Only typed switches and validated flags, never the original command or recording path.
    let quality = build_quality_args(options.quality, options.custom_quality.as_ref())
        .map(|flags| flags.join(" "))
        .unwrap_or_else(|_| "invalid quality".into());
    format!("{transport} {:?} {:?} {quality} dim={} stay_awake={} audio={} camera_audio={} rotation={} flip={} record={}",
        options.mirror_mode, options.quality, options.turn_screen_off, options.stay_awake,
        options.audio_enabled, options.camera_audio, options.camera_rotation, options.camera_flip,
        options.record_enabled || options.record_path.is_some())
}

#[derive(Default, Clone)]
struct LogBuffer(VecDeque<String>);

impl LogBuffer {
    fn append(&mut self, line: &str) {
        if self.0.len() == 40 {
            self.0.pop_front();
        }
        self.0.push_back(line.chars().take(2048).collect());
    }

    fn tail(&self, count: usize) -> String {
        self.0
            .iter()
            .skip(self.0.len().saturating_sub(count))
            .cloned()
            .collect::<Vec<_>>()
            .join("\n")
    }
}

#[derive(Default, Clone)]
pub struct Diagnostics {
    attempts: VecDeque<String>,
    logs: LogBuffer,
    failure: Option<(FriendlyError, String)>,
}

impl Diagnostics {
    pub fn start(&mut self, config: &MirrorConfig) {
        self.record_step(format!("Pre-launch: {}", options_summary(config)));
    }

    // Never accept raw command arguments or stderr in the attempt history.
    pub fn attempt(&mut self, step: &'static str) {
        self.record_step(step.to_owned());
    }

    fn record_step(&mut self, step: String) {
        if self.attempts.len() == 16 {
            self.attempts.pop_front();
        }
        self.logs.append(&step);
        self.attempts.push_back(step);
    }

    pub fn fail(&mut self, error: &FriendlyError, reason: &str, target: &str, scan: &DeviceScan) {
        let mut serials = vec![target];
        if let Ok(devices) = scan {
            serials.extend(devices.iter().map(|d| d.serial.as_str()));
        }
        for line in reason.lines().filter(|line| !line.trim().is_empty()) {
            self.logs.append(&sanitize(line, &serials));
        }
        self.record_step(format!("Failed ({})", error.code));
        self.logs.append(error.message);
        self.failure = Some((error.clone(), device_summary(scan, target)));
    }
}

// Only output from the current child may influence fallback decisions. The report
// retains the earlier checks and retries even after a fresh child is launched.
#[derive(Default)]
pub struct ProcessLog {
    report: Arc<Mutex<Diagnostics>>,
    lines: LogBuffer,
    terminal: Option<FriendlyError>,
}

impl ProcessLog {
    pub fn new(report: Arc<Mutex<Diagnostics>>) -> Self {
        Self {
            report,
            ..Self::default()
        }
    }

    pub fn push(&mut self, line: &str, target: &str) {
        if line.trim().is_empty() {
            return;
        }
        let error = classify(line);
        if (self.terminal.is_none()
            && matches!(error.code, "unauthorized" | "no_device" | "engine_blocked"))
            || (error.code == "connection_stuck" && line.to_ascii_lowercase().contains("offline"))
        {
            self.terminal = Some(error);
        }
        let line = if line.contains("[server] INFO: Device:") {
            "[server] INFO: Device: <model-redacted>".to_owned()
        } else {
            sanitize(line, &[target])
        };
        self.lines.append(&line);
        self.report
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .logs
            .append(&line);
    }

    pub fn terminal_error(&self) -> Option<FriendlyError> {
        self.terminal.clone()
    }

    pub fn tail(&self, count: usize) -> String {
        self.lines.tail(count)
    }
}

fn sanitize(text: &str, serials: &[&str]) -> String {
    static HOME: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?i)(?:[a-z]:)?[\\/]+(?:users|home)[\\/]+[^\\/\r\n]+").unwrap()
    });
    // Omit the whole path, including filenames and directory names with spaces.
    static PATH: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r#"(?im)(^|[\s'"(=:>])(?:[a-z]:[\\/]|[\\/]|~[/\\])[^<"'\r\n]*"#).unwrap()
    });
    static IPV6: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?i)\[?(?:[0-9a-f]{0,4}:){2,}[0-9a-f]{0,4}(?:%[\w.-]+)?\]?(?::[0-9]+)?")
            .unwrap()
    });
    static IP: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r"(?:[0-9]{1,3}\.){3}[0-9]{1,3}(:[0-9]+)?").unwrap());
    static CONTEXT: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(
            r#"(?i)(--(?:serial|tcpip)[= ]|\bserial[:= ]+|\bdevice ['"]|\((?:usb|tcpip)\)\s+| -s )[^\s'"]+"#,
        )
        .unwrap()
    });
    static TOKEN: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"\b[a-zA-Z0-9_-]{7,}\b").unwrap());
    static ROW: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?m)^\s*\S+([ \t]+(?:device|unauthorized|offline|recovery|bootloader|sideload|no permissions)\b)").unwrap()
    });
    let mut clean = HOME.replace_all(text, "<home-redacted>").into_owned();
    clean = PATH.replace_all(&clean, "$1<path-redacted>").into_owned();
    clean = IP.replace_all(&clean, "<ip-redacted>").into_owned();
    clean = IPV6.replace_all(&clean, "<ip-redacted>").into_owned();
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

pub fn build_error_report(
    diagnostics: &Diagnostics,
    status: EngineStatus,
    scan: &DeviceScan,
    options: &MirrorConfig,
) -> String {
    let mode = match status.active_source {
        EngineSource::Bundled => "Built-in Engine",
        EngineSource::SystemPath => "System PATH",
        EngineSource::Unavailable => "Unavailable",
    };
    let mut serials = vec![options.serial.as_deref().unwrap_or_default()];
    if let Ok(devices) = scan {
        serials.extend(devices.iter().map(|d| d.serial.as_str()));
    }
    let logs = sanitize(&diagnostics.logs.tail(20), &serials);
    let (error, devices) = match &diagnostics.failure {
        Some((error, devices)) => (
            format!("{}: {}", error.code, error.message),
            devices.as_str(),
        ),
        None => ("No failure recorded".into(), "Unavailable"),
    };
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
            "Mirandro {} ({} {})\nEngine: {}\nscrcpy: {}\nadb: {}\n",
            "Error: {}\nADB devices at failure:\n{}\nADB devices:\n{}\n",
            "Options: {}\nAttempts: {}\nLogs:\n{}"
        ),
        env!("CARGO_PKG_VERSION"),
        std::env::consts::OS,
        std::env::consts::ARCH,
        mode,
        version(status.scrcpy_version),
        version(status.adb_version),
        error,
        devices,
        device_summary(scan, ""),
        options_summary(options),
        diagnostics
            .attempts
            .iter()
            .cloned()
            .collect::<Vec<_>>()
            .join(" -> "),
        logs
    )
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
            ("offline", "connection_stuck", "reset_connection"),
            (
                "Failed to push scrcpy-server: device offline",
                "connection_stuck",
                "reset_connection",
            ),
            (
                "adb: device offline\nNo device detected",
                "connection_stuck",
                "reset_connection",
            ),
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
        let mut d = ProcessLog::default();
        for i in 0..60 {
            d.push(&i.to_string(), "");
        }
        assert_eq!(d.lines.0.len(), 40);
        assert_eq!(d.tail(20).lines().next(), Some("40"));
        d.push(&"é".repeat(4000), "");
        assert_eq!(d.lines.0.back().unwrap().chars().count(), 2048);
    }

    #[test]
    fn retries_keep_the_report_but_isolate_fallback_classification() {
        let history = Arc::new(Mutex::new(Diagnostics::default()));
        let mut first = ProcessLog::new(history.clone());
        first.push("adb reverse failed", "");
        let mut second = ProcessLog::new(history.clone());
        second.push("device offline", "");
        assert!(!second.tail(40).contains("reverse"));
        assert!(history.lock().unwrap().logs.tail(20).contains("reverse"));
        second.push("No devices found", "");
        for _ in 0..41 {
            second.push("trace", "");
        }
        assert_eq!(second.terminal_error().unwrap().code, "connection_stuck");
    }

    #[test]
    fn terminal_failure_survives_ring_eviction() {
        let mut logs = ProcessLog::default();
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
            "folder",
            "scrcpy",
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
