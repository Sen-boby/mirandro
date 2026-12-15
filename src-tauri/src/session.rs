use crate::adb::{
    format_wifi_target, probe_tcp_blocking, split_host_port, validate_host_port, validate_serial,
    TCP_PROBE_TIMEOUT,
};
use crate::process::{self, locate_binary, resolve_binary};
use serde::{Deserialize, Serialize};
use std::ffi::OsStr;
use std::io::{BufRead, BufReader, Read};
use std::process::Child;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};
use tauri::{AppHandle, Emitter, State};

pub const SESSION_EVENT_NAME: &str = "mirandro://session-state";

const MONITOR_POLL_INTERVAL: Duration = Duration::from_millis(80);
const STOP_POLL_INTERVAL: Duration = Duration::from_millis(40);
const GRACEFUL_STOP_TIMEOUT: Duration = Duration::from_secs(3);
const LIVE_FALLBACK_DELAY: Duration = Duration::from_millis(1500);
const DEFAULT_ADB_TCP_PORT: u16 = 5555;

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum QualityPreset {
    Saver,
    Balanced,
    Sharp,
}

impl QualityPreset {
    pub fn scrcpy_args(self) -> [&'static str; 3] {
        match self {
            QualityPreset::Saver => ["--max-size=960", "--video-bit-rate=2M", "--max-fps=30"],
            QualityPreset::Balanced => ["--max-size=1080", "--video-bit-rate=3M", "--max-fps=60"],
            QualityPreset::Sharp => ["--max-size=1600", "--video-bit-rate=6M", "--max-fps=60"],
        }
    }
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum SessionStatus {
    Idle,
    Connecting,
    Live,
    Error,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct MirrorConfig {
    pub serial: Option<String>,
    pub wifi_host: Option<String>,
    pub wifi_port: Option<u16>,
    pub quality: QualityPreset,
    pub turn_screen_off: bool,
    pub stay_awake: bool,
    pub audio_enabled: bool,
    pub record_path: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct SessionSnapshot {
    pub status: SessionStatus,
    pub target: Option<String>,
    pub preset: Option<QualityPreset>,
    pub pid: Option<u32>,
    pub message: Option<String>,
    pub exit_code: Option<i32>,
}

impl SessionSnapshot {
    pub fn idle(message: Option<String>) -> Self {
        Self {
            status: SessionStatus::Idle,
            target: None,
            preset: None,
            pid: None,
            message,
            exit_code: None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct LaunchSpec {
    args: Vec<String>,
    target_label: String,
    tcp_probe_target: Option<(String, u16)>,
}

struct ActiveSession {
    session_id: u64,
    child: Arc<Mutex<Option<Child>>>,
    stop_requested: Arc<AtomicBool>,
}

struct SessionStateInner {
    next_session_id: u64,
    snapshot: SessionSnapshot,
    active: Option<Arc<ActiveSession>>,
}

#[derive(Clone)]
pub struct AppState {
    inner: Arc<Mutex<SessionStateInner>>,
}

impl AppState {
    pub fn new() -> Self {
        Self {
            inner: Arc::new(Mutex::new(SessionStateInner {
                next_session_id: 0,
                snapshot: SessionSnapshot::idle(None),
                active: None,
            })),
        }
    }

    pub fn snapshot(&self) -> SessionSnapshot {
        let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        guard.snapshot.clone()
    }

    /// Gracefully stop any running `scrcpy` child when the desktop app exits.
    pub fn shutdown_blocking(&self) {
        let _ = stop_active_session_blocking(self, None);
    }
}

impl Default for AppState {
    fn default() -> Self {
        Self::new()
    }
}

fn validate_record_path(path: &str) -> Result<String, String> {
    let trimmed = path.trim();
    if trimmed.is_empty() {
        return Err("Recording path cannot be empty.".to_string());
    }
    if trimmed.chars().any(|c| c == '\0' || c == '\r' || c == '\n') {
        return Err("Recording path contains invalid control characters.".to_string());
    }
    Ok(trimmed.to_string())
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct ResolvedTarget {
    flag: String,
    label: String,
    tcp_probe_target: Option<(String, u16)>,
}

fn resolve_target(config: &MirrorConfig) -> Result<ResolvedTarget, String> {
    let serial_trimmed = config
        .serial
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let wifi_host_trimmed = config
        .wifi_host
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());

    if let Some(serial) = serial_trimmed {
        let valid_serial = validate_serial(serial)?;
        let tcp_probe_target = split_host_port(&valid_serial);
        Ok(ResolvedTarget {
            flag: format!("--serial={valid_serial}"),
            label: valid_serial,
            tcp_probe_target,
        })
    } else if let Some(host) = wifi_host_trimmed {
        let port = config.wifi_port.unwrap_or(DEFAULT_ADB_TCP_PORT);
        let (clean_host, valid_port) = validate_host_port(host, port)?;
        let formatted = format_wifi_target(&clean_host, valid_port);
        Ok(ResolvedTarget {
            flag: format!("--tcpip={formatted}"),
            label: formatted,
            tcp_probe_target: Some((clean_host, valid_port)),
        })
    } else {
        Err("Select an ADB device or enter a Wi-Fi host and port before starting.".to_string())
    }
}

/// Build validated CLI arguments for `scrcpy` from a `MirrorConfig`.
pub fn build_scrcpy_args(config: &MirrorConfig) -> Result<Vec<String>, String> {
    let target = resolve_target(config)?;
    let mut args = Vec::with_capacity(12);
    args.push(target.flag);

    for flag in config.quality.scrcpy_args() {
        args.push(flag.to_string());
    }

    if config.turn_screen_off {
        args.push("--turn-screen-off".to_string());
    }
    if config.stay_awake {
        args.push("--stay-awake".to_string());
    }
    if !config.audio_enabled {
        args.push("--no-audio".to_string());
    }

    if let Some(raw_record_path) = config.record_path.as_deref() {
        let trimmed = raw_record_path.trim();
        if !trimmed.is_empty() {
            let valid_path = validate_record_path(trimmed)?;
            args.push(format!("--record={valid_path}"));
        }
    }

    args.push("--pause-on-exit=false".to_string());
    args.push("--no-terminal-title".to_string());

    Ok(args)
}

fn build_launch_spec(config: &MirrorConfig) -> Result<LaunchSpec, String> {
    let target = resolve_target(config)?;
    let args = build_scrcpy_args(config)?;

    Ok(LaunchSpec {
        args,
        target_label: target.label,
        tcp_probe_target: target.tcp_probe_target,
    })
}

fn line_indicates_live(line: &str) -> bool {
    let trimmed = line.trim();
    trimmed.contains("INFO: Texture:")
        || trimmed.contains("INFO: Renderer:")
        || trimmed.contains("[server] INFO: Device:")
        || trimmed.contains("INFO: Recording started")
}

fn extract_error_line(line: &str) -> Option<String> {
    let trimmed = line.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Some(rest) = trimmed.strip_prefix("ERROR:") {
        let detail = rest.trim();
        if !detail.is_empty() {
            return Some(detail.chars().take(240).collect());
        }
    }
    if trimmed.contains("[server] ERROR:") {
        if let Some((_, rest)) = trimmed.split_once("[server] ERROR:") {
            let detail = rest.trim();
            if !detail.is_empty() {
                return Some(detail.chars().take(240).collect());
            }
        }
    }
    None
}

fn spawn_output_watcher<R: Read + Send + 'static>(
    reader: R,
    saw_live: Arc<AtomicBool>,
    last_error: Arc<Mutex<Option<String>>>,
) {
    thread::spawn(move || {
        let buffered = BufReader::new(reader);
        for line_result in buffered.lines() {
            let Ok(line) = line_result else {
                break;
            };
            if line_indicates_live(&line) {
                saw_live.store(true, Ordering::SeqCst);
            }
            if let Some(err_detail) = extract_error_line(&line) {
                if let Ok(mut guard) = last_error.lock() {
                    *guard = Some(err_detail);
                }
            }
        }
    });
}

fn emit_snapshot(app: &AppHandle, snapshot: &SessionSnapshot) {
    let _ = app.emit(SESSION_EVENT_NAME, snapshot);
}

fn fail_session(state: &AppState, app: &AppHandle, session_id: u64, message: String, code: Option<i32>) {
    let emitted = {
        let mut guard = state.inner.lock().unwrap_or_else(|e| e.into_inner());
        let is_current = guard
            .active
            .as_ref()
            .is_some_and(|active| active.session_id == session_id);
        if !is_current {
            return;
        }
        guard.active = None;
        guard.snapshot = SessionSnapshot {
            status: SessionStatus::Error,
            target: guard.snapshot.target.clone(),
            preset: guard.snapshot.preset,
            pid: None,
            message: Some(message),
            exit_code: code,
        };
        guard.snapshot.clone()
    };
    emit_snapshot(app, &emitted);
}

fn finish_session_idle(
    state: &AppState,
    app: &AppHandle,
    session_id: u64,
    message: String,
    exit_code: Option<i32>,
) {
    let emitted = {
        let mut guard = state.inner.lock().unwrap_or_else(|e| e.into_inner());
        let is_current = guard
            .active
            .as_ref()
            .is_some_and(|active| active.session_id == session_id);
        if !is_current {
            return;
        }
        guard.active = None;
        guard.snapshot = SessionSnapshot {
            status: SessionStatus::Idle,
            target: None,
            preset: None,
            pid: None,
            message: Some(message),
            exit_code,
        };
        guard.snapshot.clone()
    };
    emit_snapshot(app, &emitted);
}

fn update_active_snapshot<F>(state: &AppState, app: &AppHandle, session_id: u64, mutate: F)
where
    F: FnOnce(&mut SessionSnapshot),
{
    let emitted = {
        let mut guard = state.inner.lock().unwrap_or_else(|e| e.into_inner());
        let is_current = guard
            .active
            .as_ref()
            .is_some_and(|active| active.session_id == session_id);
        if !is_current {
            return;
        }
        mutate(&mut guard.snapshot);
        guard.snapshot.clone()
    };
    emit_snapshot(app, &emitted);
}

fn terminate_child_slot_gracefully(child_slot: &Arc<Mutex<Option<Child>>>) {
    let pid_and_graceful = {
        let mut slot = child_slot.lock().unwrap_or_else(|e| e.into_inner());
        let Some(child) = slot.as_mut() else {
            return;
        };
        match child.try_wait() {
            Ok(Some(_)) => {
                slot.take();
                return;
            }
            Ok(None) => {
                let pid = child.id();
                let graceful_sent = process::send_graceful_stop(pid);
                (pid, graceful_sent)
            }
            Err(_) => {
                let _ = child.kill();
                let _ = child.wait();
                slot.take();
                return;
            }
        }
    };

    #[cfg(target_os = "windows")]
    let (pid, graceful_sent) = pid_and_graceful;
    #[cfg(not(target_os = "windows"))]
    let (_pid, _graceful_sent) = pid_and_graceful;

    #[cfg(target_os = "windows")]
    let mut windows_close_sent = false;

    let started = Instant::now();
    let deadline = started + GRACEFUL_STOP_TIMEOUT;

    loop {
        #[cfg(target_os = "windows")]
        if !windows_close_sent
            && (!graceful_sent || started.elapsed() >= Duration::from_millis(400))
        {
            process::send_windows_close_fallback(pid);
            windows_close_sent = true;
        }

        let done = {
            let mut slot = child_slot.lock().unwrap_or_else(|e| e.into_inner());
            let Some(child) = slot.as_mut() else {
                return;
            };
            match child.try_wait() {
                Ok(Some(_)) => {
                    slot.take();
                    true
                }
                Ok(None) => {
                    if Instant::now() >= deadline {
                        let _ = child.kill();
                        let _ = child.wait();
                        slot.take();
                        true
                    } else {
                        false
                    }
                }
                Err(_) => {
                    let _ = child.kill();
                    let _ = child.wait();
                    slot.take();
                    true
                }
            }
        };

        if done {
            return;
        }
        thread::sleep(STOP_POLL_INTERVAL);
    }
}

fn stop_active_session_blocking(state: &AppState, app: Option<&AppHandle>) -> SessionSnapshot {
    let active_opt = {
        let mut guard = state.inner.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(active) = guard.active.clone() {
            active.stop_requested.store(true, Ordering::SeqCst);
            Some(active)
        } else {
            if guard.snapshot.status != SessionStatus::Idle {
                guard.snapshot = SessionSnapshot::idle(None);
                let snap = guard.snapshot.clone();
                drop(guard);
                if let Some(handle) = app {
                    emit_snapshot(handle, &snap);
                }
                return snap;
            }
            return guard.snapshot.clone();
        }
    };

    if let Some(active) = active_opt {
        terminate_child_slot_gracefully(&active.child);

        let final_snapshot = {
            let mut guard = state.inner.lock().unwrap_or_else(|e| e.into_inner());
            if guard
                .active
                .as_ref()
                .is_some_and(|current| current.session_id == active.session_id)
            {
                guard.active = None;
                guard.snapshot = SessionSnapshot::idle(Some("Mirror session stopped.".to_string()));
            }
            guard.snapshot.clone()
        };

        if let Some(handle) = app {
            emit_snapshot(handle, &final_snapshot);
        }
        return final_snapshot;
    }

    state.snapshot()
}

fn run_session_worker(
    app: AppHandle,
    state: AppState,
    active: Arc<ActiveSession>,
    spec: LaunchSpec,
) {
    let session_id = active.session_id;

    if active.stop_requested.load(Ordering::SeqCst) {
        return;
    }

    if let Some((host, port)) = spec.tcp_probe_target {
        update_active_snapshot(&state, &app, session_id, |snap| {
            snap.message = Some("Checking TCP reachability...".to_string());
        });

        let probe = probe_tcp_blocking(&host, port, TCP_PROBE_TIMEOUT);
        if active.stop_requested.load(Ordering::SeqCst) {
            return;
        }
        if !probe.reachable {
            fail_session(&state, &app, session_id, probe.message, None);
            return;
        }
    }

    if active.stop_requested.load(Ordering::SeqCst) {
        return;
    }

    let scrcpy_bin = resolve_binary("scrcpy");
    let adb_bin = locate_binary("adb");
    let mut env_pairs: Vec<(&str, &OsStr)> = Vec::new();
    if let Some(ref adb_path) = adb_bin {
        env_pairs.push(("ADB", adb_path.as_os_str()));
    }

    let mut child = match process::spawn_long_lived(&scrcpy_bin, &spec.args, &env_pairs) {
        Ok(child) => child,
        Err(err) => {
            let msg = if err.kind() == std::io::ErrorKind::NotFound {
                "scrcpy executable was not found on PATH.".to_string()
            } else {
                format!("Failed to start scrcpy: {err}")
            };
            fail_session(&state, &app, session_id, msg, None);
            return;
        }
    };

    let child_pid = child.id();
    let saw_live = Arc::new(AtomicBool::new(false));
    let last_error = Arc::new(Mutex::new(None::<String>));

    if let Some(stdout) = child.stdout.take() {
        spawn_output_watcher(stdout, Arc::clone(&saw_live), Arc::clone(&last_error));
    }
    if let Some(stderr) = child.stderr.take() {
        spawn_output_watcher(stderr, Arc::clone(&saw_live), Arc::clone(&last_error));
    }

    {
        let mut slot = active.child.lock().unwrap_or_else(|e| e.into_inner());
        *slot = Some(child);
    }

    // Handle cancellation that arrived while `spawn_long_lived` was executing.
    if active.stop_requested.load(Ordering::SeqCst) {
        terminate_child_slot_gracefully(&active.child);
        finish_session_idle(
            &state,
            &app,
            session_id,
            "Mirror session stopped.".to_string(),
            None,
        );
        return;
    }

    update_active_snapshot(&state, &app, session_id, |snap| {
        snap.pid = Some(child_pid);
        snap.message = Some("Connecting to device...".to_string());
    });

    let started_at = Instant::now();
    let mut promoted_to_live = false;

    loop {
        if active.stop_requested.load(Ordering::SeqCst) {
            // `stop_mirror` owns graceful shutdown, reaping, and final Idle event emission.
            return;
        }

        let exit_outcome = {
            let mut slot = active.child.lock().unwrap_or_else(|e| e.into_inner());
            let Some(child) = slot.as_mut() else {
                return;
            };
            match child.try_wait() {
                Ok(Some(status)) => {
                    slot.take();
                    Some(Ok(status))
                }
                Ok(None) => None,
                Err(err) => {
                    slot.take();
                    Some(Err(err))
                }
            }
        };

        if let Some(outcome) = exit_outcome {
            if active.stop_requested.load(Ordering::SeqCst) {
                return;
            }
            // Brief grace window so stdout/stderr drainer threads capture the final ERROR line.
            thread::sleep(Duration::from_millis(60));
            let captured_error = last_error
                .lock()
                .ok()
                .and_then(|guard| guard.clone());

            match outcome {
                Ok(status) => {
                    let code = status.code();
                    if status.success() {
                        finish_session_idle(
                            &state,
                            &app,
                            session_id,
                            "Mirror session ended.".to_string(),
                            code,
                        );
                    } else if code == Some(2) {
                        let msg = match captured_error {
                            Some(detail) => format!("Device disconnected ({detail})."),
                            None => "Device disconnected while mirroring.".to_string(),
                        };
                        fail_session(&state, &app, session_id, msg, code);
                    } else {
                        let msg = captured_error.unwrap_or_else(|| match code {
                            Some(c) => format!("scrcpy exited with status {c}."),
                            None => "scrcpy terminated unexpectedly.".to_string(),
                        });
                        fail_session(&state, &app, session_id, msg, code);
                    }
                }
                Err(err) => {
                    fail_session(
                        &state,
                        &app,
                        session_id,
                        format!("Lost track of scrcpy process: {err}"),
                        None,
                    );
                }
            }
            return;
        }

        if !promoted_to_live
            && (saw_live.load(Ordering::SeqCst) || started_at.elapsed() >= LIVE_FALLBACK_DELAY)
        {
            promoted_to_live = true;
            update_active_snapshot(&state, &app, session_id, |snap| {
                if snap.status == SessionStatus::Connecting {
                    snap.status = SessionStatus::Live;
                    snap.message = Some("Mirroring active.".to_string());
                }
            });
        }

        thread::sleep(MONITOR_POLL_INTERVAL);
    }
}

#[tauri::command]
pub fn get_session_status(state: State<'_, AppState>) -> SessionSnapshot {
    state.snapshot()
}

#[tauri::command]
pub async fn start_mirror(
    app: AppHandle,
    state: State<'_, AppState>,
    config: MirrorConfig,
) -> Result<SessionSnapshot, String> {
    let spec = build_launch_spec(&config)?;

    let (active, initial_snapshot) = {
        let mut guard = state.inner.lock().unwrap_or_else(|e| e.into_inner());
        if guard.active.is_some()
            || matches!(
                guard.snapshot.status,
                SessionStatus::Connecting | SessionStatus::Live
            )
        {
            return Err(
                "A mirror session is already active. Stop it before starting a new one."
                    .to_string(),
            );
        }

        guard.next_session_id = guard.next_session_id.wrapping_add(1).max(1);
        let session_id = guard.next_session_id;
        let active = Arc::new(ActiveSession {
            session_id,
            child: Arc::new(Mutex::new(None)),
            stop_requested: Arc::new(AtomicBool::new(false)),
        });

        let snapshot = SessionSnapshot {
            status: SessionStatus::Connecting,
            target: Some(spec.target_label.clone()),
            preset: Some(config.quality),
            pid: None,
            message: Some("Starting mirror session...".to_string()),
            exit_code: None,
        };

        guard.active = Some(Arc::clone(&active));
        guard.snapshot = snapshot.clone();
        (active, snapshot)
    };

    emit_snapshot(&app, &initial_snapshot);

    let worker_state = state.inner().clone();
    thread::spawn(move || {
        run_session_worker(app, worker_state, active, spec);
    });

    Ok(initial_snapshot)
}

#[tauri::command]
pub async fn stop_mirror(
    app: AppHandle,
    state: State<'_, AppState>,
) -> Result<SessionSnapshot, String> {
    let worker_state = state.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        stop_active_session_blocking(&worker_state, Some(&app))
    })
    .await
    .map_err(|err| format!("Failed to stop mirror session: {err}"))
}

#[cfg(test)]
mod tests {
    use super::{
        build_scrcpy_args, extract_error_line, line_indicates_live, MirrorConfig, QualityPreset,
    };

    #[test]
    fn builds_usb_saver_args_with_screen_off_and_audio_enabled() {
        let config = MirrorConfig {
            serial: Some("DEV00123456".to_string()),
            wifi_host: None,
            wifi_port: None,
            quality: QualityPreset::Saver,
            turn_screen_off: true,
            stay_awake: false,
            audio_enabled: true,
            record_path: None,
        };

        let args = build_scrcpy_args(&config).expect("valid USB config");
        assert_eq!(
            args,
            vec![
                "--serial=DEV00123456",
                "--max-size=960",
                "--video-bit-rate=2M",
                "--max-fps=30",
                "--turn-screen-off",
                "--pause-on-exit=false",
                "--no-terminal-title",
            ]
        );
    }

    #[test]
    fn builds_balanced_args_with_audio_disabled_and_stay_awake() {
        let config = MirrorConfig {
            serial: Some("DEV00998877".to_string()),
            wifi_host: None,
            wifi_port: None,
            quality: QualityPreset::Balanced,
            turn_screen_off: false,
            stay_awake: true,
            audio_enabled: false,
            record_path: Some("   ".to_string()),
        };

        let args = build_scrcpy_args(&config).expect("valid balanced config");
        assert_eq!(
            args,
            vec![
                "--serial=DEV00998877",
                "--max-size=1080",
                "--video-bit-rate=3M",
                "--max-fps=60",
                "--stay-awake",
                "--no-audio",
                "--pause-on-exit=false",
                "--no-terminal-title",
            ]
        );
    }

    #[test]
    fn builds_wifi_sharp_args_with_recording() {
        let config = MirrorConfig {
            serial: None,
            wifi_host: Some("198.51.100.42".to_string()),
            wifi_port: Some(5555),
            quality: QualityPreset::Sharp,
            turn_screen_off: true,
            stay_awake: true,
            audio_enabled: true,
            record_path: Some("recordings/session-demo.mp4".to_string()),
        };

        let args = build_scrcpy_args(&config).expect("valid Wi-Fi config");
        assert_eq!(
            args,
            vec![
                "--tcpip=198.51.100.42:5555",
                "--max-size=1600",
                "--video-bit-rate=6M",
                "--max-fps=60",
                "--turn-screen-off",
                "--stay-awake",
                "--record=recordings/session-demo.mp4",
                "--pause-on-exit=false",
                "--no-terminal-title",
            ]
        );
    }

    #[test]
    fn formats_ipv6_wifi_target_with_brackets() {
        let config = MirrorConfig {
            serial: None,
            wifi_host: Some("fd00::42".to_string()),
            wifi_port: Some(5555),
            quality: QualityPreset::Balanced,
            turn_screen_off: false,
            stay_awake: false,
            audio_enabled: true,
            record_path: None,
        };

        let args = build_scrcpy_args(&config).expect("valid IPv6 config");
        assert_eq!(args[0], "--tcpip=[fd00::42]:5555");
    }

    #[test]
    fn rejects_missing_or_unsafe_targets_and_record_paths() {
        let empty_target = MirrorConfig {
            serial: None,
            wifi_host: None,
            wifi_port: None,
            quality: QualityPreset::Balanced,
            turn_screen_off: false,
            stay_awake: false,
            audio_enabled: true,
            record_path: None,
        };
        assert!(build_scrcpy_args(&empty_target).is_err());

        let flag_injection_serial = MirrorConfig {
            serial: Some("--record=evil.mp4".to_string()),
            ..empty_target.clone()
        };
        assert!(build_scrcpy_args(&flag_injection_serial).is_err());

        let zero_port = MirrorConfig {
            wifi_host: Some("198.51.100.42".to_string()),
            wifi_port: Some(0),
            ..empty_target.clone()
        };
        assert!(build_scrcpy_args(&zero_port).is_err());

        let invalid_record = MirrorConfig {
            serial: Some("DEV00123456".to_string()),
            record_path: Some("capture\nmalicious.mp4".to_string()),
            ..empty_target
        };
        assert!(build_scrcpy_args(&invalid_record).is_err());
    }

    #[test]
    fn detects_scrcpy_live_and_error_log_lines() {
        assert!(line_indicates_live("INFO: Renderer: metal"));
        assert!(line_indicates_live("INFO: Texture: 1080x2400"));
        assert!(line_indicates_live(
            "[server] INFO: Device: [Demo] Demo Phone (Android 14)"
        ));
        assert!(!line_indicates_live("INFO: ADB device found:"));

        assert_eq!(
            extract_error_line("ERROR: Could not find any ADB device").as_deref(),
            Some("Could not find any ADB device")
        );
        assert_eq!(
            extract_error_line("[server] ERROR: Exception on thread Thread[main]").as_deref(),
            Some("Exception on thread Thread[main]")
        );
        assert_eq!(extract_error_line("INFO: Connected"), None);
    }
}
