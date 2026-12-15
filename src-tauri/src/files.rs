use crate::adb::validate_serial;
use crate::process::{
    resolve_binary, run_command_binary_with_timeout, run_command_with_timeout, CommandOutput,
};
use crate::session::{current_unix_secs, format_utc_timestamp};
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::time::Duration;
use tauri::{AppHandle, Manager};

pub const DEFAULT_PUSH_DEST_DIR: &str = "/sdcard/Download/";

const ADB_INSTALL_TIMEOUT: Duration = Duration::from_secs(180);
const ADB_PUSH_TIMEOUT: Duration = Duration::from_secs(180);
const ADB_SCREENSHOT_TIMEOUT: Duration = Duration::from_secs(15);
const MAX_SCREENSHOT_BYTES: usize = 64 * 1024 * 1024;
const PNG_MAGIC: &[u8; 8] = b"\x89PNG\r\n\x1a\n";

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum FileTransferAction {
    InstallApk,
    PushFile,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct FileActionResult {
    pub action: FileTransferAction,
    pub success: bool,
    pub source_path: String,
    pub destination: Option<String>,
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ScreenshotResult {
    pub path: String,
    pub bytes: usize,
    pub message: String,
}

/// Extract the final filename segment across POSIX (`/`) and Windows (`\`) path separators.
pub fn basename_any(path: &str) -> &str {
    let trimmed = path.trim().trim_end_matches(['/', '\\']);
    trimmed
        .rsplit(['/', '\\'])
        .next()
        .filter(|segment| !segment.is_empty())
        .unwrap_or(trimmed)
}

/// Route dropped files: `.apk` (case-insensitive) -> `InstallApk`, all other files -> `PushFile`.
pub fn classify_drop_path(path: &str) -> FileTransferAction {
    let name = basename_any(path);
    let is_apk = name
        .rsplit_once('.')
        .is_some_and(|(stem, ext)| !stem.is_empty() && ext.eq_ignore_ascii_case("apk"));
    if is_apk {
        FileTransferAction::InstallApk
    } else {
        FileTransferAction::PushFile
    }
}

pub fn format_screenshot_filename(unix_secs: u64) -> String {
    format!("mirandro-shot-{}.png", format_utc_timestamp(unix_secs))
}

pub fn resolve_default_screenshots_dir(app: &AppHandle) -> PathBuf {
    let base = app
        .path()
        .picture_dir()
        .or_else(|_| app.path().desktop_dir())
        .or_else(|_| app.path().document_dir())
        .or_else(|_| app.path().home_dir())
        .unwrap_or_else(|_| std::env::temp_dir());
    base.join("Mirandro")
}

fn validate_local_path(raw: &str) -> Result<String, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("File path cannot be empty.".to_string());
    }
    if trimmed.chars().any(|c| c == '\0' || c == '\r' || c == '\n') {
        return Err("File path contains invalid control characters.".to_string());
    }
    Ok(trimmed.to_string())
}

pub fn normalize_remote_dest_dir(dest_dir: Option<&str>) -> Result<String, String> {
    let raw = dest_dir
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(DEFAULT_PUSH_DEST_DIR);

    if raw.starts_with('-') {
        return Err("Destination path cannot start with '-'.".to_string());
    }
    if raw.chars().any(|c| c.is_control()) {
        return Err("Destination path contains invalid control characters.".to_string());
    }
    if !raw.starts_with('/') {
        return Err("Destination path on Android must start with '/'.".to_string());
    }

    if raw.ends_with('/') {
        Ok(raw.to_string())
    } else {
        Ok(format!("{raw}/"))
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

pub fn parse_adb_install_output(output: &CommandOutput, apk_name: &str) -> (bool, String) {
    let details = combined_output(output);
    let lower = details.to_ascii_lowercase();

    let explicit_failure = lower.contains("failure [")
        || lower.contains("failed to install")
        || lower.contains("error:");
    let explicit_success = lower.contains("success");

    if output.success && !explicit_failure && (explicit_success || details.is_empty()) {
        (true, format!("Installed {apk_name} successfully."))
    } else if !details.is_empty() {
        (false, format!("Failed to install {apk_name}: {details}"))
    } else {
        (
            false,
            format!("Failed to install {apk_name} (adb install returned an error)."),
        )
    }
}

fn validate_png_payload(bytes: &[u8]) -> Result<(), String> {
    if bytes.is_empty() {
        return Err("Device returned empty screenshot data.".to_string());
    }
    if bytes.len() < PNG_MAGIC.len() || &bytes[..PNG_MAGIC.len()] != PNG_MAGIC {
        let preview = String::from_utf8_lossy(&bytes[..bytes.len().min(160)]);
        let clean = preview.trim();
        return Err(if clean.is_empty() {
            "Device did not return a valid PNG screenshot.".to_string()
        } else {
            format!("Screenshot failed: {clean}")
        });
    }
    Ok(())
}

fn unique_file_path(dir: &Path, filename: &str) -> PathBuf {
    let candidate = dir.join(filename);
    if !candidate.exists() {
        return candidate;
    }

    let stem = filename.strip_suffix(".png").unwrap_or(filename);
    for idx in 1..=999 {
        let numbered = dir.join(format!("{stem}-{idx}.png"));
        if !numbered.exists() {
            return numbered;
        }
    }
    candidate
}

#[tauri::command]
pub async fn install_apk(serial: String, path: String) -> Result<FileActionResult, String> {
    let clean_serial = validate_serial(&serial)?;
    let clean_path = validate_local_path(&path)?;

    if classify_drop_path(&clean_path) != FileTransferAction::InstallApk {
        return Err("Only .apk files can be installed via install_apk.".to_string());
    }

    tauri::async_runtime::spawn_blocking(move || {
        let file_path = Path::new(&clean_path);
        if !file_path.is_file() {
            return Ok(FileActionResult {
                action: FileTransferAction::InstallApk,
                success: false,
                source_path: clean_path.clone(),
                destination: None,
                message: format!("APK file was not found: {}", basename_any(&clean_path)),
            });
        }

        let apk_name = basename_any(&clean_path).to_string();
        let adb = resolve_binary("adb");
        let output = run_command_with_timeout(
            &adb,
            [
                "-s",
                clean_serial.as_str(),
                "install",
                "-r",
                clean_path.as_str(),
            ],
            ADB_INSTALL_TIMEOUT,
        )
        .map_err(|err| err.to_string())?;

        let (success, message) = parse_adb_install_output(&output, &apk_name);
        Ok(FileActionResult {
            action: FileTransferAction::InstallApk,
            success,
            source_path: clean_path,
            destination: None,
            message,
        })
    })
    .await
    .map_err(|err| format!("APK install task failed: {err}"))?
}

#[tauri::command]
pub async fn push_file(
    serial: String,
    path: String,
    dest_dir: Option<String>,
) -> Result<FileActionResult, String> {
    let clean_serial = validate_serial(&serial)?;
    let clean_path = validate_local_path(&path)?;
    let remote_dir = normalize_remote_dest_dir(dest_dir.as_deref())?;

    tauri::async_runtime::spawn_blocking(move || {
        let local_path = Path::new(&clean_path);
        if !local_path.exists() {
            return Ok(FileActionResult {
                action: FileTransferAction::PushFile,
                success: false,
                source_path: clean_path.clone(),
                destination: Some(remote_dir),
                message: format!("File was not found: {}", basename_any(&clean_path)),
            });
        }

        let file_name = basename_any(&clean_path).to_string();
        let adb = resolve_binary("adb");
        let output = run_command_with_timeout(
            &adb,
            [
                "-s",
                clean_serial.as_str(),
                "push",
                clean_path.as_str(),
                remote_dir.as_str(),
            ],
            ADB_PUSH_TIMEOUT,
        )
        .map_err(|err| err.to_string())?;

        let details = combined_output(&output);
        if output.success {
            let message = format!("Pushed {file_name} to {remote_dir}");
            Ok(FileActionResult {
                action: FileTransferAction::PushFile,
                success: true,
                source_path: clean_path,
                destination: Some(remote_dir),
                message,
            })
        } else {
            let message = if details.is_empty() {
                format!("Failed to push {file_name} to {remote_dir}.")
            } else {
                format!("Failed to push {file_name}: {details}")
            };
            Ok(FileActionResult {
                action: FileTransferAction::PushFile,
                success: false,
                source_path: clean_path,
                destination: Some(remote_dir),
                message,
            })
        }
    })
    .await
    .map_err(|err| format!("File push task failed: {err}"))?
}

#[tauri::command]
pub async fn take_screenshot(
    app: AppHandle,
    serial: String,
) -> Result<ScreenshotResult, String> {
    let clean_serial = validate_serial(&serial)?;

    tauri::async_runtime::spawn_blocking(move || {
        let adb = resolve_binary("adb");
        let output = run_command_binary_with_timeout(
            &adb,
            ["-s", clean_serial.as_str(), "exec-out", "screencap", "-p"],
            ADB_SCREENSHOT_TIMEOUT,
            MAX_SCREENSHOT_BYTES,
        )
        .map_err(|err| err.to_string())?;

        if !output.success {
            let err_text = output.stderr.trim();
            return Err(if err_text.is_empty() {
                match output.status_code {
                    Some(code) => {
                        format!("Failed to capture screenshot from device (exit code {code}).")
                    }
                    None => "Failed to capture screenshot from device.".to_string(),
                }
            } else {
                format!("Failed to capture screenshot: {err_text}")
            });
        }

        if output.stdout_truncated {
            return Err("Screenshot exceeded maximum capture size limit.".to_string());
        }

        validate_png_payload(&output.stdout)?;

        let dir = resolve_default_screenshots_dir(&app);
        std::fs::create_dir_all(&dir)
            .map_err(|err| format!("Failed to create screenshots folder: {err}"))?;

        let filename = format_screenshot_filename(current_unix_secs());
        let full_path = unique_file_path(&dir, &filename);

        std::fs::write(&full_path, &output.stdout)
            .map_err(|err| format!("Failed to save screenshot file: {err}"))?;

        let path_str = full_path
            .to_str()
            .ok_or_else(|| "Screenshot path contains non-UTF-8 characters.".to_string())?
            .to_string();

        let saved_name = basename_any(&path_str).to_string();
        Ok(ScreenshotResult {
            path: path_str,
            bytes: output.stdout.len(),
            message: format!("Saved {saved_name}"),
        })
    })
    .await
    .map_err(|err| format!("Screenshot task failed: {err}"))?
}

#[cfg(test)]
mod tests {
    use super::{
        basename_any, classify_drop_path, format_screenshot_filename, normalize_remote_dest_dir,
        parse_adb_install_output, validate_png_payload, FileTransferAction, DEFAULT_PUSH_DEST_DIR,
    };
    use crate::process::CommandOutput;

    #[test]
    fn routes_apk_vs_generic_files_across_platforms() {
        assert_eq!(
            classify_drop_path("/downloads/app-release.apk"),
            FileTransferAction::InstallApk
        );
        assert_eq!(
            classify_drop_path(r"C:\Downloads\MyApp.APK"),
            FileTransferAction::InstallApk
        );
        assert_eq!(
            classify_drop_path("sample.ApK"),
            FileTransferAction::InstallApk
        );

        assert_eq!(
            classify_drop_path("/downloads/photo.png"),
            FileTransferAction::PushFile
        );
        assert_eq!(
            classify_drop_path(r"C:\Temp\archive.apk.zip"),
            FileTransferAction::PushFile
        );
        assert_eq!(
            classify_drop_path("/downloads/.apk"),
            FileTransferAction::PushFile
        );
        assert_eq!(
            classify_drop_path("/downloads/README"),
            FileTransferAction::PushFile
        );

        assert_eq!(basename_any(r"C:\Temp\Build\demo.apk"), "demo.apk");
        assert_eq!(basename_any("/var/data/notes.txt"), "notes.txt");
    }

    #[test]
    fn normalizes_and_validates_remote_destination_dir() {
        assert_eq!(
            normalize_remote_dest_dir(None).as_deref(),
            Ok(DEFAULT_PUSH_DEST_DIR)
        );
        assert_eq!(
            normalize_remote_dest_dir(Some("  ")).as_deref(),
            Ok(DEFAULT_PUSH_DEST_DIR)
        );
        assert_eq!(
            normalize_remote_dest_dir(Some("/sdcard/Documents")).as_deref(),
            Ok("/sdcard/Documents/")
        );
        assert_eq!(
            normalize_remote_dest_dir(Some("/sdcard/Download/")).as_deref(),
            Ok("/sdcard/Download/")
        );

        assert!(normalize_remote_dest_dir(Some("sdcard/Download")).is_err());
        assert!(normalize_remote_dest_dir(Some("--flag")).is_err());
        assert!(normalize_remote_dest_dir(Some("/sdcard/a\nb")).is_err());
    }

    #[test]
    fn parses_adb_install_success_and_failure_outputs() {
        let ok = CommandOutput {
            status_code: Some(0),
            success: true,
            stdout: "Performing Streamed Install\nSuccess\n".to_string(),
            stderr: String::new(),
        };
        let (success, msg) = parse_adb_install_output(&ok, "demo.apk");
        assert!(success);
        assert!(msg.contains("demo.apk"));

        let fail_zero_exit = CommandOutput {
            status_code: Some(0),
            success: true,
            stdout: "Performing Streamed Install\nFailure [INSTALL_FAILED_UPDATE_INCOMPATIBLE]\n"
                .to_string(),
            stderr: String::new(),
        };
        let (ok_flag, err_msg) = parse_adb_install_output(&fail_zero_exit, "demo.apk");
        assert!(!ok_flag);
        assert!(err_msg.contains("INSTALL_FAILED_UPDATE_INCOMPATIBLE"));
    }

    #[test]
    fn formats_screenshot_filenames_and_validates_png_header() {
        assert_eq!(
            format_screenshot_filename(1_797_338_096),
            "mirandro-shot-20261215-123456.png"
        );

        let valid_png = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR";
        assert!(validate_png_payload(valid_png).is_ok());
        assert!(validate_png_payload(b"").is_err());
        assert!(validate_png_payload(b"error: device offline").is_err());
    }
}
