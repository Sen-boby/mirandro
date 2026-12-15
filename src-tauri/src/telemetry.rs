use crate::adb::{format_wifi_target, probe_tcp_blocking, split_host_port, validate_host_port, validate_serial};
use crate::engine::EngineState;
use serde::{Deserialize, Serialize};
use std::sync::{Arc, Condvar, Mutex};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tauri::{AppHandle, Emitter, Manager, State};

pub const TELEMETRY_EVENT_NAME: &str = "mirandro://telemetry";

const POLL_INTERVAL: Duration = Duration::from_secs(4);
const BATTERY_CMD_TIMEOUT: Duration = Duration::from_secs(3);
const TELEMETRY_PING_TIMEOUT: Duration = Duration::from_millis(1500);

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct BatteryTelemetry {
    pub level: Option<u8>,
    pub charging: bool,
    pub plugged: bool,
    pub power_source: Option<String>,
    pub status: Option<String>,
    pub temperature_c: Option<f32>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct TelemetrySnapshot {
    pub target: Option<String>,
    pub active: bool,
    pub is_wifi: bool,
    pub battery: Option<BatteryTelemetry>,
    pub ping_ms: Option<u64>,
    pub fps: Option<u32>,
    pub updated_at_ms: Option<u64>,
    pub error: Option<String>,
}

impl TelemetrySnapshot {
    pub fn empty() -> Self {
        Self {
            target: None,
            active: false,
            is_wifi: false,
            battery: None,
            ping_ms: None,
            fps: None,
            updated_at_ms: None,
            error: None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TelemetryTarget {
    pub adb_serial: Option<String>,
    pub label: String,
    pub wifi_endpoint: Option<(String, u16)>,
}

impl TelemetryTarget {
    pub fn from_serial(serial: &str) -> Result<Self, String> {
        let valid = validate_serial(serial)?;
        let wifi_endpoint = split_host_port(&valid);
        Ok(Self {
            adb_serial: Some(valid.clone()),
            label: valid,
            wifi_endpoint,
        })
    }

    pub fn from_wifi(host: &str, port: u16) -> Result<Self, String> {
        let (clean_host, valid_port) = validate_host_port(host, port)?;
        let label = format_wifi_target(&clean_host, valid_port);
        Ok(Self {
            adb_serial: Some(label.clone()),
            label,
            wifi_endpoint: Some((clean_host, valid_port)),
        })
    }

    pub fn is_wifi(&self) -> bool {
        self.wifi_endpoint.is_some()
            || self.label.contains("._adb-tls-connect._tcp")
            || self.label.contains("._adb._tcp")
    }
}

struct TelemetryInner {
    selected_target: Option<TelemetryTarget>,
    session_target: Option<TelemetryTarget>,
    live_fps: Option<u32>,
    generation: u64,
    shutdown: bool,
    worker_running: bool,
    latest: TelemetrySnapshot,
}

impl TelemetryInner {
    fn effective_target(&self) -> Option<TelemetryTarget> {
        self.session_target
            .clone()
            .or_else(|| self.selected_target.clone())
    }
}

#[derive(Clone)]
pub struct TelemetryState {
    inner: Arc<(Mutex<TelemetryInner>, Condvar)>,
}

impl TelemetryState {
    pub fn new() -> Self {
        Self {
            inner: Arc::new((
                Mutex::new(TelemetryInner {
                    selected_target: None,
                    session_target: None,
                    live_fps: None,
                    generation: 0,
                    shutdown: false,
                    worker_running: false,
                    latest: TelemetrySnapshot::empty(),
                }),
                Condvar::new(),
            )),
        }
    }

    pub fn snapshot(&self) -> TelemetrySnapshot {
        let (lock, _) = &*self.inner;
        let guard = lock.lock().unwrap_or_else(|e| e.into_inner());
        guard.latest.clone()
    }

    pub fn set_selected_target(
        &self,
        app: &AppHandle,
        target: Option<TelemetryTarget>,
    ) -> TelemetrySnapshot {
        self.update_target(app, |inner| {
            if inner.selected_target == target {
                return false;
            }
            inner.selected_target = target;
            true
        })
    }

    pub fn set_session_target(&self, app: &AppHandle, target: Option<TelemetryTarget>) {
        let _ = self.update_target(app, |inner| {
            let changed = inner.session_target != target;
            inner.session_target = target;
            if inner.session_target.is_none() && inner.live_fps.is_some() {
                inner.live_fps = None;
                return true;
            }
            changed
        });
    }

    pub fn update_live_fps(&self, app: &AppHandle, fps: Option<u32>) {
        let emitted = {
            let (lock, _) = &*self.inner;
            let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
            if guard.live_fps == fps && guard.latest.fps == fps {
                return;
            }
            guard.live_fps = fps;
            guard.latest.fps = fps;
            guard.latest.clone()
        };
        let _ = app.emit(TELEMETRY_EVENT_NAME, &emitted);
    }

    pub fn shutdown(&self) {
        let (lock, cvar) = &*self.inner;
        let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
        guard.shutdown = true;
        guard.selected_target = None;
        guard.session_target = None;
        guard.live_fps = None;
        guard.generation = guard.generation.wrapping_add(1);
        cvar.notify_all();
    }

    fn update_target<F>(&self, app: &AppHandle, mutate: F) -> TelemetrySnapshot
    where
        F: FnOnce(&mut TelemetryInner) -> bool,
    {
        let (should_spawn, emitted) = {
            let (lock, cvar) = &*self.inner;
            let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
            if guard.shutdown {
                return guard.latest.clone();
            }

            let prev_effective = guard.effective_target();
            let changed = mutate(&mut guard);
            let next_effective = guard.effective_target();

            if !changed && prev_effective == next_effective {
                return guard.latest.clone();
            }

            let mut emit_snapshot = None;
            if prev_effective != next_effective {
                guard.generation = guard.generation.wrapping_add(1);
                match &next_effective {
                    Some(target) => {
                        guard.latest = TelemetrySnapshot {
                            target: Some(target.label.clone()),
                            active: true,
                            is_wifi: target.is_wifi(),
                            battery: None,
                            ping_ms: None,
                            fps: guard.live_fps,
                            updated_at_ms: None,
                            error: None,
                        };
                    }
                    None => {
                        guard.latest = TelemetrySnapshot::empty();
                    }
                }
                emit_snapshot = Some(guard.latest.clone());
                cvar.notify_all();
            } else if guard.latest.fps != guard.live_fps {
                guard.latest.fps = guard.live_fps;
                emit_snapshot = Some(guard.latest.clone());
            }

            let spawn_needed = next_effective.is_some() && !guard.worker_running;
            if spawn_needed {
                guard.worker_running = true;
            }

            (spawn_needed, emit_snapshot)
        };

        if let Some(ref snap) = emitted {
            let _ = app.emit(TELEMETRY_EVENT_NAME, snap);
        }

        if should_spawn {
            let worker_state = self.clone();
            let worker_app = app.clone();
            thread::spawn(move || {
                run_telemetry_worker(worker_app, worker_state);
            });
        }

        emitted.unwrap_or_else(|| self.snapshot())
    }
}

impl Default for TelemetryState {
    fn default() -> Self {
        Self::new()
    }
}

fn now_epoch_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

fn parse_bool_token(value: &str) -> Option<bool> {
    match value.trim().to_ascii_lowercase().as_str() {
        "true" | "1" => Some(true),
        "false" | "0" => Some(false),
        _ => None,
    }
}

fn battery_status_label(code: i32) -> &'static str {
    match code {
        2 => "Charging",
        3 => "Discharging",
        4 => "Not charging",
        5 => "Full",
        _ => "Unknown",
    }
}

/// Parse `adb shell dumpsys battery` stdout into structured battery telemetry.
pub fn parse_dumpsys_battery(output: &str) -> Option<BatteryTelemetry> {
    let mut level_raw: Option<i32> = None;
    let mut scale_raw: Option<i32> = None;
    let mut temp_raw: Option<i32> = None;
    let mut status_code: Option<i32> = None;
    let mut ac_powered = false;
    let mut usb_powered = false;
    let mut wireless_powered = false;
    let mut dock_powered = false;
    let mut saw_any_field = false;

    for raw_line in output.lines() {
        let line = raw_line.trim();
        let Some((key_raw, value_raw)) = line.split_once(':') else {
            continue;
        };
        let key = key_raw.trim().to_ascii_lowercase();
        let value = value_raw.trim();

        match key.as_str() {
            "level" => {
                if let Ok(parsed) = value.parse::<i32>() {
                    level_raw = Some(parsed);
                    saw_any_field = true;
                }
            }
            "scale" => {
                if let Ok(parsed) = value.parse::<i32>() {
                    scale_raw = Some(parsed);
                    saw_any_field = true;
                }
            }
            "temperature" => {
                if let Ok(parsed) = value.parse::<i32>() {
                    temp_raw = Some(parsed);
                    saw_any_field = true;
                }
            }
            "status" => {
                if let Ok(parsed) = value.parse::<i32>() {
                    status_code = Some(parsed);
                    saw_any_field = true;
                }
            }
            "ac powered" => {
                if let Some(flag) = parse_bool_token(value) {
                    ac_powered = flag;
                    saw_any_field = true;
                }
            }
            "usb powered" => {
                if let Some(flag) = parse_bool_token(value) {
                    usb_powered = flag;
                    saw_any_field = true;
                }
            }
            "wireless powered" => {
                if let Some(flag) = parse_bool_token(value) {
                    wireless_powered = flag;
                    saw_any_field = true;
                }
            }
            "dock powered" => {
                if let Some(flag) = parse_bool_token(value) {
                    dock_powered = flag;
                    saw_any_field = true;
                }
            }
            _ => {}
        }
    }

    if !saw_any_field {
        return None;
    }

    let level = level_raw.and_then(|lvl| {
        if lvl < 0 {
            return None;
        }
        let pct = match scale_raw {
            Some(scale) if scale > 0 && scale != 100 => {
                ((i64::from(lvl) * 100) / i64::from(scale)).clamp(0, 100) as u8
            }
            _ => lvl.clamp(0, 100) as u8,
        };
        Some(pct)
    });

    let temperature_c = temp_raw.and_then(|tenths| {
        if (-400..=1200).contains(&tenths) {
            Some((tenths as f32) / 10.0)
        } else {
            None
        }
    });

    let plugged = ac_powered || usb_powered || wireless_powered || dock_powered;
    let power_source = if ac_powered {
        Some("AC".to_string())
    } else if usb_powered {
        Some("USB".to_string())
    } else if wireless_powered {
        Some("Wireless".to_string())
    } else if dock_powered {
        Some("Dock".to_string())
    } else {
        None
    };

    let charging = match status_code {
        Some(2) => true,
        Some(3..=5) => false,
        _ => plugged,
    };

    let status = status_code.map(|code| battery_status_label(code).to_string());

    if level.is_none() && temperature_c.is_none() && status.is_none() && !plugged {
        return None;
    }

    Some(BatteryTelemetry {
        level,
        charging,
        plugged,
        power_source,
        status,
        temperature_c,
    })
}

fn poll_battery_blocking(engine: &EngineState, serial: &str) -> Result<BatteryTelemetry, String> {
    let output = engine.run_adb(
        &["-s", serial, "shell", "dumpsys", "battery"],
        BATTERY_CMD_TIMEOUT,
    )?;

    if !output.success {
        let stderr = output.stderr.trim();
        let stdout = output.stdout.trim();
        let detail = if !stderr.is_empty() { stderr } else { stdout };
        return Err(if detail.is_empty() {
            "Failed to read battery telemetry.".to_string()
        } else {
            detail.chars().take(180).collect()
        });
    }

    parse_dumpsys_battery(&output.stdout)
        .ok_or_else(|| "Unable to parse dumpsys battery output.".to_string())
}

fn collect_sample(
    engine: &EngineState,
    target: &TelemetryTarget,
) -> (Option<BatteryTelemetry>, Option<u64>, Option<String>) {
    let mut error_note: Option<String> = None;

    let battery = match target.adb_serial.as_deref() {
        Some(serial) => match poll_battery_blocking(engine, serial) {
            Ok(data) => Some(data),
            Err(err) => {
                error_note = Some(err);
                None
            }
        },
        None => None,
    };

    let ping_ms = target.wifi_endpoint.as_ref().and_then(|(host, port)| {
        let probe = probe_tcp_blocking(host, *port, TELEMETRY_PING_TIMEOUT);
        if probe.reachable {
            probe.latency_ms
        } else {
            if error_note.is_none() {
                error_note = Some(probe.message);
            }
            None
        }
    });

    (battery, ping_ms, error_note)
}

fn run_telemetry_worker(app: AppHandle, state: TelemetryState) {
    let (lock, cvar) = &*state.inner;
    let engine = app
        .try_state::<EngineState>()
        .map(|s| s.inner().clone())
        .unwrap_or_else(|| EngineState::with_resource_dir(app.path().resource_dir().ok()));

    loop {
        let (target, generation) = {
            let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
            if guard.shutdown {
                guard.worker_running = false;
                return;
            }
            match guard.effective_target() {
                Some(target) => (target, guard.generation),
                None => {
                    guard.worker_running = false;
                    return;
                }
            }
        };

        let (battery, ping_ms, error_note) = collect_sample(&engine, &target);
        let sampled_at = now_epoch_ms();

        let emitted = {
            let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
            if guard.shutdown {
                guard.worker_running = false;
                return;
            }
            if guard.generation != generation {
                // Target changed or was cleared while polling; skip emitting stale data and loop immediately.
                continue;
            }

            let snapshot = TelemetrySnapshot {
                target: Some(target.label.clone()),
                active: true,
                is_wifi: target.is_wifi(),
                battery,
                ping_ms,
                fps: guard.live_fps,
                updated_at_ms: Some(sampled_at),
                error: error_note,
            };
            guard.latest = snapshot.clone();
            snapshot
        };

        let _ = app.emit(TELEMETRY_EVENT_NAME, &emitted);

        // Sleep until POLL_INTERVAL elapses OR a target change / shutdown wakes us immediately.
        let mut guard = lock.lock().unwrap_or_else(|e| e.into_inner());
        let deadline = std::time::Instant::now() + POLL_INTERVAL;
        while !guard.shutdown && guard.generation == generation {
            let remaining = deadline.saturating_duration_since(std::time::Instant::now());
            if remaining.is_zero() {
                break;
            }
            let (next_guard, wait_res) = cvar
                .wait_timeout(guard, remaining)
                .unwrap_or_else(|e| e.into_inner());
            guard = next_guard;
            if wait_res.timed_out() {
                break;
            }
        }
    }
}

#[tauri::command]
pub fn get_telemetry(state: State<'_, TelemetryState>) -> TelemetrySnapshot {
    state.snapshot()
}

#[tauri::command]
pub fn set_telemetry_target(
    app: AppHandle,
    state: State<'_, TelemetryState>,
    serial: Option<String>,
    wifi_host: Option<String>,
    wifi_port: Option<u16>,
) -> Result<TelemetrySnapshot, String> {
    let serial_trimmed = serial.as_deref().map(str::trim).filter(|s| !s.is_empty());
    let host_trimmed = wifi_host
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());

    let target = if let Some(raw_serial) = serial_trimmed {
        Some(TelemetryTarget::from_serial(raw_serial)?)
    } else if let Some(raw_host) = host_trimmed {
        let port = wifi_port.unwrap_or(5555);
        Some(TelemetryTarget::from_wifi(raw_host, port)?)
    } else {
        None
    };

    Ok(state.set_selected_target(&app, target))
}

#[cfg(test)]
mod tests {
    use super::{parse_dumpsys_battery, BatteryTelemetry, TelemetryTarget};

    #[test]
    fn parses_standard_charging_dumpsys_battery() {
        let sample = "\
Current Battery Service state:\r\n\
  AC powered: false\r\n\
  USB powered: true\r\n\
  Wireless powered: false\r\n\
  Dock powered: false\r\n\
  Max charging current: 500000\r\n\
  Max charging voltage: 5000000\r\n\
  status: 2\r\n\
  health: 2\r\n\
  present: true\r\n\
  level: 78\r\n\
  scale: 100\r\n\
  voltage: 4125\r\n\
  temperature: 315\r\n\
  technology: Li-ion\r\n\
";

        let parsed = parse_dumpsys_battery(sample).expect("valid battery output");
        assert_eq!(
            parsed,
            BatteryTelemetry {
                level: Some(78),
                charging: true,
                plugged: true,
                power_source: Some("USB".to_string()),
                status: Some("Charging".to_string()),
                temperature_c: Some(31.5),
            }
        );
    }

    #[test]
    fn parses_discharging_and_custom_scale_battery() {
        let sample = "\
Current Battery Service state:
  AC powered: false
  USB powered: false
  Wireless powered: false
  status: 3
  level: 150
  scale: 200
  temperature: 284
";

        let parsed = parse_dumpsys_battery(sample).expect("valid scaled battery output");
        assert_eq!(parsed.level, Some(75));
        assert!(!parsed.charging);
        assert!(!parsed.plugged);
        assert_eq!(parsed.power_source, None);
        assert_eq!(parsed.status.as_deref(), Some("Discharging"));
        assert_eq!(parsed.temperature_c, Some(28.4));
    }

    #[test]
    fn parses_full_battery_on_ac_power() {
        let sample = "\
Current Battery Service state:
  AC powered: true
  USB powered: false
  Wireless powered: false
  status: 5
  level: 100
  scale: 100
  temperature: 260
";

        let parsed = parse_dumpsys_battery(sample).expect("valid full battery output");
        assert_eq!(parsed.level, Some(100));
        assert!(!parsed.charging);
        assert!(parsed.plugged);
        assert_eq!(parsed.power_source.as_deref(), Some("AC"));
        assert_eq!(parsed.status.as_deref(), Some("Full"));
        assert_eq!(parsed.temperature_c, Some(26.0));
    }

    #[test]
    fn returns_none_for_invalid_or_empty_battery_output() {
        assert_eq!(parse_dumpsys_battery(""), None);
        assert_eq!(parse_dumpsys_battery("error: device offline\n"), None);
        assert_eq!(
            parse_dumpsys_battery("Current Battery Service state:\n"),
            None
        );
    }

    #[test]
    fn distinguishes_usb_and_wifi_telemetry_targets() {
        let usb = TelemetryTarget::from_serial("DEV00123456").expect("valid USB serial");
        assert!(!usb.is_wifi());
        assert_eq!(usb.wifi_endpoint, None);

        let wifi = TelemetryTarget::from_serial("198.51.100.42:5555").expect("valid Wi-Fi serial");
        assert!(wifi.is_wifi());
        assert_eq!(wifi.wifi_endpoint, Some(("198.51.100.42".to_string(), 5555)));
    }
}
