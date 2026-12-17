use crate::engine::EngineState;
use crate::process::CommandOutput;
use serde::{Deserialize, Serialize};
use std::io;
use std::net::{IpAddr, Ipv4Addr, SocketAddr, TcpStream, ToSocketAddrs};
use std::sync::mpsc;
use std::thread;
use std::time::{Duration, Instant};
use tauri::State;

pub const TCP_PROBE_TIMEOUT: Duration = Duration::from_secs(2);
const ADB_LIST_TIMEOUT: Duration = Duration::from_secs(6);
const ADB_TCPIP_TIMEOUT: Duration = Duration::from_secs(10);
const ADB_CONNECT_TIMEOUT: Duration = Duration::from_secs(8);
const ADB_WIFI_DETECT_TIMEOUT: Duration = Duration::from_secs(4);
const ADB_BRIGHTNESS_TIMEOUT: Duration = Duration::from_secs(4);
const MIN_BRIGHTNESS_SCALE: u32 = 100;
const MAX_BRIGHTNESS_SCALE: u32 = 65_535;
const DEFAULT_BRIGHTNESS_MAX_8BIT: u32 = 255;
const FALLBACK_BRIGHTNESS_MAX_12BIT: u32 = 4095;

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum DeviceTransport {
    Usb,
    Wifi,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AdbDevice {
    pub serial: String,
    pub state: String,
    pub model: Option<String>,
    pub transport: DeviceTransport,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum TcpProbeStatus {
    Reachable,
    Refused,
    Unreachable,
    Timeout,
    InvalidTarget,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct TcpProbeResult {
    pub host: String,
    pub port: u16,
    pub reachable: bool,
    pub status: TcpProbeStatus,
    pub latency_ms: Option<u64>,
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AdbActionResult {
    pub success: bool,
    pub message: String,
    pub target: Option<String>,
    pub probe: Option<TcpProbeResult>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct DeviceBrightness {
    pub percent: u8,
    pub raw: u32,
    pub max_raw: u32,
    pub auto_mode: bool,
}

pub fn validate_serial(serial: &str) -> Result<String, String> {
    let trimmed = serial.trim();
    if trimmed.is_empty() {
        return Err("Device serial cannot be empty.".to_string());
    }
    if trimmed.starts_with('-') {
        return Err("Device serial cannot start with '-'.".to_string());
    }
    if trimmed
        .chars()
        .any(|c| c.is_control() || c.is_whitespace())
    {
        return Err("Device serial contains invalid characters.".to_string());
    }
    Ok(trimmed.to_string())
}

pub fn validate_host_port(host: &str, port: u16) -> Result<(String, u16), String> {
    let trimmed = host.trim();
    let unbracketed = trimmed
        .strip_prefix('[')
        .and_then(|s| s.strip_suffix(']'))
        .unwrap_or(trimmed);

    if unbracketed.is_empty() {
        return Err("Host cannot be empty.".to_string());
    }
    if unbracketed.starts_with('-') {
        return Err("Host cannot start with '-'.".to_string());
    }
    if unbracketed
        .chars()
        .any(|c| c.is_control() || c.is_whitespace() || c == '/' || c == '\\')
    {
        return Err("Host contains invalid characters.".to_string());
    }
    if port == 0 {
        return Err("Port must be between 1 and 65535.".to_string());
    }
    Ok((unbracketed.to_string(), port))
}

pub fn format_wifi_target(host: &str, port: u16) -> String {
    let clean = host
        .trim()
        .strip_prefix('[')
        .and_then(|s| s.strip_suffix(']'))
        .unwrap_or(host.trim());
    if clean.contains(':') {
        format!("[{clean}]:{port}")
    } else {
        format!("{clean}:{port}")
    }
}

pub fn split_host_port(value: &str) -> Option<(String, u16)> {
    let trimmed = value.trim();
    if trimmed.is_empty() {
        return None;
    }

    if let Some(rest) = trimmed.strip_prefix('[') {
        let (host, port_str) = rest.split_once("]:")?;
        let port = port_str.parse::<u16>().ok()?;
        if host.is_empty() || port == 0 {
            return None;
        }
        return Some((host.to_string(), port));
    }

    let (host, port_str) = trimmed.rsplit_once(':')?;
    // Bare IPv6 addresses without brackets contain multiple colons and no unambiguous port.
    if host.is_empty() || host.contains(':') {
        return None;
    }
    let port = port_str.parse::<u16>().ok()?;
    if port == 0 {
        return None;
    }
    Some((host.to_string(), port))
}

pub(crate) fn looks_like_wifi_serial(serial: &str) -> bool {
    if serial.contains("._adb-tls-connect._tcp") || serial.contains("._adb._tcp") {
        return true;
    }
    split_host_port(serial).is_some()
}

pub fn parse_adb_devices(output: &str) -> Vec<AdbDevice> {
    let mut devices = Vec::new();

    for raw_line in output.lines() {
        let line = raw_line.trim();
        if line.is_empty()
            || line.eq_ignore_ascii_case("List of devices attached")
            || line.starts_with('*')
        {
            continue;
        }

        let mut parts = line.splitn(2, char::is_whitespace);
        let Some(serial) = parts.next().filter(|s| !s.is_empty()) else {
            continue;
        };
        let rest = parts.next().map(str::trim_start).unwrap_or("");
        if rest.is_empty() {
            continue;
        }

        let (state, metadata_str) = if let Some(after) = rest.strip_prefix("no permissions") {
            ("no permissions".to_string(), after.trim_start())
        } else {
            let mut state_split = rest.splitn(2, char::is_whitespace);
            let Some(st) = state_split.next().filter(|s| !s.is_empty()) else {
                continue;
            };
            (
                st.to_string(),
                state_split.next().map(str::trim_start).unwrap_or(""),
            )
        };

        let mut model: Option<String> = None;
        let mut has_usb_token = false;

        for token in metadata_str.split_whitespace() {
            if token.starts_with("usb:") {
                has_usb_token = true;
            } else if let Some(raw_model) = token.strip_prefix("model:") {
                let normalized = raw_model.replace('_', " ").trim().to_string();
                if !normalized.is_empty() {
                    model = Some(normalized);
                }
            }
        }

        let transport = if has_usb_token {
            DeviceTransport::Usb
        } else if looks_like_wifi_serial(serial) {
            DeviceTransport::Wifi
        } else {
            DeviceTransport::Usb
        };

        devices.push(AdbDevice {
            serial: serial.to_string(),
            state,
            model,
            transport,
        });
    }

    devices
}

fn classify_connect_error(err: &io::Error) -> TcpProbeStatus {
    match err.kind() {
        io::ErrorKind::ConnectionRefused => return TcpProbeStatus::Refused,
        io::ErrorKind::TimedOut | io::ErrorKind::WouldBlock => return TcpProbeStatus::Timeout,
        io::ErrorKind::HostUnreachable
        | io::ErrorKind::NetworkUnreachable
        | io::ErrorKind::NetworkDown
        | io::ErrorKind::AddrNotAvailable => return TcpProbeStatus::Unreachable,
        _ => {}
    }

    if let Some(code) = err.raw_os_error() {
        #[cfg(unix)]
        {
            if code == libc::ECONNREFUSED {
                return TcpProbeStatus::Refused;
            }
            if code == libc::ETIMEDOUT {
                return TcpProbeStatus::Timeout;
            }
            if code == libc::EHOSTUNREACH
                || code == libc::ENETUNREACH
                || code == libc::ENETDOWN
                || code == libc::EHOSTDOWN
            {
                return TcpProbeStatus::Unreachable;
            }
        }

        #[cfg(target_os = "windows")]
        {
            const WSAENETDOWN: i32 = 10050;
            const WSAENETUNREACH: i32 = 10051;
            const WSAETIMEDOUT: i32 = 10060;
            const WSAECONNREFUSED: i32 = 10061;
            const WSAEHOSTDOWN: i32 = 10064;
            const WSAEHOSTUNREACH: i32 = 10065;

            match code {
                WSAECONNREFUSED => return TcpProbeStatus::Refused,
                WSAETIMEDOUT => return TcpProbeStatus::Timeout,
                WSAENETDOWN | WSAENETUNREACH | WSAEHOSTDOWN | WSAEHOSTUNREACH => {
                    return TcpProbeStatus::Unreachable;
                }
                _ => {}
            }
        }
    }

    TcpProbeStatus::Unreachable
}

fn resolve_socket_addrs(
    host: &str,
    port: u16,
    timeout: Duration,
) -> Result<Vec<SocketAddr>, TcpProbeStatus> {
    if let Ok(ip) = host.parse::<IpAddr>() {
        return Ok(vec![SocketAddr::new(ip, port)]);
    }

    let target = (host.to_string(), port);
    let (tx, rx) = mpsc::sync_channel(1);
    thread::spawn(move || {
        let resolved = target.to_socket_addrs().map(|iter| iter.collect::<Vec<_>>());
        let _ = tx.send(resolved);
    });

    match rx.recv_timeout(timeout) {
        Ok(Ok(addrs)) if !addrs.is_empty() => Ok(addrs),
        Ok(Ok(_)) | Ok(Err(_)) | Err(mpsc::RecvTimeoutError::Disconnected) => {
            Err(TcpProbeStatus::Unreachable)
        }
        Err(mpsc::RecvTimeoutError::Timeout) => Err(TcpProbeStatus::Timeout),
    }
}

fn status_message(status: TcpProbeStatus, timeout: Duration) -> String {
    match status {
        TcpProbeStatus::Reachable => "TCP port is reachable.".to_string(),
        TcpProbeStatus::Refused => {
            "Connection refused — ADB over TCP/IP is not enabled on this port. Connect via USB and enable TCP/IP first.".to_string()
        }
        TcpProbeStatus::Unreachable => {
            "Host is unreachable — check that the device and computer are on the same network.".to_string()
        }
        TcpProbeStatus::Timeout => {
            format!(
                "Timed out after {}s — host did not respond (check Wi-Fi, VPN, or firewall).",
                timeout.as_secs().max(1)
            )
        }
        TcpProbeStatus::InvalidTarget => "Invalid host or port.".to_string(),
    }
}

/// Non-blocking (from the Tauri runtime perspective when called via `spawn_blocking`)
/// bounded TCP connect probe that classifies reachability before running `adb connect`.
pub fn probe_tcp_blocking(host: &str, port: u16, timeout: Duration) -> TcpProbeResult {
    let (clean_host, valid_port) = match validate_host_port(host, port) {
        Ok(pair) => pair,
        Err(message) => {
            return TcpProbeResult {
                host: host.trim().to_string(),
                port,
                reachable: false,
                status: TcpProbeStatus::InvalidTarget,
                latency_ms: None,
                message,
            };
        }
    };

    let started = Instant::now();
    let addrs = match resolve_socket_addrs(&clean_host, valid_port, timeout) {
        Ok(addrs) => addrs,
        Err(status) => {
            let message = if status == TcpProbeStatus::Unreachable {
                "Host could not be resolved or is unreachable — check the IP address or hostname."
                    .to_string()
            } else {
                status_message(status, timeout)
            };
            return TcpProbeResult {
                host: clean_host,
                port: valid_port,
                reachable: false,
                status,
                latency_ms: None,
                message,
            };
        }
    };

    let mut last_status = TcpProbeStatus::Timeout;

    for addr in addrs {
        let elapsed = started.elapsed();
        if elapsed >= timeout {
            last_status = TcpProbeStatus::Timeout;
            break;
        }
        let remaining = timeout.saturating_sub(elapsed);

        match TcpStream::connect_timeout(&addr, remaining) {
            Ok(stream) => {
                drop(stream);
                let latency_ms = started.elapsed().as_millis() as u64;
                return TcpProbeResult {
                    host: clean_host,
                    port: valid_port,
                    reachable: true,
                    status: TcpProbeStatus::Reachable,
                    latency_ms: Some(latency_ms),
                    message: status_message(TcpProbeStatus::Reachable, timeout),
                };
            }
            Err(err) => {
                let classified = classify_connect_error(&err);
                // Prefer reporting ConnectionRefused over a secondary timeout/unreachable error.
                if classified == TcpProbeStatus::Refused || last_status != TcpProbeStatus::Refused {
                    last_status = classified;
                }
            }
        }
    }

    TcpProbeResult {
        host: clean_host,
        port: valid_port,
        reachable: false,
        status: last_status,
        latency_ms: None,
        message: status_message(last_status, timeout),
    }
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

pub fn parse_adb_connect_output(output: &CommandOutput) -> (bool, String) {
    let text = combined_output(output);
    let lower = text.to_ascii_lowercase();

    let explicit_failure = lower.contains("cannot connect")
        || lower.contains("unable to connect")
        || lower.contains("failed to connect")
        || lower.contains("connection refused")
        || lower.contains("failed to authenticate");

    let explicit_success =
        lower.contains("already connected to") || lower.contains("connected to");

    if output.success && explicit_success && !explicit_failure {
        (true, text)
    } else if !text.is_empty() {
        (false, text)
    } else {
        (false, "ADB failed to connect over Wi-Fi.".to_string())
    }
}

fn parse_valid_wifi_ipv4(raw: &str) -> Option<String> {
    let candidate = raw.trim().split('/').next()?.trim();
    let ip: Ipv4Addr = candidate.parse().ok()?;
    if ip.is_loopback()
        || ip.is_link_local()
        || ip.is_unspecified()
        || ip.is_multicast()
        || ip.is_broadcast()
    {
        return None;
    }
    Some(ip.to_string())
}

fn extract_route_token<'a>(tokens: &[&'a str], key: &str) -> Option<&'a str> {
    tokens
        .windows(2)
        .find(|pair| pair[0] == key)
        .map(|pair| pair[1])
}

/// Parse a device's active Wi-Fi IPv4 from `adb shell ip route` output, preferring `wlan0`
/// (then other `wlan*` interfaces, then other non-loopback interfaces) while rejecting
/// loopback (`127.*`) and link-local (`169.254.*`) addresses.
pub fn parse_ip_route_wifi_ip(output: &str) -> Option<String> {
    let mut wlan_other: Option<String> = None;
    let mut non_loopback_other: Option<String> = None;

    for raw_line in output.lines() {
        let tokens: Vec<&str> = raw_line.split_whitespace().collect();
        if tokens.is_empty() {
            continue;
        }
        let dev = extract_route_token(&tokens, "dev");
        let Some(src_raw) = extract_route_token(&tokens, "src") else {
            continue;
        };
        let Some(ip) = parse_valid_wifi_ipv4(src_raw) else {
            continue;
        };

        if matches!(dev, Some("lo")) || dev.is_some_and(|iface| iface.starts_with("lo")) {
            continue;
        }

        if dev == Some("wlan0") {
            return Some(ip);
        }
        if dev.is_some_and(|iface| iface.starts_with("wlan")) {
            if wlan_other.is_none() {
                wlan_other = Some(ip);
            }
        } else if non_loopback_other.is_none() {
            non_loopback_other = Some(ip);
        }
    }

    wlan_other.or(non_loopback_other)
}

/// Parse `inet <IPv4>/...` from `adb shell ip -f inet addr show wlan0` output,
/// rejecting loopback (`127.*`) and link-local (`169.254.*`) addresses.
pub fn parse_ip_addr_wlan0(output: &str) -> Option<String> {
    for raw_line in output.lines() {
        let tokens: Vec<&str> = raw_line.split_whitespace().collect();
        for pair in tokens.windows(2) {
            if pair[0] == "inet" {
                if let Some(ip) = parse_valid_wifi_ipv4(pair[1]) {
                    return Some(ip);
                }
            }
        }
    }
    None
}

/// Parse a device's Wi-Fi IPv4 from `adb shell getprop dhcp.wlan0.ipaddress`.
pub fn parse_getprop_wifi_ip(output: &str) -> Option<String> {
    parse_valid_wifi_ipv4(output)
}

pub fn parse_brightness_u32(raw: &str) -> Option<u32> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || !trimmed.chars().all(|c| c.is_ascii_digit()) {
        return None;
    }
    trimmed.parse::<u32>().ok()
}

pub fn clamp_max_brightness(value: u32) -> u32 {
    value.clamp(MIN_BRIGHTNESS_SCALE, MAX_BRIGHTNESS_SCALE)
}

/// Parse integer maximum screen brightness from `dumpsys power` output.
/// Ignores normalized float fields (e.g. `1.0`) and values below the minimum scale.
pub fn parse_dumpsys_power_max_brightness(output: &str) -> Option<u32> {
    const KEYS: [&str; 4] = [
        "mscreenbrightnesssettingmaximum",
        "screenbrightnesssettingmaximum",
        "mscreenbrightnessrangemaximum",
        "screenbrightnessrangemaximum",
    ];

    for raw_line in output.lines() {
        let line = raw_line.trim();
        if line.is_empty() {
            continue;
        }
        let Some((lhs, rhs)) = line.split_once('=').or_else(|| line.split_once(':')) else {
            continue;
        };
        let key_lower = lhs.trim().to_ascii_lowercase();
        if !KEYS.iter().any(|k| key_lower.ends_with(k)) {
            continue;
        }
        let token = rhs
            .trim()
            .split(|c: char| c.is_whitespace() || c == ',' || c == ';' || c == ')')
            .next()
            .unwrap_or("");
        if let Some(val) = parse_brightness_u32(token) {
            if val >= MIN_BRIGHTNESS_SCALE {
                return Some(clamp_max_brightness(val));
            }
        }
    }

    None
}

/// Parse maximum screen brightness from `cat /sys/class/backlight/*/max_brightness`.
pub fn parse_sysfs_max_brightness(output: &str) -> Option<u32> {
    output
        .lines()
        .filter_map(parse_brightness_u32)
        .filter(|&val| val >= MIN_BRIGHTNESS_SCALE)
        .max()
        .map(clamp_max_brightness)
}

/// Resolve the brightness scale from optional `dumpsys power` / sysfs outputs, falling back to
/// `4095` if `current_raw > 255` (clamped if higher) or `255` otherwise.
pub fn resolve_max_brightness(
    dumpsys_output: Option<&str>,
    sysfs_output: Option<&str>,
    current_raw: u32,
) -> u32 {
    if let Some(max) = dumpsys_output.and_then(parse_dumpsys_power_max_brightness) {
        return max;
    }
    if let Some(max) = sysfs_output.and_then(parse_sysfs_max_brightness) {
        return max;
    }
    if current_raw > DEFAULT_BRIGHTNESS_MAX_8BIT {
        clamp_max_brightness(current_raw.max(FALLBACK_BRIGHTNESS_MAX_12BIT))
    } else {
        DEFAULT_BRIGHTNESS_MAX_8BIT
    }
}

pub fn brightness_raw_to_percent(raw: u32, max_raw: u32) -> u8 {
    let scale = clamp_max_brightness(max_raw);
    let clamped_raw = raw.min(scale);
    let pct = ((clamped_raw as f64 / scale as f64) * 100.0).round() as u32;
    pct.min(100) as u8
}

pub fn brightness_percent_to_raw(percent: u8, max_raw: u32) -> u32 {
    let clean_pct = percent.min(100);
    let scale = clamp_max_brightness(max_raw);
    if clean_pct == 0 {
        return 0;
    }
    let raw = ((clean_pct as f64 / 100.0) * scale as f64).round() as u32;
    raw.clamp(1, scale)
}

fn probe_max_brightness_blocking(engine: &EngineState, serial: &str, current_raw: u32) -> u32 {
    let dumpsys_out = engine
        .run_adb(
            &["-s", serial, "shell", "dumpsys", "power"],
            ADB_BRIGHTNESS_TIMEOUT,
        )
        .ok()
        .filter(|out| out.success)
        .map(|out| out.stdout);

    if let Some(max) = dumpsys_out
        .as_deref()
        .and_then(parse_dumpsys_power_max_brightness)
    {
        return max;
    }

    let sysfs_out = engine
        .run_adb(
            &[
                "-s",
                serial,
                "shell",
                "cat /sys/class/backlight/*/max_brightness 2>/dev/null",
            ],
            ADB_BRIGHTNESS_TIMEOUT,
        )
        .ok()
        .map(|out| out.stdout);

    resolve_max_brightness(dumpsys_out.as_deref(), sysfs_out.as_deref(), current_raw)
}

fn read_device_brightness_blocking(
    engine: &EngineState,
    serial: &str,
    known_max_raw: Option<u32>,
) -> Result<DeviceBrightness, String> {
    let mode_out = engine.run_adb(
        &[
            "-s",
            serial,
            "shell",
            "settings",
            "get",
            "system",
            "screen_brightness_mode",
        ],
        ADB_BRIGHTNESS_TIMEOUT,
    )?;
    if !mode_out.success {
        let details = combined_output(&mode_out);
        return Err(if details.is_empty() {
            "Failed to read device brightness mode.".to_string()
        } else {
            format!("Failed to read device brightness mode: {details}")
        });
    }
    let auto_mode = parse_brightness_u32(&mode_out.stdout) == Some(1);

    let level_out = engine.run_adb(
        &[
            "-s",
            serial,
            "shell",
            "settings",
            "get",
            "system",
            "screen_brightness",
        ],
        ADB_BRIGHTNESS_TIMEOUT,
    )?;
    if !level_out.success {
        let details = combined_output(&level_out);
        return Err(if details.is_empty() {
            "Failed to read device brightness level.".to_string()
        } else {
            format!("Failed to read device brightness level: {details}")
        });
    }

    let raw = parse_brightness_u32(&level_out.stdout)
        .ok_or_else(|| "Device did not report a numeric screen brightness value.".to_string())?;
    let max_raw = match known_max_raw {
        Some(known) => clamp_max_brightness(known),
        None => probe_max_brightness_blocking(engine, serial, raw),
    };
    let percent = brightness_raw_to_percent(raw, max_raw);

    Ok(DeviceBrightness {
        percent,
        raw,
        max_raw,
        auto_mode,
    })
}

pub(crate) fn scan_devices(engine_state: &EngineState) -> Result<Vec<AdbDevice>, String> {
    let output = engine_state.run_adb(&["devices", "-l"], ADB_LIST_TIMEOUT)?;

    if !output.success {
        let details = combined_output(&output);
        return Err(if details.is_empty() {
            match output.status_code {
                Some(code) => format!("adb devices failed (exit code {code})."),
                None => "adb devices failed.".to_string(),
            }
        } else {
            format!("adb devices failed: {details}")
        });
    }

    Ok(parse_adb_devices(&output.stdout))
}

#[derive(Serialize)]
pub struct ResetResult {
    success: bool,
    devices: Vec<AdbDevice>,
    error: Option<crate::diagnostics::FriendlyError>,
}

fn reset_step(engine: &EngineState, command: &str) -> Result<(), String> {
    let output = engine.run_adb(&[command], ADB_LIST_TIMEOUT)?;
    let detail = combined_output(&output).to_ascii_lowercase();
    if output.success
        || (command == "kill-server"
            && [
                "not running",
                "connection refused",
                "actively refused",
                "10061",
            ]
            .iter()
            .any(|reason| detail.contains(reason)))
    {
        Ok(())
    } else {
        Err(format!("adb {command} failed: {detail}"))
    }
}

#[tauri::command]
pub async fn reset_adb_connection(
    engine: State<'_, EngineState>,
    state: State<'_, crate::session::AppState>,
) -> Result<ResetResult, crate::diagnostics::FriendlyError> {
    use crate::diagnostics::classify;
    state.diagnostics().attempt("Reset connection");
    let failed = |reason: String| {
        let error = classify(&reason);
        state
            .diagnostics()
            .fail(&error, &reason, "", &Err(reason.clone()));
        error
    };
    let worker = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || reset_step(&worker, "kill-server"))
        .await
        .unwrap_or_else(|_| Err("ADB server stop failed".into()))
        .map_err(failed)?;
    tokio::time::sleep(Duration::from_millis(1000)).await;
    let worker = engine.inner().clone();
    let devices = tauri::async_runtime::spawn_blocking(move || {
        reset_step(&worker, "start-server")?;
        scan_devices(&worker)
    })
    .await
    .unwrap_or_else(|_| Err("ADB server restart failed".into()))
    .map_err(failed)?;
    let error = if devices.iter().any(|d| d.state == "device") {
        None
    } else if devices.is_empty() {
        Some(classify("no devices"))
    } else {
        Some(classify(
            &devices
                .iter()
                .map(|d| d.state.as_str())
                .collect::<Vec<_>>()
                .join(" "),
        ))
    };
    if let Some(error) = &error {
        state.diagnostics().fail(
            error,
            "No ready device after reset",
            "",
            &Ok(devices.clone()),
        );
    }
    Ok(ResetResult {
        success: true,
        devices,
        error,
    })
}

#[tauri::command]
pub async fn list_devices(engine: State<'_, EngineState>) -> Result<Vec<AdbDevice>, String> {
    let engine_state = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || scan_devices(&engine_state))
        .await
        .map_err(|err| format!("Failed to list ADB devices: {err}"))?
}

#[tauri::command]
pub async fn probe_tcp(host: String, port: u16) -> Result<TcpProbeResult, String> {
    tauri::async_runtime::spawn_blocking(move || probe_tcp_blocking(&host, port, TCP_PROBE_TIMEOUT))
        .await
        .map_err(|err| format!("TCP probe task failed: {err}"))
}

#[tauri::command]
pub async fn enable_tcpip(
    engine: State<'_, EngineState>,
    serial: String,
    port: u16,
) -> Result<AdbActionResult, String> {
    let clean_serial = validate_serial(&serial)?;
    if port == 0 {
        return Err("Port must be between 1 and 65535.".to_string());
    }
    let engine_state = engine.inner().clone();

    tauri::async_runtime::spawn_blocking(move || {
        let port_str = port.to_string();
        let output = engine_state.run_adb(
            &["-s", clean_serial.as_str(), "tcpip", port_str.as_str()],
            ADB_TCPIP_TIMEOUT,
        )?;

        let details = combined_output(&output);
        if output.success {
            let message = if details.is_empty() {
                format!("Enabled ADB over TCP/IP on port {port}.")
            } else {
                details
            };
            Ok(AdbActionResult {
                success: true,
                message,
                target: Some(clean_serial),
                probe: None,
            })
        } else {
            let message = if details.is_empty() {
                format!("Failed to enable TCP/IP mode on port {port}.")
            } else {
                details
            };
            Ok(AdbActionResult {
                success: false,
                message,
                target: Some(clean_serial),
                probe: None,
            })
        }
    })
    .await
    .map_err(|err| format!("Failed to enable TCP/IP mode: {err}"))?
}

#[tauri::command]
pub async fn connect_wifi(
    engine: State<'_, EngineState>,
    host: String,
    port: u16,
) -> Result<AdbActionResult, String> {
    let (clean_host, valid_port) = validate_host_port(&host, port)?;
    let engine_state = engine.inner().clone();

    tauri::async_runtime::spawn_blocking(move || {
        let target = format_wifi_target(&clean_host, valid_port);
        let probe = probe_tcp_blocking(&clean_host, valid_port, TCP_PROBE_TIMEOUT);
        if !probe.reachable {
            return Ok(AdbActionResult {
                success: false,
                message: probe.message.clone(),
                target: Some(target),
                probe: Some(probe),
            });
        }

        let output = engine_state.run_adb(&["connect", target.as_str()], ADB_CONNECT_TIMEOUT)?;

        let (success, message) = parse_adb_connect_output(&output);
        Ok(AdbActionResult {
            success,
            message,
            target: Some(target),
            probe: Some(probe),
        })
    })
    .await
    .map_err(|err| format!("Wi-Fi connect task failed: {err}"))?
}

#[tauri::command]
pub async fn detect_device_wifi_ip(
    engine: State<'_, EngineState>,
    serial: String,
) -> Result<Option<String>, String> {
    let clean_serial = validate_serial(&serial)?;
    let engine_state = engine.inner().clone();

    tauri::async_runtime::spawn_blocking(move || {
        let route_out = engine_state.run_adb(
            &["-s", clean_serial.as_str(), "shell", "ip", "route"],
            ADB_WIFI_DETECT_TIMEOUT,
        )?;
        if route_out.success {
            if let Some(ip) = parse_ip_route_wifi_ip(&route_out.stdout) {
                return Ok(Some(ip));
            }
        }

        let addr_out = engine_state.run_adb(
            &[
                "-s",
                clean_serial.as_str(),
                "shell",
                "ip",
                "-f",
                "inet",
                "addr",
                "show",
                "wlan0",
            ],
            ADB_WIFI_DETECT_TIMEOUT,
        )?;
        if addr_out.success {
            if let Some(ip) = parse_ip_addr_wlan0(&addr_out.stdout) {
                return Ok(Some(ip));
            }
        }

        let prop_out = engine_state.run_adb(
            &[
                "-s",
                clean_serial.as_str(),
                "shell",
                "getprop",
                "dhcp.wlan0.ipaddress",
            ],
            ADB_WIFI_DETECT_TIMEOUT,
        )?;
        if prop_out.success {
            if let Some(ip) = parse_getprop_wifi_ip(&prop_out.stdout) {
                return Ok(Some(ip));
            }
        }

        Ok(None)
    })
    .await
    .map_err(|err| format!("Wi-Fi IP detection task failed: {err}"))?
}

#[tauri::command]
pub async fn get_device_brightness(
    engine: State<'_, EngineState>,
    serial: String,
) -> Result<DeviceBrightness, String> {
    let clean_serial = validate_serial(&serial)?;
    let engine_state = engine.inner().clone();

    tauri::async_runtime::spawn_blocking(move || {
        read_device_brightness_blocking(&engine_state, &clean_serial, None)
    })
    .await
    .map_err(|err| format!("Failed to read device brightness: {err}"))?
}

#[tauri::command]
pub async fn set_device_brightness(
    engine: State<'_, EngineState>,
    serial: String,
    percent: u8,
    max_raw: Option<u32>,
) -> Result<DeviceBrightness, String> {
    let clean_serial = validate_serial(&serial)?;
    let engine_state = engine.inner().clone();

    tauri::async_runtime::spawn_blocking(move || {
        let clean_percent = percent.min(100);
        let effective_max = match max_raw {
            Some(provided) => clamp_max_brightness(provided),
            None => {
                let current_raw = engine_state
                    .run_adb(
                        &[
                            "-s",
                            clean_serial.as_str(),
                            "shell",
                            "settings",
                            "get",
                            "system",
                            "screen_brightness",
                        ],
                        ADB_BRIGHTNESS_TIMEOUT,
                    )
                    .ok()
                    .filter(|out| out.success)
                    .and_then(|out| parse_brightness_u32(&out.stdout))
                    .unwrap_or(0);
                probe_max_brightness_blocking(&engine_state, &clean_serial, current_raw)
            }
        };

        let target_raw = brightness_percent_to_raw(clean_percent, effective_max);
        let raw_str = target_raw.to_string();

        let mode_out = engine_state.run_adb(
            &[
                "-s",
                clean_serial.as_str(),
                "shell",
                "settings",
                "put",
                "system",
                "screen_brightness_mode",
                "0",
            ],
            ADB_BRIGHTNESS_TIMEOUT,
        )?;
        if !mode_out.success {
            let details = combined_output(&mode_out);
            return Err(if details.is_empty() {
                "Failed to switch device to manual brightness mode.".to_string()
            } else {
                format!("Failed to switch device to manual brightness mode: {details}")
            });
        }

        let level_out = engine_state.run_adb(
            &[
                "-s",
                clean_serial.as_str(),
                "shell",
                "settings",
                "put",
                "system",
                "screen_brightness",
                raw_str.as_str(),
            ],
            ADB_BRIGHTNESS_TIMEOUT,
        )?;
        if !level_out.success {
            let details = combined_output(&level_out);
            return Err(if details.is_empty() {
                "Failed to update device brightness.".to_string()
            } else {
                format!("Failed to update device brightness: {details}")
            });
        }

        Ok(DeviceBrightness {
            percent: clean_percent,
            raw: target_raw,
            max_raw: effective_max,
            auto_mode: false,
        })
    })
    .await
    .map_err(|err| format!("Failed to set device brightness: {err}"))?
}

#[tauri::command]
pub async fn set_device_brightness_auto(
    engine: State<'_, EngineState>,
    serial: String,
) -> Result<DeviceBrightness, String> {
    let clean_serial = validate_serial(&serial)?;
    let engine_state = engine.inner().clone();

    tauri::async_runtime::spawn_blocking(move || {
        let mode_out = engine_state.run_adb(
            &[
                "-s",
                clean_serial.as_str(),
                "shell",
                "settings",
                "put",
                "system",
                "screen_brightness_mode",
                "1",
            ],
            ADB_BRIGHTNESS_TIMEOUT,
        )?;
        if !mode_out.success {
            let details = combined_output(&mode_out);
            return Err(if details.is_empty() {
                "Failed to enable adaptive brightness.".to_string()
            } else {
                format!("Failed to enable adaptive brightness: {details}")
            });
        }

        read_device_brightness_blocking(&engine_state, &clean_serial, None)
    })
    .await
    .map_err(|err| format!("Failed to enable adaptive brightness: {err}"))?
}

#[cfg(test)]
mod tests {
    use super::{
        brightness_percent_to_raw, brightness_raw_to_percent, clamp_max_brightness,
        classify_connect_error, format_wifi_target, parse_adb_connect_output, parse_adb_devices,
        parse_dumpsys_power_max_brightness, parse_getprop_wifi_ip, parse_ip_addr_wlan0,
        parse_ip_route_wifi_ip, parse_sysfs_max_brightness, probe_tcp_blocking,
        resolve_max_brightness, split_host_port, AdbDevice, DeviceTransport, TcpProbeStatus,
    };
    use crate::process::CommandOutput;
    use std::io;
    use std::time::Duration;

    #[test]
    fn parses_mixed_usb_and_wifi_adb_devices_output() {
        let sample = "\
* daemon not running; starting now at tcp:5037\r\n\
* daemon started successfully\r\n\
List of devices attached\r\n\
DEV00123456            device usb:1-2 product:panther model:Pixel_7 device:panther transport_id:1\r\n\
WINUSB98765            device product:husky model:Pixel_8_Pro device:husky transport_id:2\r\n\
198.51.100.42:5555     device product:dm1q model:Galaxy_S24 device:dm1q transport_id:3\r\n\
[fd00::42]:5555        device model:Tablet_Pro transport_id:4\r\n\
adb-DEV00123456-abc._adb-tls-connect._tcp  device model:Pixel_7 transport_id:5\r\n\
203.0.113.19:5555      offline transport_id:6\r\n\
UNAUTH0001             unauthorized usb:1-3 transport_id:7\r\n\
NOPERM0002             no permissions (missing udev rules?) usb:1-4 transport_id:8\r\n\
";

        let devices = parse_adb_devices(sample);
        assert_eq!(
            devices,
            vec![
                AdbDevice {
                    serial: "DEV00123456".to_string(),
                    state: "device".to_string(),
                    model: Some("Pixel 7".to_string()),
                    transport: DeviceTransport::Usb,
                },
                AdbDevice {
                    serial: "WINUSB98765".to_string(),
                    state: "device".to_string(),
                    model: Some("Pixel 8 Pro".to_string()),
                    transport: DeviceTransport::Usb,
                },
                AdbDevice {
                    serial: "198.51.100.42:5555".to_string(),
                    state: "device".to_string(),
                    model: Some("Galaxy S24".to_string()),
                    transport: DeviceTransport::Wifi,
                },
                AdbDevice {
                    serial: "[fd00::42]:5555".to_string(),
                    state: "device".to_string(),
                    model: Some("Tablet Pro".to_string()),
                    transport: DeviceTransport::Wifi,
                },
                AdbDevice {
                    serial: "adb-DEV00123456-abc._adb-tls-connect._tcp".to_string(),
                    state: "device".to_string(),
                    model: Some("Pixel 7".to_string()),
                    transport: DeviceTransport::Wifi,
                },
                AdbDevice {
                    serial: "203.0.113.19:5555".to_string(),
                    state: "offline".to_string(),
                    model: None,
                    transport: DeviceTransport::Wifi,
                },
                AdbDevice {
                    serial: "UNAUTH0001".to_string(),
                    state: "unauthorized".to_string(),
                    model: None,
                    transport: DeviceTransport::Usb,
                },
                AdbDevice {
                    serial: "NOPERM0002".to_string(),
                    state: "no permissions".to_string(),
                    model: None,
                    transport: DeviceTransport::Usb,
                },
            ]
        );
    }

    #[test]
    fn parses_empty_adb_devices_output() {
        let sample = "List of devices attached\n\n";
        assert!(parse_adb_devices(sample).is_empty());
    }

    #[test]
    fn formats_and_splits_wifi_targets() {
        assert_eq!(format_wifi_target("198.51.100.10", 5555), "198.51.100.10:5555");
        assert_eq!(format_wifi_target("fd00::10", 5555), "[fd00::10]:5555");
        assert_eq!(format_wifi_target("[fd00::10]", 5555), "[fd00::10]:5555");

        assert_eq!(
            split_host_port("198.51.100.10:5555"),
            Some(("198.51.100.10".to_string(), 5555))
        );
        assert_eq!(
            split_host_port("[fd00::10]:5555"),
            Some(("fd00::10".to_string(), 5555))
        );
        assert_eq!(split_host_port("DEV00123456"), None);
    }

    #[test]
    fn classifies_adb_connect_output_even_on_zero_exit_code() {
        let ok_out = CommandOutput {
            status_code: Some(0),
            success: true,
            stdout: "connected to 198.51.100.10:5555\n".to_string(),
            stderr: String::new(),
        };
        assert!(parse_adb_connect_output(&ok_out).0);

        let already_out = CommandOutput {
            status_code: Some(0),
            success: true,
            stdout: "already connected to 198.51.100.10:5555\n".to_string(),
            stderr: String::new(),
        };
        assert!(parse_adb_connect_output(&already_out).0);

        let refused_zero_exit = CommandOutput {
            status_code: Some(0),
            success: true,
            stdout: "cannot connect to 198.51.100.10:5555: Connection refused\n".to_string(),
            stderr: String::new(),
        };
        assert!(!parse_adb_connect_output(&refused_zero_exit).0);
    }

    #[test]
    fn classifies_tcp_probe_errors_and_invalid_targets() {
        assert_eq!(
            classify_connect_error(&io::Error::from(io::ErrorKind::ConnectionRefused)),
            TcpProbeStatus::Refused
        );
        assert_eq!(
            classify_connect_error(&io::Error::from(io::ErrorKind::TimedOut)),
            TcpProbeStatus::Timeout
        );
        assert_eq!(
            classify_connect_error(&io::Error::from(io::ErrorKind::WouldBlock)),
            TcpProbeStatus::Timeout
        );
        assert_eq!(
            classify_connect_error(&io::Error::from(io::ErrorKind::HostUnreachable)),
            TcpProbeStatus::Unreachable
        );
        assert_eq!(
            classify_connect_error(&io::Error::from(io::ErrorKind::NetworkUnreachable)),
            TcpProbeStatus::Unreachable
        );

        let empty_host = probe_tcp_blocking("", 5555, Duration::from_secs(1));
        assert!(!empty_host.reachable);
        assert_eq!(empty_host.status, TcpProbeStatus::InvalidTarget);

        let zero_port = probe_tcp_blocking("198.51.100.10", 0, Duration::from_secs(1));
        assert!(!zero_port.reachable);
        assert_eq!(zero_port.status, TcpProbeStatus::InvalidTarget);

        let bad_chars = probe_tcp_blocking("198.51.100.10 --flag", 5555, Duration::from_secs(1));
        assert!(!bad_chars.reachable);
        assert_eq!(bad_chars.status, TcpProbeStatus::InvalidTarget);
    }

    #[test]
    fn parses_wifi_ip_from_ip_route_preferring_wlan0_and_filtering_invalid_addrs() {
        let multi_route = "\
127.0.0.0/8 dev lo proto kernel scope link src 127.0.0.1\r\n\
169.254.0.0/16 dev wlan0 proto kernel scope link src 169.254.14.9\r\n\
10.8.0.0/24 dev tun0 proto kernel scope link src 10.8.0.2\r\n\
10.0.0.0/24 dev wlan0 proto kernel scope link src 10.0.0.25\r\n\
";
        assert_eq!(
            parse_ip_route_wifi_ip(multi_route).as_deref(),
            Some("10.0.0.25")
        );

        let non_wlan_only = "\
127.0.0.0/8 dev lo scope link src 127.0.0.1\n\
198.51.100.0/24 dev eth0 proto kernel scope link src 198.51.100.24\n\
";
        assert_eq!(
            parse_ip_route_wifi_ip(non_wlan_only).as_deref(),
            Some("198.51.100.24")
        );

        let loopback_and_link_local_only = "\
127.0.0.0/8 dev lo scope link src 127.0.0.1\n\
169.254.0.0/16 dev wlan0 scope link src 169.254.99.10\n\
";
        assert_eq!(parse_ip_route_wifi_ip(loopback_and_link_local_only), None);
    }

    #[test]
    fn parses_wifi_ip_from_ip_addr_show_wlan0_and_getprop_fallbacks() {
        let addr_output = "\
32: wlan0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc mq state UP group default qlen 3000\r\n\
    inet 169.254.1.5/16 scope link wlan0\r\n\
    inet 198.51.100.24/24 brd 198.51.100.255 scope global dynamic noprefixroute wlan0\r\n\
       valid_lft 86390sec preferred_lft 86390sec\r\n\
";
        assert_eq!(
            parse_ip_addr_wlan0(addr_output).as_deref(),
            Some("198.51.100.24")
        );
        assert_eq!(
            parse_ip_addr_wlan0("    inet 127.0.0.1/8 scope host lo\n"),
            None
        );

        assert_eq!(
            parse_getprop_wifi_ip("10.0.0.25\r\n").as_deref(),
            Some("10.0.0.25")
        );
        assert_eq!(parse_getprop_wifi_ip("169.254.22.3\n"), None);
        assert_eq!(parse_getprop_wifi_ip("127.0.0.1\n"), None);
        assert_eq!(parse_getprop_wifi_ip("\n"), None);
    }

    #[test]
    fn parses_dumpsys_power_and_sysfs_max_brightness_scales() {
        let dumpsys_255 = "\
POWER MANAGER (dumpsys power)\r\n\
  mScreenBrightnessSettingMinimum=1\r\n\
  mScreenBrightnessSettingMaximum=255\r\n\
  mScreenBrightnessSettingDefault=102\r\n";
        assert_eq!(parse_dumpsys_power_max_brightness(dumpsys_255), Some(255));

        let dumpsys_4095 = "\
  screenBrightnessSettingMinimum=1\n\
  screenBrightnessSettingMaximum=4095\n";
        assert_eq!(parse_dumpsys_power_max_brightness(dumpsys_4095), Some(4095));

        let dumpsys_float_ignored = "\
  mScreenBrightnessSettingMaximumFloat=1.0\n\
  mScreenBrightnessSettingMaximum=1\n";
        assert_eq!(
            parse_dumpsys_power_max_brightness(dumpsys_float_ignored),
            None
        );

        let sysfs_4095 = "255\n4095\n";
        assert_eq!(parse_sysfs_max_brightness(sysfs_4095), Some(4095));
        assert_eq!(parse_sysfs_max_brightness("255\r\n"), Some(255));
        assert_eq!(
            parse_sysfs_max_brightness("cat: /sys/class/backlight/*/max_brightness: No such file\n"),
            None
        );

        assert_eq!(resolve_max_brightness(Some(dumpsys_255), None, 128), 255);
        assert_eq!(resolve_max_brightness(None, Some(sysfs_4095), 512), 4095);
        assert_eq!(resolve_max_brightness(None, None, 180), 255);
        assert_eq!(resolve_max_brightness(None, None, 1200), 4095);
        assert_eq!(clamp_max_brightness(10), 100);
        assert_eq!(clamp_max_brightness(99_999), 65_535);
    }

    #[test]
    fn converts_brightness_percent_and_raw_across_scales_with_clamping() {
        // 8-bit scale (255)
        assert_eq!(brightness_percent_to_raw(0, 255), 0);
        assert_eq!(brightness_percent_to_raw(1, 255), 3);
        assert_eq!(brightness_percent_to_raw(50, 255), 128);
        assert_eq!(brightness_percent_to_raw(100, 255), 255);
        assert_eq!(brightness_percent_to_raw(150, 255), 255);

        assert_eq!(brightness_raw_to_percent(0, 255), 0);
        assert_eq!(brightness_raw_to_percent(128, 255), 50);
        assert_eq!(brightness_raw_to_percent(255, 255), 100);
        assert_eq!(brightness_raw_to_percent(400, 255), 100);

        // 12-bit scale (4095)
        assert_eq!(brightness_percent_to_raw(0, 4095), 0);
        assert_eq!(brightness_percent_to_raw(50, 4095), 2048);
        assert_eq!(brightness_percent_to_raw(100, 4095), 4095);

        assert_eq!(brightness_raw_to_percent(0, 4095), 0);
        assert_eq!(brightness_raw_to_percent(2048, 4095), 50);
        assert_eq!(brightness_raw_to_percent(4095, 4095), 100);
        assert_eq!(brightness_raw_to_percent(5000, 4095), 100);

        // Non-zero percent guarantees at least raw 1 even on minimum clamped scale
        assert_eq!(brightness_percent_to_raw(1, 100), 1);
    }
}
