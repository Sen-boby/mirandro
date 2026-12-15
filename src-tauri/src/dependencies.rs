use crate::process::{resolve_binary, run_command_with_timeout};
use serde::Serialize;
use std::time::Duration;

const VERSION_PROBE_TIMEOUT: Duration = Duration::from_secs(4);

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct DependencyStatus {
    pub scrcpy_found: bool,
    pub scrcpy_version: Option<String>,
    pub adb_found: bool,
    pub adb_version: Option<String>,
    pub os: String,
}

fn probe_tool(name: &str, parse_version: fn(&str) -> Option<String>) -> (bool, Option<String>) {
    let executable = resolve_binary(name);

    match run_command_with_timeout(&executable, ["--version"], VERSION_PROBE_TIMEOUT) {
        Ok(output) if output.success => {
            let raw = if output.stdout.trim().is_empty() {
                output.stderr
            } else {
                output.stdout
            };
            (true, parse_version(&raw))
        }
        _ => (false, None),
    }
}

fn parse_scrcpy_version(output: &str) -> Option<String> {
    let first_line = output.lines().map(str::trim).find(|line| !line.is_empty())?;
    let mut parts = first_line.split_whitespace();
    match (parts.next(), parts.next()) {
        (Some(bin), Some(ver)) if bin.eq_ignore_ascii_case("scrcpy") => Some(ver.to_string()),
        _ => Some(first_line.to_string()),
    }
}

fn parse_adb_version(output: &str) -> Option<String> {
    let mut bridge_version: Option<&str> = None;
    let mut tools_version: Option<&str> = None;
    let mut first_non_empty: Option<&str> = None;

    for line in output.lines().map(str::trim).filter(|line| !line.is_empty()) {
        if first_non_empty.is_none() {
            first_non_empty = Some(line);
        }
        if bridge_version.is_none() {
            if let Some(rest) = line.strip_prefix("Android Debug Bridge version ") {
                bridge_version = rest.split_whitespace().next();
                continue;
            }
        }
        if tools_version.is_none() {
            if let Some(rest) = line.strip_prefix("Version ") {
                tools_version = rest.split_whitespace().next();
            }
        }
    }

    match (bridge_version, tools_version) {
        (Some(bridge), Some(tools)) => Some(format!("{bridge} ({tools})")),
        (Some(bridge), None) => Some(bridge.to_string()),
        (None, Some(tools)) => Some(tools.to_string()),
        (None, None) => first_non_empty.map(str::to_string),
    }
}

pub fn collect_dependency_status() -> DependencyStatus {
    let (scrcpy_found, scrcpy_version) = probe_tool("scrcpy", parse_scrcpy_version);
    let (adb_found, adb_version) = probe_tool("adb", parse_adb_version);

    DependencyStatus {
        scrcpy_found,
        scrcpy_version,
        adb_found,
        adb_version,
        os: std::env::consts::OS.to_string(),
    }
}

#[tauri::command]
pub async fn check_dependencies() -> Result<DependencyStatus, String> {
    tauri::async_runtime::spawn_blocking(collect_dependency_status)
        .await
        .map_err(|err| format!("Failed to check dependencies: {err}"))
}

#[cfg(test)]
mod tests {
    use super::{parse_adb_version, parse_scrcpy_version};

    #[test]
    fn parses_scrcpy_version_line() {
        let sample = "scrcpy 5.0.1 <https://github.com/Genymobile/scrcpy>\n\nDependencies:";
        assert_eq!(parse_scrcpy_version(sample).as_deref(), Some("5.0.1"));
    }

    #[test]
    fn parses_adb_version_lines() {
        let sample = "Android Debug Bridge version 1.0.41\nVersion 37.0.3-16887417\nInstalled as adb";
        assert_eq!(
            parse_adb_version(sample).as_deref(),
            Some("1.0.41 (37.0.3-16887417)")
        );
    }
}
