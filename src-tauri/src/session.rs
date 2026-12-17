use crate::adb::{
    format_wifi_target, probe_tcp_blocking, scan_devices, split_host_port, validate_host_port,
    validate_serial, TCP_PROBE_TIMEOUT,
};
use crate::diagnostics::{classify, DeviceScan, Diagnostics, FriendlyError, ProcessLog};
use crate::engine::{EngineSource, EngineState};
use crate::process;
use crate::telemetry::{TelemetryState, TelemetryTarget};
use crate::tray;
use serde::{Deserialize, Serialize};
use std::io::{BufRead, BufReader, Read};
use std::path::{Path, PathBuf};
use std::process::Child;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use tauri::{AppHandle, Emitter, Manager, State};

pub const SESSION_EVENT_NAME: &str = "mirandro://session-state";

const MONITOR_POLL_INTERVAL: Duration = Duration::from_millis(80);
const STOP_POLL_INTERVAL: Duration = Duration::from_millis(40);
const GRACEFUL_STOP_TIMEOUT: Duration = Duration::from_secs(3);
const AUDIO_NOTICE: &str =
    "Phone audio was turned off automatically because this device doesn't support it.";
const DEFAULT_ADB_TCP_PORT: u16 = 5555;
const ADB_SETTINGS_TIMEOUT: Duration = Duration::from_secs(3);
const BRIGHTNESS_RESTORE_DELAY: Duration = Duration::from_millis(350);

const CUSTOM_DEFAULT_MAX_SIZE: u32 = 1280;
const CUSTOM_DEFAULT_BIT_RATE: &str = "4M";
const CUSTOM_DEFAULT_MAX_FPS: u32 = 60;

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "snake_case")]
pub enum MirrorMode {
    #[default]
    Display,
    CameraFront,
    CameraBack,
}

impl MirrorMode {
    pub fn is_camera(self) -> bool {
        matches!(self, MirrorMode::CameraFront | MirrorMode::CameraBack)
    }
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum QualityPreset {
    Saver,
    Balanced,
    Sharp,
    Custom,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct CustomQualityConfig {
    pub max_size: Option<u32>,
    pub video_bit_rate: Option<String>,
    pub max_fps: Option<u32>,
}

impl Default for CustomQualityConfig {
    fn default() -> Self {
        Self {
            max_size: Some(CUSTOM_DEFAULT_MAX_SIZE),
            video_bit_rate: Some(CUSTOM_DEFAULT_BIT_RATE.to_string()),
            max_fps: Some(CUSTOM_DEFAULT_MAX_FPS),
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
    #[serde(default)]
    pub custom_quality: Option<CustomQualityConfig>,
    #[serde(default)]
    pub mirror_mode: MirrorMode,
    pub turn_screen_off: bool,
    pub stay_awake: bool,
    pub audio_enabled: bool,
    #[serde(default)]
    pub camera_audio: bool,
    #[serde(default)]
    pub camera_rotation: u16,
    #[serde(default)]
    pub camera_flip: bool,
    #[serde(default)]
    pub record_enabled: bool,
    #[serde(default)]
    pub record_dir: Option<String>,
    #[serde(default)]
    pub record_path: Option<String>,
}

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct SessionSnapshot {
    pub status: SessionStatus,
    pub friendly_error: Option<FriendlyError>,
    pub target: Option<String>,
    pub preset: Option<QualityPreset>,
    pub pid: Option<u32>,
    pub message: Option<String>,
    pub exit_code: Option<i32>,
    pub recording_path: Option<String>,
    pub is_recording: bool,
}

impl SessionSnapshot {
    pub fn idle(message: Option<String>) -> Self {
        Self {
            status: SessionStatus::Idle,
            friendly_error: None,
            target: None,
            preset: None,
            pid: None,
            message,
            exit_code: None,
            recording_path: None,
            is_recording: false,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct LaunchSpec {
    args: Vec<String>,
    target_label: String,
    tcp_probe_target: Option<(String, u16)>,
    telemetry_target: TelemetryTarget,
    recording_path: Option<String>,
    mirror_mode: MirrorMode,
    turn_screen_off: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct BrightnessSnapshot {
    mode: Option<u32>,
    level: Option<u32>,
}

struct BrightnessRestoreContext {
    engine: EngineState,
    serial: String,
    snapshot: BrightnessSnapshot,
}

struct ActiveSession {
    session_id: u64,
    child: Arc<Mutex<Option<Child>>>,
    stop_requested: Arc<AtomicBool>,
    brightness_restore: Mutex<Option<BrightnessRestoreContext>>,
}

struct SessionStateInner {
    next_session_id: u64,
    snapshot: SessionSnapshot,
    active: Option<Arc<ActiveSession>>,
    last_config: Option<MirrorConfig>,
}

#[derive(Clone)]
pub struct AppState {
    diagnostics: Arc<Mutex<Diagnostics>>,
    inner: Arc<Mutex<SessionStateInner>>,
}

impl AppState {
    pub fn new() -> Self {
        Self {
            inner: Arc::new(Mutex::new(SessionStateInner {
                next_session_id: 0,
                snapshot: SessionSnapshot::idle(None),
                active: None,
                last_config: None,
            })),
            diagnostics: Default::default(),
        }
    }

    pub fn diagnostics(&self) -> std::sync::MutexGuard<'_, Diagnostics> {
        self.diagnostics.lock().unwrap_or_else(|e| e.into_inner())
    }

    pub fn snapshot(&self) -> SessionSnapshot {
        let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        guard.snapshot.clone()
    }

    pub fn last_config(&self) -> Option<MirrorConfig> {
        let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        guard.last_config.clone()
    }

    pub fn has_last_config(&self) -> bool {
        let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        guard.last_config.is_some()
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

fn validate_video_bit_rate(raw: &str) -> Result<String, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("Video bitrate cannot be empty.".to_string());
    }
    if trimmed.starts_with('-') || trimmed.chars().any(|c| c.is_control() || c.is_whitespace()) {
        return Err("Video bitrate contains invalid characters.".to_string());
    }

    let bytes = trimmed.as_bytes();
    let last = *bytes.last().unwrap_or(&0) as char;
    let (digits, suffix) = match last {
        'k' | 'K' => (&trimmed[..trimmed.len() - 1], "K"),
        'm' | 'M' => (&trimmed[..trimmed.len() - 1], "M"),
        _ => (trimmed, ""),
    };

    if digits.is_empty() || !digits.chars().all(|c| c.is_ascii_digit()) {
        return Err(
            "Video bitrate must be a positive number with optional K or M suffix (e.g. 4M, 8000K)."
                .to_string(),
        );
    }

    let numeric = digits
        .parse::<u64>()
        .map_err(|_| "Video bitrate value is out of range.".to_string())?;
    if numeric == 0 {
        return Err("Video bitrate must be greater than zero.".to_string());
    }

    Ok(format!("{numeric}{suffix}"))
}

pub(crate) fn build_quality_args(
    preset: QualityPreset,
    custom: Option<&CustomQualityConfig>,
) -> Result<Vec<String>, String> {
    match preset {
        QualityPreset::Saver => Ok(vec![
            "--max-size=960".to_string(),
            "--video-bit-rate=2M".to_string(),
            "--max-fps=30".to_string(),
        ]),
        QualityPreset::Balanced => Ok(vec![
            "--max-size=1080".to_string(),
            "--video-bit-rate=3M".to_string(),
            "--max-fps=60".to_string(),
        ]),
        QualityPreset::Sharp => Ok(vec![
            "--max-size=1600".to_string(),
            "--video-bit-rate=6M".to_string(),
            "--max-fps=60".to_string(),
        ]),
        QualityPreset::Custom => {
            let defaults = CustomQualityConfig::default();
            let cfg = custom.unwrap_or(&defaults);
            let mut flags = Vec::with_capacity(3);

            if let Some(max_size) = cfg.max_size {
                if max_size != 0 && !(240..=4320).contains(&max_size) {
                    return Err(
                        "Custom max resolution must be 0 (native) or between 240 and 4320."
                            .to_string(),
                    );
                }
                flags.push(format!("--max-size={max_size}"));
            }

            if let Some(raw_rate) = cfg.video_bit_rate.as_deref() {
                if !raw_rate.trim().is_empty() {
                    let normalized = validate_video_bit_rate(raw_rate)?;
                    flags.push(format!("--video-bit-rate={normalized}"));
                }
            }

            if let Some(max_fps) = cfg.max_fps {
                if !(1..=240).contains(&max_fps) {
                    return Err("Custom max FPS must be between 1 and 240.".to_string());
                }
                flags.push(format!("--max-fps={max_fps}"));
            }

            Ok(flags)
        }
    }
}

/// Convert days since Unix epoch (1970-01-01) into `(year, month, day)` using
/// Howard Hinnant's proleptic Gregorian algorithm.
fn civil_from_days(days_since_epoch: i64) -> (i64, u32, u32) {
    let z = days_since_epoch + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let y = (yoe as i64) + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = y + if m <= 2 { 1 } else { 0 };
    (year, m as u32, d as u32)
}

/// Format UTC timestamp `YYYYMMDD-HHMMSS` from Unix seconds.
pub(crate) fn format_utc_timestamp(unix_secs: u64) -> String {
    let days = (unix_secs / 86_400) as i64;
    let secs_of_day = unix_secs % 86_400;
    let hour = secs_of_day / 3_600;
    let minute = (secs_of_day % 3_600) / 60;
    let second = secs_of_day % 60;
    let (year, month, day) = civil_from_days(days);
    format!("{year:04}{month:02}{day:02}-{hour:02}{minute:02}{second:02}")
}

/// Format a cross-platform safe timestamped `.mkv` recording filename from Unix seconds (UTC).
pub fn format_recording_filename(unix_secs: u64) -> String {
    format!("mirandro-{}.mkv", format_utc_timestamp(unix_secs))
}

pub(crate) fn current_unix_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// Resolve the cross-platform default recordings directory via Tauri's path resolver.
pub fn resolve_default_recordings_dir(app: &AppHandle) -> PathBuf {
    let base = app
        .path()
        .video_dir()
        .or_else(|_| app.path().desktop_dir())
        .or_else(|_| app.path().document_dir())
        .or_else(|_| app.path().home_dir())
        .unwrap_or_else(|_| std::env::temp_dir());
    base.join("Mirandro")
}

fn resolve_recording_path(
    app: &AppHandle,
    config: &MirrorConfig,
) -> Result<Option<String>, String> {
    if let Some(explicit) = config
        .record_path
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        let valid = validate_record_path(explicit)?;
        if let Some(parent) = Path::new(&valid).parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)
                    .map_err(|err| format!("Failed to prepare recording directory: {err}"))?;
            }
        }
        return Ok(Some(valid));
    }

    if !config.record_enabled {
        return Ok(None);
    }

    let dir = match config
        .record_dir
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(custom_dir) => PathBuf::from(validate_record_path(custom_dir)?),
        None => resolve_default_recordings_dir(app),
    };

    std::fs::create_dir_all(&dir)
        .map_err(|err| format!("Failed to create recordings folder: {err}"))?;

    let full_path = dir.join(format_recording_filename(current_unix_secs()));
    let path_str = full_path
        .to_str()
        .ok_or_else(|| "Recording path contains non-UTF-8 characters.".to_string())?;
    let valid = validate_record_path(path_str)?;
    Ok(Some(valid))
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct ResolvedTarget {
    pub flag: String,
    pub label: String,
    pub tcp_probe_target: Option<(String, u16)>,
    pub telemetry_target: TelemetryTarget,
}

pub(crate) fn resolve_target(config: &MirrorConfig) -> Result<ResolvedTarget, String> {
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
        let telemetry_target = TelemetryTarget::from_serial(&valid_serial)?;
        Ok(ResolvedTarget {
            flag: format!("--serial={valid_serial}"),
            label: valid_serial,
            tcp_probe_target,
            telemetry_target,
        })
    } else if let Some(host) = wifi_host_trimmed {
        let port = config.wifi_port.unwrap_or(DEFAULT_ADB_TCP_PORT);
        let (clean_host, valid_port) = validate_host_port(host, port)?;
        let formatted = format_wifi_target(&clean_host, valid_port);
        let telemetry_target = TelemetryTarget::from_wifi(&clean_host, valid_port)?;
        Ok(ResolvedTarget {
            flag: format!("--tcpip={formatted}"),
            label: formatted,
            tcp_probe_target: Some((clean_host, valid_port)),
            telemetry_target,
        })
    } else {
        Err("Select an ADB device or enter a Wi-Fi host and port before starting.".to_string())
    }
}

pub(crate) fn sanitize_camera_rotation(rotation: u16) -> u16 {
    match rotation {
        0 | 90 | 180 | 270 => rotation,
        _ => 0,
    }
}

pub(crate) fn build_camera_orientation_arg(rotation: u16, flip: bool) -> Option<String> {
    let clean = sanitize_camera_rotation(rotation);
    if flip {
        Some(format!("--capture-orientation=flip{clean}"))
    } else if clean != 0 {
        Some(format!("--capture-orientation={clean}"))
    } else {
        None
    }
}

/// Build validated CLI arguments for `scrcpy` from a `MirrorConfig`.
pub fn build_scrcpy_args(config: &MirrorConfig) -> Result<Vec<String>, String> {
    let target = resolve_target(config)?;
    let quality_flags = build_quality_args(config.quality, config.custom_quality.as_ref())?;

    let mut args = Vec::with_capacity(17);
    args.push(target.flag);

    match config.mirror_mode {
        MirrorMode::Display => {}
        MirrorMode::CameraFront => {
            args.push("--video-source=camera".to_string());
            args.push("--camera-facing=front".to_string());
        }
        MirrorMode::CameraBack => {
            args.push("--video-source=camera".to_string());
            args.push("--camera-facing=back".to_string());
        }
    }

    if config.mirror_mode.is_camera() {
        if let Some(orientation_arg) =
            build_camera_orientation_arg(config.camera_rotation, config.camera_flip)
        {
            args.push(orientation_arg);
        }
    }

    args.extend(quality_flags);

    // Display/control-only flags are incompatible with camera mirroring mode.
    if !config.mirror_mode.is_camera() {
        if config.turn_screen_off {
            args.push("--turn-screen-off".to_string());
        }
        if config.stay_awake {
            args.push("--stay-awake".to_string());
        }
    }

    let should_mute_audio = if config.mirror_mode.is_camera() {
        !config.camera_audio
    } else {
        !config.audio_enabled
    };
    if should_mute_audio {
        args.push("--no-audio".to_string());
    }

    if let Some(raw_record_path) = config.record_path.as_deref() {
        let trimmed = raw_record_path.trim();
        if !trimmed.is_empty() {
            let valid_path = validate_record_path(trimmed)?;
            args.push(format!("--record={valid_path}"));
        }
    }

    args.push("--print-fps".to_string());
    args.push("--pause-on-exit=false".to_string());
    args.push("--no-terminal-title".to_string());

    Ok(args)
}

fn build_launch_spec(app: &AppHandle, config: &MirrorConfig) -> Result<LaunchSpec, String> {
    let target = resolve_target(config)?;
    let resolved_record_path = resolve_recording_path(app, config)?;

    let mut effective_config = config.clone();
    effective_config.record_path = resolved_record_path.clone();
    let args = build_scrcpy_args(&effective_config)?;

    Ok(LaunchSpec {
        args,
        target_label: target.label,
        tcp_probe_target: target.tcp_probe_target,
        telemetry_target: target.telemetry_target,
        recording_path: resolved_record_path,
        mirror_mode: config.mirror_mode,
        turn_screen_off: config.turn_screen_off,
    })
}

/// Parse an Android `settings get system screen_brightness*` value as a non-negative integer.
/// Supports both 8-bit (`0..255`) and high-bit ROM scales (such as MIUI `0..4095`), rejecting
/// `"null"`, empty strings, negative numbers, and non-numeric outputs.
pub(crate) fn parse_brightness_setting(raw: &str) -> Option<u32> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || !trimmed.chars().all(|c| c.is_ascii_digit()) {
        return None;
    }
    trimmed.parse::<u32>().ok()
}

fn read_system_setting_u32(
    engine: &EngineState,
    serial: &str,
    key: &str,
    logs: &Mutex<ProcessLog>,
) -> Option<u32> {
    let output = engine
        .run_adb(
            &["-s", serial, "shell", "settings", "get", "system", key],
            ADB_SETTINGS_TIMEOUT,
        )
        .ok()?;
    for line in output.stdout.lines().chain(output.stderr.lines()) {
        logs.lock()
            .unwrap_or_else(|e| e.into_inner())
            .push(line, serial);
    }
    if !output.success {
        return None;
    }
    parse_brightness_setting(&output.stdout)
}

fn capture_brightness_snapshot(
    engine: &EngineState,
    serial: &str,
    logs: &Mutex<ProcessLog>,
) -> Option<BrightnessSnapshot> {
    let mode = read_system_setting_u32(engine, serial, "screen_brightness_mode", logs);
    let level = read_system_setting_u32(engine, serial, "screen_brightness", logs);
    if mode.is_none() && level.is_none() {
        return None;
    }
    Some(BrightnessSnapshot { mode, level })
}

fn put_system_setting_u32(engine: &EngineState, serial: &str, key: &str, value: u32) {
    let value_str = value.to_string();
    let _ = engine.run_adb(
        &[
            "-s",
            serial,
            "shell",
            "settings",
            "put",
            "system",
            key,
            value_str.as_str(),
        ],
        ADB_SETTINGS_TIMEOUT,
    );
}

fn restore_brightness_blocking(ctx: BrightnessRestoreContext) {
    thread::sleep(BRIGHTNESS_RESTORE_DELAY);
    if let Some(mode) = ctx.snapshot.mode {
        put_system_setting_u32(&ctx.engine, &ctx.serial, "screen_brightness_mode", mode);
    }
    if let Some(level) = ctx.snapshot.level {
        put_system_setting_u32(&ctx.engine, &ctx.serial, "screen_brightness", level);
    }
}

fn take_brightness_restore(active: &ActiveSession) -> Option<BrightnessRestoreContext> {
    let mut guard = active
        .brightness_restore
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    guard.take()
}

fn line_indicates_live(line: &str) -> bool {
    let trimmed = line.trim();
    trimmed.contains("INFO: Texture:")
        || extract_fps_line(trimmed).is_some()
        || trimmed.contains("INFO: Recording started")
}

/// Extract measured FPS from `scrcpy --print-fps` output lines such as
/// `INFO: 60 fps (+0 frames skipped)` or `INFO: [fps] 59 fps`.
pub fn extract_fps_line(line: &str) -> Option<u32> {
    let trimmed = line.trim();
    if !trimmed.contains("fps") {
        return None;
    }

    let tokens: Vec<&str> = trimmed.split_whitespace().collect();
    for window in tokens.windows(2) {
        let candidate = window[0];
        let unit = window[1].trim_end_matches(|c: char| !c.is_ascii_alphabetic());
        if unit.eq_ignore_ascii_case("fps") {
            if let Ok(value) = candidate.parse::<f32>() {
                if value.is_finite() && (0.0..=1000.0).contains(&value) {
                    return Some(value.round() as u32);
                }
            }
        }
    }
    None
}

pub(crate) fn extract_error_line(line: &str) -> Option<String> {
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

const FORWARD: &str = "--force-adb-forward";
const MUTE: &str = "--no-audio";

fn fallback(
    args: &[String],
    previous: &str,
    code: Option<i32>,
    live: bool,
    log: &str,
) -> Option<&'static str> {
    if live
        || !matches!(code, Some(c) if c != 0)
        || previous == MUTE
        || matches!(
            classify(log).code,
            "unauthorized" | "no_device" | "engine_blocked"
        )
    {
        return None;
    }
    let text = log.to_ascii_lowercase();
    let reverse = [
        "adb reverse",
        "adb ... reverse",
        "reverse tunnel",
        "reverse-tunnel",
        "socket forward",
        "socket-forward",
        "forward socket",
        "reverse port",
    ]
    .iter()
    .any(|pattern| text.contains(pattern));
    if reverse && !args.iter().any(|arg| arg == FORWARD) {
        return Some(FORWARD);
    }
    let audio_failure = text.lines().any(|line| {
        line.contains("audio")
            && [
                "captur",
                "forward",
                "encod",
                "audiorecord",
                "audio record",
                "audio stream",
                "audio is",
                "audio not",
                "audio disabled",
                "audio unsupported",
            ]
            .iter()
            .any(|p| line.contains(p))
            && [
                "fail",
                "error",
                "exception",
                "unsupported",
                "not supported",
                "not support",
                "cannot",
                "could not",
                "disabled",
                "denied",
                "requires",
                "unavailable",
            ]
            .iter()
            .any(|p| line.contains(p))
    });
    (audio_failure && !args.iter().any(|arg| arg == MUTE)).then_some(MUTE)
}

fn spawn_output_watcher<R: Read + Send + 'static>(
    reader: R,
    app: AppHandle,
    saw_live: Arc<AtomicBool>,
    logs: Arc<Mutex<ProcessLog>>,
    target: String,
) -> std::sync::mpsc::Receiver<()> {
    let (done, drained) = std::sync::mpsc::channel();
    thread::spawn(move || {
        let mut reader = BufReader::new(reader);
        let mut bytes = Vec::new();
        loop {
            bytes.clear();
            // Bound allocation even if a subprocess never writes a newline.
            match reader.by_ref().take(8192).read_until(b'\n', &mut bytes) {
                Err(_) | Ok(0) => break,
                Ok(_) => {}
            }
            let line = String::from_utf8_lossy(&bytes);
            let line = line.trim_end();
            logs.lock()
                .unwrap_or_else(|e| e.into_inner())
                .push(line, &target);
            if line_indicates_live(line) {
                saw_live.store(true, Ordering::SeqCst);
            }
            if let Some(fps) = extract_fps_line(line) {
                if let Some(telemetry) = app.try_state::<TelemetryState>() {
                    telemetry.update_live_fps(&app, Some(fps));
                }
            }
        }
        let _ = done.send(());
    });
    drained
}

fn emit_snapshot(app: &AppHandle, state: &AppState, snapshot: &SessionSnapshot) {
    let _ = app.emit(SESSION_EVENT_NAME, snapshot);
    tray::sync_tray_state(app, snapshot, state.has_last_config());
}

fn clear_session_telemetry(app: &AppHandle) {
    if let Some(telemetry) = app.try_state::<TelemetryState>() {
        telemetry.set_session_target(app, None);
    }
}

fn fail_session(
    state: &AppState,
    app: &AppHandle,
    session_id: u64,
    error: FriendlyError,
    code: Option<i32>,
    reason: &str,
    scan: &DeviceScan,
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
        let target = guard.snapshot.target.as_deref().unwrap_or_default();
        let error = if matches!(error.code, "unknown" | "no_device")
            && selected_state(scan, target) == Some("offline")
        {
            classify("device offline")
        } else {
            error
        };
        state.diagnostics().fail(&error, reason, target, scan);
        let display = if guard.snapshot.status == SessionStatus::Live && code == Some(2) {
            "Device disconnected while mirroring."
        } else {
            error.message
        };
        guard.active = None;
        guard.snapshot = SessionSnapshot {
            status: SessionStatus::Error,
            friendly_error: Some(error),
            target: guard.snapshot.target.clone(),
            preset: guard.snapshot.preset,
            pid: None,
            message: Some(display.into()),
            exit_code: code,
            recording_path: guard.snapshot.recording_path.clone(),
            is_recording: false,
        };
        guard.snapshot.clone()
    };
    clear_session_telemetry(app);
    emit_snapshot(app, state, &emitted);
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
        let saved_recording = guard.snapshot.recording_path.clone();
        let final_message = if saved_recording.is_some() && !message.contains("Recording") {
            format!("{message} Recording saved.")
        } else {
            message
        };
        guard.active = None;
        guard.snapshot = SessionSnapshot {
            status: SessionStatus::Idle,
            friendly_error: None,
            target: None,
            preset: None,
            pid: None,
            message: Some(final_message),
            exit_code,
            recording_path: saved_recording,
            is_recording: false,
        };
        guard.snapshot.clone()
    };
    clear_session_telemetry(app);
    emit_snapshot(app, state, &emitted);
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
    emit_snapshot(app, state, &emitted);
}

pub(crate) fn terminate_child_slot_gracefully(child_slot: &Arc<Mutex<Option<Child>>>) {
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
                    clear_session_telemetry(handle);
                    emit_snapshot(handle, state, &snap);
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
                let saved_recording = guard.snapshot.recording_path.clone();
                let msg = if saved_recording.is_some() {
                    "Mirror session stopped. Recording saved.".to_string()
                } else {
                    "Mirror session stopped.".to_string()
                };
                guard.active = None;
                guard.snapshot = SessionSnapshot {
                    status: SessionStatus::Idle,
                    friendly_error: None,
                    target: None,
                    preset: None,
                    pid: None,
                    message: Some(msg),
                    exit_code: None,
                    recording_path: saved_recording,
                    is_recording: false,
                };
            }
            guard.snapshot.clone()
        };

        if let Some(handle) = app {
            clear_session_telemetry(handle);
            emit_snapshot(handle, state, &final_snapshot);
        }
        if let Some(ctx) = take_brightness_restore(&active) {
            if app.is_some() {
                thread::spawn(move || restore_brightness_blocking(ctx));
            } else {
                restore_brightness_blocking(ctx);
            }
        }
        return final_snapshot;
    }

    state.snapshot()
}

pub fn stop_mirror_blocking(state: &AppState, app: &AppHandle) -> SessionSnapshot {
    stop_active_session_blocking(state, Some(app))
}

fn selected_state<'a>(scan: &'a DeviceScan, target: &str) -> Option<&'a str> {
    scan.as_ref()
        .ok()?
        .iter()
        .find(|d| d.serial == target)
        .map(|d| d.state.as_str())
}

fn check_target(scan: &DeviceScan, target: &str, direct_wifi: bool) -> Result<(), String> {
    if let Err(reason) = scan {
        return Err(reason.clone());
    }
    match selected_state(scan, target) {
        Some("device") => Ok(()),
        Some("offline") => Err("Selected device offline".into()),
        Some("unauthorized") => Err("Selected device unauthorized".into()),
        // With --tcpip, scrcpy can establish a new connection itself.
        None if direct_wifi => Ok(()),
        None => Err("Selected device not found".into()),
        Some(_) => Err("No authorized device available for mirroring".into()),
    }
}

fn run_session_worker(
    app: AppHandle,
    state: AppState,
    engine: EngineState,
    active: Arc<ActiveSession>,
    mut spec: LaunchSpec,
) {
    let session_id = active.session_id;

    if active.stop_requested.load(Ordering::SeqCst) {
        return;
    }

    state.diagnostics().attempt("Checking ADB devices");
    let scan = scan_devices(&engine);
    if active.stop_requested.load(Ordering::SeqCst) {
        return;
    }
    let direct_wifi = spec.args.iter().any(|arg| arg.starts_with("--tcpip="));
    if let Err(reason) = check_target(&scan, &spec.target_label, direct_wifi) {
        fail_session(
            &state,
            &app,
            session_id,
            classify(&reason),
            None,
            &reason,
            &scan,
        );
        return;
    }

    if let Some((host, port)) = spec.tcp_probe_target {
        state.diagnostics().attempt("Wi-Fi TCP check");
        update_active_snapshot(&state, &app, session_id, |snap| {
            snap.message = Some("Checking TCP reachability...".to_string());
        });

        let probe = probe_tcp_blocking(&host, port, TCP_PROBE_TIMEOUT);
        if active.stop_requested.load(Ordering::SeqCst) {
            return;
        }
        if !probe.reachable {
            fail_session(
                &state,
                &app,
                session_id,
                classify("Connection failed"),
                None,
                &format!("TCP check failed ({:?}): {}", probe.status, probe.message),
                &scan_devices(&engine),
            );
            return;
        }
    }

    if active.stop_requested.load(Ordering::SeqCst) {
        return;
    }

    let mut attempt = "normal";
    let mut logs = Arc::new(Mutex::new(ProcessLog::new(state.diagnostics.clone())));
    if !spec.mirror_mode.is_camera() && spec.turn_screen_off {
        if let Some(serial) = spec.telemetry_target.adb_serial.as_deref() {
            if let Some(snapshot) = capture_brightness_snapshot(&engine, serial, &logs) {
                let mut guard = active
                    .brightness_restore
                    .lock()
                    .unwrap_or_else(|e| e.into_inner());
                *guard = Some(BrightnessRestoreContext {
                    engine: engine.clone(),
                    serial: serial.to_string(),
                    snapshot,
                });
            }
        }
    }

    if active.stop_requested.load(Ordering::SeqCst) {
        let _ = take_brightness_restore(&active);
        return;
    }

    'attempt: loop {
        if active.stop_requested.load(Ordering::SeqCst) {
            return;
        }
        state.diagnostics().attempt(attempt);
        let status = engine.active_status();
        let bundled = status.active_source == EngineSource::Bundled;
        let (child_pid, stdout, stderr) = {
            let mut slot = active.child.lock().unwrap_or_else(|e| e.into_inner());
            if active.stop_requested.load(Ordering::SeqCst) {
                return;
            }
            match engine.spawn_scrcpy(&spec.args) {
                Ok(child) => {
                    let child = slot.insert(child);
                    (child.id(), child.stdout.take(), child.stderr.take())
                }
                Err(msg) => {
                    drop(slot);
                    let reason = if bundled {
                        "Bundled"
                    } else {
                        status.fallback_reason.as_deref().unwrap_or_default()
                    };
                    let detail = format!("{reason} {msg}");
                    let scan = scan_devices(&engine);
                    if let Some(ctx) = take_brightness_restore(&active) {
                        restore_brightness_blocking(ctx);
                    }
                    fail_session(
                        &state,
                        &app,
                        session_id,
                        classify(&detail),
                        None,
                        &detail,
                        &scan,
                    );
                    return;
                }
            }
        };
        let saw_live = Arc::new(AtomicBool::new(false));
        let mut readers = Vec::new();
        if let Some(stdout) = stdout {
            readers.push(spawn_output_watcher(
                stdout,
                app.clone(),
                saw_live.clone(),
                logs.clone(),
                spec.target_label.clone(),
            ));
        }
        if let Some(stderr) = stderr {
            readers.push(spawn_output_watcher(
                stderr,
                app.clone(),
                saw_live.clone(),
                logs.clone(),
                spec.target_label.clone(),
            ));
        }

        if active.stop_requested.load(Ordering::SeqCst) {
            return;
        }
        update_active_snapshot(&state, &app, session_id, |snap| {
            snap.pid = Some(child_pid);
            snap.message = Some("Connecting to device...".to_string());
        });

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
                for reader in readers {
                    let _ = reader.recv_timeout(Duration::from_millis(250));
                }
                if active.stop_requested.load(Ordering::SeqCst) {
                    return;
                }
                let code = outcome.as_ref().ok().and_then(|s| s.code());
                let (mut detail, terminal) = {
                    let guard = logs.lock().unwrap_or_else(|e| e.into_inner());
                    (guard.tail(40), guard.terminal_error())
                };
                if detail.is_empty() {
                    detail = "scrcpy exited unexpectedly".into();
                }
                if bundled {
                    detail.insert_str(0, "Bundled engine\n");
                }
                let retry = fallback(
                    &spec.args,
                    attempt,
                    code,
                    saw_live.load(Ordering::SeqCst),
                    &detail,
                );
                if let Some(flag) = retry.filter(|_| terminal.is_none()) {
                    spec.args.push(flag.into());
                    attempt = flag;
                    logs = Arc::new(Mutex::new(ProcessLog::new(state.diagnostics.clone())));
                    if flag == MUTE {
                        let _ = app.emit("mirandro://session-notice", AUDIO_NOTICE);
                    }
                    continue 'attempt;
                }
                let failure_scan = (code != Some(0)).then(|| scan_devices(&engine));
                if let Some(ctx) = take_brightness_restore(&active) {
                    restore_brightness_blocking(ctx);
                }
                if active.stop_requested.load(Ordering::SeqCst) {
                    return;
                }
                if let Some(scan) = failure_scan {
                    let reason = match outcome {
                        Ok(status) => format!("scrcpy exited: {status}"),
                        Err(err) => format!("Could not wait for scrcpy: {err}"),
                    };
                    let error = terminal.unwrap_or_else(|| classify(&detail));
                    fail_session(&state, &app, session_id, error, code, &reason, &scan);
                } else {
                    finish_session_idle(
                        &state,
                        &app,
                        session_id,
                        "Mirror session ended.".into(),
                        code,
                    );
                }
                return;
            }

            if !promoted_to_live && saw_live.load(Ordering::SeqCst) {
                promoted_to_live = true;
                update_active_snapshot(&state, &app, session_id, |snap| {
                    if snap.status == SessionStatus::Connecting {
                        snap.status = SessionStatus::Live;
                        snap.message = Some(match (spec.mirror_mode, snap.is_recording) {
                            (MirrorMode::CameraFront, true) => {
                                "Front camera mirroring and recording active.".to_string()
                            }
                            (MirrorMode::CameraFront, false) => {
                                "Front camera mirroring active.".to_string()
                            }
                            (MirrorMode::CameraBack, true) => {
                                "Back camera mirroring and recording active.".to_string()
                            }
                            (MirrorMode::CameraBack, false) => {
                                "Back camera mirroring active.".to_string()
                            }
                            (MirrorMode::Display, true) => {
                                "Mirroring and recording active.".to_string()
                            }
                            (MirrorMode::Display, false) => "Mirroring active.".to_string(),
                        });
                    }
                });
            }

            thread::sleep(MONITOR_POLL_INTERVAL);
        }
    }
}

pub fn start_mirror_with_config(
    app: &AppHandle,
    state: &AppState,
    config: MirrorConfig,
) -> Result<SessionSnapshot, FriendlyError> {
    state.diagnostics().start(&config);
    let worker_engine = app
        .try_state::<EngineState>()
        .map(|s| s.inner().clone())
        .unwrap_or_else(|| EngineState::with_resource_dir(app.path().resource_dir().ok()));
    let reject = |reason: String| {
        let scan = scan_devices(&worker_engine);
        let target = config
            .serial
            .as_deref()
            .or(config.wifi_host.as_deref())
            .unwrap_or_default();
        let error = classify(&reason);
        state.diagnostics().fail(&error, &reason, target, &scan);
        error
    };
    let spec = build_launch_spec(app, &config).map_err(reject)?;

    // Preserve user intent for tray restarts while clearing one-shot generated filenames.
    let mut stored_config = config.clone();
    if stored_config.record_enabled {
        stored_config.record_path = None;
    }

    let (active, initial_snapshot) = {
        let mut guard = state.inner.lock().unwrap_or_else(|e| e.into_inner());
        if guard.active.is_some()
            || matches!(
                guard.snapshot.status,
                SessionStatus::Connecting | SessionStatus::Live
            )
        {
            drop(guard);
            return Err(reject(
                "A mirror session is already active. Stop it before starting a new one.".into(),
            ));
        }

        guard.next_session_id = guard.next_session_id.wrapping_add(1).max(1);
        let session_id = guard.next_session_id;
        let active = Arc::new(ActiveSession {
            session_id,
            child: Arc::new(Mutex::new(None)),
            stop_requested: Arc::new(AtomicBool::new(false)),
            brightness_restore: Mutex::new(None),
        });

        let is_recording = spec.recording_path.is_some();
        let snapshot = SessionSnapshot {
            status: SessionStatus::Connecting,
            friendly_error: None,
            target: Some(spec.target_label.clone()),
            preset: Some(config.quality),
            pid: None,
            message: Some(if is_recording {
                "Starting mirror session with recording...".to_string()
            } else {
                "Starting mirror session...".to_string()
            }),
            exit_code: None,
            recording_path: spec.recording_path.clone(),
            is_recording,
        };

        guard.active = Some(Arc::clone(&active));
        guard.snapshot = snapshot.clone();
        guard.last_config = Some(stored_config);
        (active, snapshot)
    };

    if let Some(telemetry) = app.try_state::<TelemetryState>() {
        telemetry.set_session_target(app, Some(spec.telemetry_target.clone()));
    }
    emit_snapshot(app, state, &initial_snapshot);

    let worker_state = state.clone();
    let worker_app = app.clone();
    thread::spawn(move || {
        run_session_worker(worker_app, worker_state, worker_engine, active, spec);
    });

    Ok(initial_snapshot)
}

#[tauri::command]
pub fn get_default_recordings_dir(app: AppHandle) -> Result<String, String> {
    let dir = resolve_default_recordings_dir(&app);
    dir.to_str()
        .map(str::to_string)
        .ok_or_else(|| "Default recordings directory path is not valid UTF-8.".to_string())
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
) -> Result<SessionSnapshot, FriendlyError> {
    let worker_state = state.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        start_mirror_with_config(&app, &worker_state, config)
    })
    .await
    .map_err(|_| {
        let reason = "Mirror startup worker failed";
        let error = classify(reason);
        state
            .diagnostics()
            .fail(&error, reason, "", &Err(reason.into()));
        error
    })?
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
        build_scrcpy_args, extract_error_line, extract_fps_line, format_recording_filename,
        line_indicates_live, parse_brightness_setting, CustomQualityConfig, MirrorConfig,
        MirrorMode, QualityPreset,
    };

    fn base_config() -> MirrorConfig {
        MirrorConfig {
            serial: Some("DEV00123456".to_string()),
            wifi_host: None,
            wifi_port: None,
            quality: QualityPreset::Balanced,
            custom_quality: None,
            mirror_mode: MirrorMode::Display,
            turn_screen_off: false,
            stay_awake: false,
            audio_enabled: true,
            camera_audio: false,
            camera_rotation: 0,
            camera_flip: false,
            record_enabled: false,
            record_dir: None,
            record_path: None,
        }
    }

    #[test]
    fn checks_the_selected_device_before_launch() {
        use super::{check_target, classify};
        let scan = Ok(crate::adb::parse_adb_devices(
            "ready device\nstale offline\nlocked unauthorized",
        ));
        assert!(check_target(&scan, "ready", false).is_ok());
        assert!(check_target(&scan, "new", true).is_ok());
        for (target, code) in [
            ("stale", "connection_stuck"),
            ("locked", "unauthorized"),
            ("missing", "no_device"),
        ] {
            let reason = check_target(&scan, target, false).unwrap_err();
            assert_eq!(classify(&reason).code, code);
        }
        let error = classify(&check_target(&scan, "stale", true).unwrap_err());
        assert_eq!(
            error.message,
            "Connection blocked or stuck. Try resetting the connection."
        );
        assert_eq!(error.primary_action, "reset_connection");
        assert!(error.can_copy_report);
    }

    #[test]
    fn early_failure_report_preserves_offline_snapshot_after_reconnect() {
        use super::{check_target, classify, Diagnostics};
        use crate::adb::parse_adb_devices;
        use crate::diagnostics::build_error_report;
        use crate::engine::{EngineSource, EngineStatus};
        let ip = [203, 0, 113, 42].map(|n| n.to_string()).join(".");
        let target = format!("{ip}:5555");
        let path = ["", "home", "fixture", "Private Folder", "capture.mp4"].join("/");
        let config = MirrorConfig {
            serial: Some(target.clone()),
            record_path: Some(path.clone()),
            quality: QualityPreset::Sharp,
            ..base_config()
        };
        let status = EngineStatus {
            preference: Default::default(),
            active_source: EngineSource::SystemPath,
            scrcpy_available: true,
            adb_available: true,
            scrcpy_version: None,
            adb_version: None,
            scrcpy_path: Some(path.clone()),
            adb_path: None,
            fallback_reason: None,
            error_message: None,
        };
        let mut history = Diagnostics::default();
        history.start(&config);
        let failed = Ok(parse_adb_devices(&format!(
            "abc device model:Example\n{target} offline"
        )));
        let reason = check_target(&failed, &target, false).unwrap_err();
        history.fail(&classify(&reason), &reason, &target, &failed);
        let live = Ok(parse_adb_devices(&format!("{target} device")));
        let report = build_error_report(&history, status.clone(), &live, &base_config());
        assert!(report.contains(
            "Error: connection_stuck: Connection blocked or stuck. Try resetting the connection."
        ));
        assert!(report.contains("ADB devices at failure:\n<serial-redacted> device\n<serial-redacted> offline (selected)\nADB devices:\n<serial-redacted> device"));
        let (attempts, logs) = report
            .split_once("Attempts: ")
            .unwrap()
            .1
            .split_once("\nLogs:\n")
            .unwrap();
        for section in [attempts, logs] {
            assert!(section.contains("Pre-launch: Wi-Fi"));
            assert!(section.contains("--max-size=1600"));
        }
        assert!(logs.contains("device offline"));
        let mut rejected = Diagnostics::default();
        let usb = base_config();
        rejected.start(&usb);
        let stderr = format!("adb devices failed: device offline {} {ip}:5555\n{path}\nC:\\Work\\Sensitive Name\\tool.exe\n[2001:db8::1]:5555", usb.serial.as_deref().unwrap());
        let scan = Err(stderr);
        let detail = check_target(&scan, usb.serial.as_deref().unwrap(), false).unwrap_err();
        rejected.fail(
            &classify(&detail),
            &detail,
            usb.serial.as_deref().unwrap(),
            &scan,
        );
        let adb_report = build_error_report(&rejected, status, &live, &config);
        assert!(adb_report.contains("Attempts: Pre-launch: USB"));
        assert!(adb_report.contains("adb devices failed: device offline"));
        for private in [
            &ip,
            "5555",
            "abc",
            "Example",
            "DEV00123456",
            "fixture",
            "Private Folder",
            "capture.mp4",
            "Sensitive Name",
            "tool.exe",
            "2001:db8",
        ] {
            assert!(!report.contains(private) && !adb_report.contains(private));
        }
    }

    #[test]
    fn builds_usb_saver_args_with_screen_off_and_audio_enabled() {
        let config = MirrorConfig {
            quality: QualityPreset::Saver,
            turn_screen_off: true,
            ..base_config()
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
                "--print-fps",
                "--pause-on-exit=false",
                "--no-terminal-title",
            ]
        );
    }

    #[test]
    fn builds_balanced_args_with_audio_disabled_and_stay_awake() {
        let config = MirrorConfig {
            serial: Some("DEV00998877".to_string()),
            quality: QualityPreset::Balanced,
            stay_awake: true,
            audio_enabled: false,
            record_path: Some("   ".to_string()),
            ..base_config()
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
                "--print-fps",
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
            record_enabled: true,
            record_path: Some("recordings/mirandro-20261215-120000.mkv".to_string()),
            ..base_config()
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
                "--record=recordings/mirandro-20261215-120000.mkv",
                "--print-fps",
                "--pause-on-exit=false",
                "--no-terminal-title",
            ]
        );
    }

    #[test]
    fn builds_custom_quality_preset_args_and_normalizes_bitrate() {
        let config = MirrorConfig {
            quality: QualityPreset::Custom,
            custom_quality: Some(CustomQualityConfig {
                max_size: Some(1440),
                video_bit_rate: Some("8m".to_string()),
                max_fps: Some(90),
            }),
            ..base_config()
        };

        let args = build_scrcpy_args(&config).expect("valid custom config");
        assert_eq!(
            args,
            vec![
                "--serial=DEV00123456",
                "--max-size=1440",
                "--video-bit-rate=8M",
                "--max-fps=90",
                "--print-fps",
                "--pause-on-exit=false",
                "--no-terminal-title",
            ]
        );

        let native_size_config = MirrorConfig {
            quality: QualityPreset::Custom,
            custom_quality: Some(CustomQualityConfig {
                max_size: Some(0),
                video_bit_rate: Some("4500k".to_string()),
                max_fps: Some(120),
            }),
            ..base_config()
        };
        let native_args = build_scrcpy_args(&native_size_config).expect("valid native custom");
        assert_eq!(native_args[1], "--max-size=0");
        assert_eq!(native_args[2], "--video-bit-rate=4500K");
        assert_eq!(native_args[3], "--max-fps=120");
    }

    #[test]
    fn rejects_invalid_custom_quality_parameters() {
        let low_size = MirrorConfig {
            quality: QualityPreset::Custom,
            custom_quality: Some(CustomQualityConfig {
                max_size: Some(120),
                video_bit_rate: Some("4M".to_string()),
                max_fps: Some(60),
            }),
            ..base_config()
        };
        assert!(build_scrcpy_args(&low_size).is_err());

        let bad_bitrate = MirrorConfig {
            quality: QualityPreset::Custom,
            custom_quality: Some(CustomQualityConfig {
                max_size: Some(1080),
                video_bit_rate: Some("4G".to_string()),
                max_fps: Some(60),
            }),
            ..base_config()
        };
        assert!(build_scrcpy_args(&bad_bitrate).is_err());

        let zero_bitrate = MirrorConfig {
            quality: QualityPreset::Custom,
            custom_quality: Some(CustomQualityConfig {
                max_size: Some(1080),
                video_bit_rate: Some("0M".to_string()),
                max_fps: Some(60),
            }),
            ..base_config()
        };
        assert!(build_scrcpy_args(&zero_bitrate).is_err());

        let bad_fps = MirrorConfig {
            quality: QualityPreset::Custom,
            custom_quality: Some(CustomQualityConfig {
                max_size: Some(1080),
                video_bit_rate: Some("4M".to_string()),
                max_fps: Some(0),
            }),
            ..base_config()
        };
        assert!(build_scrcpy_args(&bad_fps).is_err());
    }

    #[test]
    fn formats_ipv6_wifi_target_with_brackets() {
        let config = MirrorConfig {
            serial: None,
            wifi_host: Some("fd00::42".to_string()),
            wifi_port: Some(5555),
            ..base_config()
        };

        let args = build_scrcpy_args(&config).expect("valid IPv6 config");
        assert_eq!(args[0], "--tcpip=[fd00::42]:5555");
    }

    #[test]
    fn rejects_missing_or_unsafe_targets_and_record_paths() {
        let empty_target = MirrorConfig {
            serial: None,
            ..base_config()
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
            record_path: Some("capture\nmalicious.mkv".to_string()),
            ..empty_target
        };
        assert!(build_scrcpy_args(&invalid_record).is_err());
    }

    #[test]
    fn formats_timestamped_mkv_recording_filenames() {
        assert_eq!(format_recording_filename(0), "mirandro-19700101-000000.mkv");
        // 2026-12-15 12:34:56 UTC
        assert_eq!(
            format_recording_filename(1_797_338_096),
            "mirandro-20261215-123456.mkv"
        );
    }

    #[test]
    fn detects_scrcpy_live_fps_and_error_log_lines() {
        assert!(!line_indicates_live("INFO: Renderer: metal"));
        assert!(line_indicates_live("INFO: Texture: 1080x2400"));
        assert!(!line_indicates_live(
            "[server] INFO: Device: [Demo] Demo Phone (Android 14)"
        ));
        assert!(!line_indicates_live("INFO: ADB device found:"));

        assert_eq!(
            extract_fps_line("INFO: 60 fps (+0 frames skipped)"),
            Some(60)
        );
        assert_eq!(extract_fps_line("INFO: [fps] 59.6 fps"), Some(60));
        assert_eq!(extract_fps_line("INFO: Renderer: metal"), None);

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

    #[test]
    fn builds_camera_front_and_back_args_omitting_display_only_flags() {
        let front_config = MirrorConfig {
            mirror_mode: MirrorMode::CameraFront,
            turn_screen_off: true,
            stay_awake: true,
            audio_enabled: false,
            ..base_config()
        };

        let front_args = build_scrcpy_args(&front_config).expect("valid front camera config");
        assert_eq!(
            front_args,
            vec![
                "--serial=DEV00123456",
                "--video-source=camera",
                "--camera-facing=front",
                "--max-size=1080",
                "--video-bit-rate=3M",
                "--max-fps=60",
                "--no-audio",
                "--print-fps",
                "--pause-on-exit=false",
                "--no-terminal-title",
            ]
        );
        assert!(!front_args.iter().any(|a| a == "--turn-screen-off"));
        assert!(!front_args.iter().any(|a| a == "--stay-awake"));

        let back_config = MirrorConfig {
            serial: None,
            wifi_host: Some("198.51.100.42".to_string()),
            wifi_port: Some(5555),
            quality: QualityPreset::Sharp,
            mirror_mode: MirrorMode::CameraBack,
            turn_screen_off: true,
            stay_awake: true,
            audio_enabled: true,
            record_enabled: true,
            record_path: Some("recordings/camera-test.mkv".to_string()),
            ..base_config()
        };

        let back_args = build_scrcpy_args(&back_config).expect("valid back camera config");
        assert_eq!(
            back_args,
            vec![
                "--tcpip=198.51.100.42:5555",
                "--video-source=camera",
                "--camera-facing=back",
                "--max-size=1600",
                "--video-bit-rate=6M",
                "--max-fps=60",
                "--no-audio",
                "--record=recordings/camera-test.mkv",
                "--print-fps",
                "--pause-on-exit=false",
                "--no-terminal-title",
            ]
        );
        assert!(!back_args.iter().any(|a| a == "--turn-screen-off"));
        assert!(!back_args.iter().any(|a| a == "--stay-awake"));

        let back_mic_enabled = MirrorConfig {
            camera_audio: true,
            ..back_config
        };
        let back_mic_args =
            build_scrcpy_args(&back_mic_enabled).expect("valid back camera config with mic");
        assert!(!back_mic_args.iter().any(|a| a == "--no-audio"));
        assert!(!back_mic_args.iter().any(|a| a == "--turn-screen-off"));
        assert!(!back_mic_args.iter().any(|a| a == "--stay-awake"));
    }

    #[test]
    fn defaults_camera_audio_and_orientation_when_omitted_in_json() {
        let json = r#"{
            "serial": "DEV00123456",
            "wifi_host": null,
            "wifi_port": null,
            "quality": "balanced",
            "mirror_mode": "camera_front",
            "turn_screen_off": false,
            "stay_awake": true,
            "audio_enabled": true
        }"#;
        let parsed: MirrorConfig = serde_json::from_str(json).expect("deserializes MirrorConfig");
        assert!(!parsed.camera_audio);
        assert_eq!(parsed.camera_rotation, 0);
        assert!(!parsed.camera_flip);
        let args = build_scrcpy_args(&parsed).expect("builds camera args");
        assert!(args.iter().any(|a| a == "--no-audio"));
        assert!(!args.iter().any(|a| a.starts_with("--capture-orientation=")));
    }

    #[test]
    fn builds_camera_orientation_flags_for_rotation_flip_and_sanitizes_invalid_values() {
        let rot90 = MirrorConfig {
            mirror_mode: MirrorMode::CameraFront,
            camera_rotation: 90,
            camera_flip: false,
            ..base_config()
        };
        let rot90_args = build_scrcpy_args(&rot90).expect("valid 90 deg camera config");
        assert!(rot90_args.iter().any(|a| a == "--capture-orientation=90"));

        let rot180 = MirrorConfig {
            mirror_mode: MirrorMode::CameraBack,
            camera_rotation: 180,
            camera_flip: false,
            ..base_config()
        };
        let rot180_args = build_scrcpy_args(&rot180).expect("valid 180 deg camera config");
        assert!(rot180_args.iter().any(|a| a == "--capture-orientation=180"));

        let rot270_flip = MirrorConfig {
            mirror_mode: MirrorMode::CameraFront,
            camera_rotation: 270,
            camera_flip: true,
            ..base_config()
        };
        let rot270_flip_args =
            build_scrcpy_args(&rot270_flip).expect("valid 270 deg flipped camera config");
        assert!(rot270_flip_args
            .iter()
            .any(|a| a == "--capture-orientation=flip270"));

        let flip_only = MirrorConfig {
            mirror_mode: MirrorMode::CameraFront,
            camera_rotation: 0,
            camera_flip: true,
            ..base_config()
        };
        let flip_only_args = build_scrcpy_args(&flip_only).expect("valid flip0 camera config");
        assert!(flip_only_args
            .iter()
            .any(|a| a == "--capture-orientation=flip0"));

        let invalid_rot = MirrorConfig {
            mirror_mode: MirrorMode::CameraBack,
            camera_rotation: 45,
            camera_flip: false,
            ..base_config()
        };
        let invalid_rot_args =
            build_scrcpy_args(&invalid_rot).expect("invalid rotation falls back to 0");
        assert!(!invalid_rot_args
            .iter()
            .any(|a| a.starts_with("--capture-orientation=")));

        let invalid_rot_with_flip = MirrorConfig {
            mirror_mode: MirrorMode::CameraBack,
            camera_rotation: 135,
            camera_flip: true,
            ..base_config()
        };
        let invalid_rot_flip_args = build_scrcpy_args(&invalid_rot_with_flip)
            .expect("invalid rotation with flip falls back to flip0");
        assert!(invalid_rot_flip_args
            .iter()
            .any(|a| a == "--capture-orientation=flip0"));

        let display_mode = MirrorConfig {
            mirror_mode: MirrorMode::Display,
            camera_rotation: 90,
            camera_flip: true,
            ..base_config()
        };
        let display_args =
            build_scrcpy_args(&display_mode).expect("display mode ignores camera orientation");
        assert!(!display_args
            .iter()
            .any(|a| a.starts_with("--capture-orientation=")));
    }

    #[test]
    fn parses_brightness_settings_across_8bit_and_high_bit_rom_scales() {
        assert_eq!(parse_brightness_setting("0"), Some(0));
        assert_eq!(parse_brightness_setting("120\n"), Some(120));
        assert_eq!(parse_brightness_setting("  2048\r\n"), Some(2048));
        assert_eq!(parse_brightness_setting("4095"), Some(4095));

        assert_eq!(parse_brightness_setting("null"), None);
        assert_eq!(parse_brightness_setting("null\n"), None);
        assert_eq!(parse_brightness_setting(""), None);
        assert_eq!(parse_brightness_setting("   \r\n"), None);
        assert_eq!(parse_brightness_setting("-1"), None);
        assert_eq!(parse_brightness_setting("120.5"), None);
        assert_eq!(parse_brightness_setting("+120"), None);
        assert_eq!(parse_brightness_setting("Error: Setting not found"), None);
    }
}

#[cfg(test)]
mod fallback_tests {
    use super::*;

    #[test]
    fn forward_then_mute_is_bounded_and_retains_options() {
        let mut args = vec!["--stay-awake".into()];
        let reverse = "ERROR: adb reverse failed";
        let audio = "[server] ERROR: Audio encoder not supported";
        assert_eq!(
            fallback(&args, "normal", Some(1), false, reverse),
            Some(FORWARD)
        );
        args.push(FORWARD.into());
        assert_eq!(fallback(&args, FORWARD, Some(1), false, reverse), None);
        assert_eq!(fallback(&args, FORWARD, Some(1), false, audio), Some(MUTE));
        args.push(MUTE.into());
        assert_eq!(fallback(&args, MUTE, Some(1), false, audio), None);
        assert_eq!(args, ["--stay-awake", FORWARD, MUTE]);
    }

    #[test]
    fn audio_can_skip_forward_and_respects_existing_mute() {
        for log in [
            "Audio capture failed",
            "Audio forwarding disabled: requires Android 11",
            "Audio encoder unsupported",
        ] {
            assert_eq!(fallback(&[], "normal", Some(1), false, log), Some(MUTE));
            assert_eq!(
                fallback(&[MUTE.into()], "normal", Some(1), false, log),
                None
            );
        }
        assert_eq!(
            fallback(&[MUTE.into()], MUTE, Some(1), false, "adb reverse failed"),
            None
        );
    }

    #[test]
    fn never_retries_close_live_or_terminal_errors() {
        let log = "reverse tunnel failed";
        for (code, live) in [(Some(0), false), (None, false), (Some(1), true)] {
            assert_eq!(fallback(&[], "normal", code, live, log), None);
        }
        for reason in [
            "unauthorized",
            "no devices",
            "scrcpy-server missing",
            "os error 225",
        ] {
            assert_eq!(
                fallback(&[], "normal", Some(1), false, &format!("{log}\n{reason}")),
                None
            );
        }
        assert_eq!(
            fallback(&[], "normal", Some(1), false, "unrelated error"),
            None
        );
    }
}
