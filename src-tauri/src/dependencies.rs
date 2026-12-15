use serde::Serialize;
use std::ffi::OsStr;
use std::path::PathBuf;
use std::process::Command;

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x08000000;

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct DependencyStatus {
    pub scrcpy_found: bool,
    pub scrcpy_version: Option<String>,
    pub adb_found: bool,
    pub adb_version: Option<String>,
    pub os: String,
}

fn new_command<S: AsRef<OsStr>>(program: S) -> Command {
    #[cfg(target_os = "windows")]
    {
        let mut cmd = Command::new(program);
        cmd.creation_flags(CREATE_NO_WINDOW);
        cmd
    }
    #[cfg(not(target_os = "windows"))]
    {
        Command::new(program)
    }
}

fn locate_binary(name: &str) -> Option<PathBuf> {
    #[cfg(target_os = "windows")]
    let locator = "where";
    #[cfg(not(target_os = "windows"))]
    let locator = "which";

    if let Ok(output) = new_command(locator).arg(name).output() {
        if output.status.success() {
            let stdout = String::from_utf8_lossy(&output.stdout);
            if let Some(first_line) = stdout.lines().map(str::trim).find(|line| !line.is_empty()) {
                return Some(PathBuf::from(first_line));
            }
        }
    }

    #[cfg(target_os = "macos")]
    {
        for dir in ["/opt/homebrew/bin", "/usr/local/bin"] {
            let candidate = PathBuf::from(dir).join(name);
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }

    None
}

fn probe_tool(name: &str, parse_version: fn(&str) -> Option<String>) -> (bool, Option<String>) {
    let executable = locate_binary(name).unwrap_or_else(|| PathBuf::from(name));

    match new_command(&executable).arg("--version").output() {
        Ok(output) if output.status.success() => {
            let stdout = String::from_utf8_lossy(&output.stdout);
            let raw = if stdout.trim().is_empty() {
                String::from_utf8_lossy(&output.stderr)
            } else {
                stdout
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
