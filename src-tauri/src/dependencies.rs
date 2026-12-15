use crate::engine::{EngineState, EngineStatus};
use serde::Serialize;
use tauri::State;

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct DependencyStatus {
    pub scrcpy_found: bool,
    pub scrcpy_version: Option<String>,
    pub adb_found: bool,
    pub adb_version: Option<String>,
    pub os: String,
}

impl DependencyStatus {
    pub fn from_engine_status(status: &EngineStatus) -> Self {
        Self {
            scrcpy_found: status.scrcpy_available,
            scrcpy_version: status.scrcpy_version.clone(),
            adb_found: status.adb_available,
            adb_version: status.adb_version.clone(),
            os: std::env::consts::OS.to_string(),
        }
    }
}

#[tauri::command]
pub async fn check_dependencies(
    engine: State<'_, EngineState>,
) -> Result<DependencyStatus, String> {
    let engine_state = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        let status = engine_state.refresh_status();
        DependencyStatus::from_engine_status(&status)
    })
    .await
    .map_err(|err| format!("Failed to check dependencies: {err}"))
}

#[cfg(test)]
mod tests {
    use super::DependencyStatus;
    use crate::engine::{
        parse_adb_version, parse_scrcpy_version, EnginePreference, EngineSource, EngineStatus,
    };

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

    #[test]
    fn maps_engine_status_to_legacy_dependency_status_payload() {
        let bundled = EngineStatus {
            preference: EnginePreference::Auto,
            active_source: EngineSource::Bundled,
            scrcpy_available: true,
            adb_available: true,
            scrcpy_version: Some("3.3.1".to_string()),
            adb_version: Some("1.0.41 (35.0.2)".to_string()),
            scrcpy_path: Some("/bundle/engine/scrcpy".to_string()),
            adb_path: Some("/bundle/engine/adb".to_string()),
            fallback_reason: None,
            error_message: None,
        };
        let deps = DependencyStatus::from_engine_status(&bundled);
        assert!(deps.scrcpy_found);
        assert_eq!(deps.scrcpy_version.as_deref(), Some("3.3.1"));
        assert!(deps.adb_found);
        assert_eq!(deps.adb_version.as_deref(), Some("1.0.41 (35.0.2)"));
        assert_eq!(deps.os, std::env::consts::OS);

        let partial = EngineStatus {
            preference: EnginePreference::SystemPath,
            active_source: EngineSource::Unavailable,
            scrcpy_available: false,
            adb_available: true,
            scrcpy_version: None,
            adb_version: Some("1.0.41".to_string()),
            scrcpy_path: None,
            adb_path: Some("/usr/bin/adb".to_string()),
            fallback_reason: None,
            error_message: Some("scrcpy missing".to_string()),
        };
        let partial_deps = DependencyStatus::from_engine_status(&partial);
        assert!(!partial_deps.scrcpy_found);
        assert_eq!(partial_deps.scrcpy_version, None);
        assert!(partial_deps.adb_found);
        assert_eq!(partial_deps.adb_version.as_deref(), Some("1.0.41"));
    }
}
