use crate::adb::validate_serial;
use crate::engine::EngineState;
use crate::process::{new_command, BinaryCommandOutput, CommandOutput};
use crate::session::{
    current_unix_secs, format_utc_timestamp, resolve_default_recordings_dir,
};
use serde::{Deserialize, Serialize};
use std::ffi::OsString;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::Duration;
use tauri::{AppHandle, Manager, State};

pub const DEFAULT_PUSH_DEST_DIR: &str = "/sdcard/Download/";

const ADB_INSTALL_TIMEOUT: Duration = Duration::from_secs(180);
const ADB_PUSH_TIMEOUT: Duration = Duration::from_secs(180);
const ADB_SCREENSHOT_TIMEOUT: Duration = Duration::from_secs(20);
const MAX_SCREENSHOT_BYTES: usize = 64 * 1024 * 1024;
const MIN_PNG_PAYLOAD_BYTES: usize = 16;
const MAX_WARNING_PREFIX_BYTES: usize = 4096;
const PNG_MAGIC: &[u8; 8] = b"\x89PNG\r\n\x1a\n";
const PNG_IEND_CHUNK: &[u8; 12] = b"\x00\x00\x00\x00IEND\xae\x42\x60\x82";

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
    pub bytes: Option<u64>,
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

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RevealTarget {
    File(PathBuf),
    Directory(PathBuf),
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct FileManagerCommand {
    program: &'static str,
    args: Vec<OsString>,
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

fn screenshot_dir(custom: Option<PathBuf>, default: PathBuf) -> Result<PathBuf, String> {
    match custom {
        Some(path) if path.is_absolute() && path.is_dir() => Ok(path),
        Some(_) => Err("Choose an existing save folder.".into()),
        None => Ok(default),
    }
}

fn file_size(path: &Path) -> Option<u64> {
    path.metadata().ok().filter(|m| m.is_file()).map(|m| m.len())
}

/// Validate and resolve a local path to reveal in the native OS file manager.
///
/// - Existing files are revealed directly.
/// - Existing directories are opened directly.
/// - Missing default Mirandro folders are created cleanly before opening.
/// - Missing files fall back to their existing parent directory.
pub fn resolve_reveal_target(
    target: &Path,
    creatable_default_dirs: &[PathBuf],
) -> Result<RevealTarget, String> {
    if target.is_file() {
        return Ok(RevealTarget::File(target.to_path_buf()));
    }
    if target.is_dir() {
        return Ok(RevealTarget::Directory(target.to_path_buf()));
    }

    if creatable_default_dirs.iter().any(|dir| dir == target) {
        std::fs::create_dir_all(target)
            .map_err(|err| format!("Failed to create folder: {err}"))?;
        return Ok(RevealTarget::Directory(target.to_path_buf()));
    }

    if let Some(parent) = target.parent().filter(|p| !p.as_os_str().is_empty()) {
        if parent.is_dir() {
            return Ok(RevealTarget::Directory(parent.to_path_buf()));
        }
    }

    Err(format!("Folder or file does not exist: {}", target.display()))
}

#[cfg(any(target_os = "macos", test))]
fn build_macos_reveal_command(target: &RevealTarget) -> FileManagerCommand {
    match target {
        RevealTarget::File(path) => FileManagerCommand {
            program: "open",
            args: vec![OsString::from("-R"), path.as_os_str().to_os_string()],
        },
        RevealTarget::Directory(path) => FileManagerCommand {
            program: "open",
            args: vec![path.as_os_str().to_os_string()],
        },
    }
}

#[cfg(any(target_os = "windows", test))]
fn build_windows_reveal_command(target: &RevealTarget) -> FileManagerCommand {
    match target {
        RevealTarget::File(path) => {
            let mut select_arg = OsString::from("/select,");
            select_arg.push(path.as_os_str());
            FileManagerCommand {
                program: "explorer",
                args: vec![select_arg],
            }
        }
        RevealTarget::Directory(path) => FileManagerCommand {
            program: "explorer",
            args: vec![path.as_os_str().to_os_string()],
        },
    }
}

#[cfg(any(target_os = "linux", test))]
fn build_linux_reveal_command(target: &RevealTarget) -> FileManagerCommand {
    let dir = match target {
        RevealTarget::File(path) => path
            .parent()
            .filter(|p| !p.as_os_str().is_empty())
            .unwrap_or(path.as_path()),
        RevealTarget::Directory(path) => path.as_path(),
    };
    FileManagerCommand {
        program: "xdg-open",
        args: vec![dir.as_os_str().to_os_string()],
    }
}

fn build_platform_reveal_command(target: &RevealTarget) -> Result<FileManagerCommand, String> {
    #[cfg(target_os = "macos")]
    {
        Ok(build_macos_reveal_command(target))
    }

    #[cfg(target_os = "windows")]
    {
        Ok(build_windows_reveal_command(target))
    }

    #[cfg(target_os = "linux")]
    {
        Ok(build_linux_reveal_command(target))
    }

    #[cfg(not(any(target_os = "macos", target_os = "windows", target_os = "linux")))]
    {
        let _ = target;
        Err("Opening folders in the file manager is not supported on this platform.".to_string())
    }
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

fn find_png_magic(bytes: &[u8]) -> Option<usize> {
    if bytes.starts_with(PNG_MAGIC) {
        return Some(0);
    }

    let search_limit = bytes.len().min(MAX_WARNING_PREFIX_BYTES + PNG_MAGIC.len());
    let pos = bytes[..search_limit]
        .windows(PNG_MAGIC.len())
        .position(|window| window == PNG_MAGIC)?;
    let prefix = &bytes[..pos];
    if prefix.contains(&0) || std::str::from_utf8(prefix).is_err() {
        return None;
    }

    Some(pos)
}

fn extract_png_payload(bytes: &[u8]) -> Result<&[u8], String> {
    if bytes.is_empty() {
        return Err("Device returned empty screenshot data.".to_string());
    }

    let Some(magic_offset) = find_png_magic(bytes) else {
        let preview = String::from_utf8_lossy(&bytes[..bytes.len().min(160)]);
        let clean = preview.trim();
        return Err(if clean.is_empty() {
            "Device did not return a valid PNG screenshot.".to_string()
        } else {
            format!("Screenshot failed: {clean}")
        });
    };

    let png = &bytes[magic_offset..];
    if png.len() < MIN_PNG_PAYLOAD_BYTES {
        return Err("Device returned an incomplete PNG screenshot.".to_string());
    }

    Ok(png)
}

#[cfg(test)]
fn validate_png_payload(bytes: &[u8]) -> Result<(), String> {
    extract_png_payload(bytes).map(|_| ())
}

fn format_exit_status(status_code: Option<i32>) -> String {
    match status_code {
        Some(code) => format!("exit code {code}"),
        None => "no exit code".to_string(),
    }
}

fn format_screenshot_failure(output: &BinaryCommandOutput, payload_err: Option<&str>) -> String {
    let status = format_exit_status(output.status_code);
    let stderr = output.stderr.trim();

    match (payload_err, stderr.is_empty()) {
        (Some(reason), false) => {
            let reason = reason.trim_end_matches('.');
            format!("{reason} ({status}; stderr: {stderr}).")
        }
        (Some(reason), true) => {
            let reason = reason.trim_end_matches('.');
            format!("{reason} ({status}).")
        }
        (None, false) => {
            format!("Failed to capture screenshot from device ({status}): {stderr}")
        }
        (None, true) => {
            let stdout_preview =
                String::from_utf8_lossy(&output.stdout[..output.stdout.len().min(160)]);
            let stdout_clean = stdout_preview.trim();
            if stdout_clean.is_empty() {
                format!("Failed to capture screenshot from device ({status}).")
            } else {
                format!("Failed to capture screenshot from device ({status}): {stdout_clean}")
            }
        }
    }
}

fn extract_screenshot_png(output: &BinaryCommandOutput) -> Result<&[u8], String> {
    if output.stdout_truncated {
        return Err("Screenshot exceeded maximum capture size limit.".to_string());
    }

    if output.success {
        return extract_png_payload(&output.stdout)
            .map_err(|payload_err| format_screenshot_failure(output, Some(&payload_err)));
    }

    // Some Android multi-display builds still write a complete PNG payload while
    // exiting non-zero alongside warnings on stderr.
    if let Ok(png) = extract_png_payload(&output.stdout) {
        if png.ends_with(PNG_IEND_CHUNK) {
            return Ok(png);
        }
    }

    Err(format_screenshot_failure(output, None))
}

fn capture_screenshot_with_fallback<F>(
    serial: &str,
    mut run_attempt: F,
) -> Result<Vec<u8>, String>
where
    F: FnMut(&[&str]) -> Result<BinaryCommandOutput, String>,
{
    let default_args = ["-s", serial, "exec-out", "screencap", "-p"];
    let first_output = run_attempt(&default_args)?;

    match extract_screenshot_png(&first_output) {
        Ok(png) => Ok(png.to_vec()),
        Err(first_err) => {
            let primary_display_args = ["-s", serial, "exec-out", "screencap", "-d", "0", "-p"];
            let retry_output = run_attempt(&primary_display_args)
                .map_err(|err| format!("{first_err} Retry with display 0 failed: {err}"))?;

            extract_screenshot_png(&retry_output)
                .map(|png| png.to_vec())
                .map_err(|retry_err| {
                    if retry_output.stderr.trim().is_empty()
                        && !first_output.stderr.trim().is_empty()
                    {
                        format!(
                            "{retry_err} Initial attempt stderr: {}",
                            first_output.stderr.trim()
                        )
                    } else {
                        retry_err
                    }
                })
        }
    }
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
pub async fn install_apk(
    engine: State<'_, EngineState>,
    serial: String,
    path: String,
) -> Result<FileActionResult, String> {
    let clean_serial = validate_serial(&serial)?;
    let clean_path = validate_local_path(&path)?;

    if classify_drop_path(&clean_path) != FileTransferAction::InstallApk {
        return Err("Only .apk files can be installed via install_apk.".to_string());
    }
    let engine_state = engine.inner().clone();

    tauri::async_runtime::spawn_blocking(move || {
        let file_path = Path::new(&clean_path);
        if !file_path.is_file() {
            return Ok(FileActionResult {
                action: FileTransferAction::InstallApk,
                success: false,
                bytes: None,
                source_path: clean_path.clone(),
                destination: None,
                message: format!("APK file was not found: {}", basename_any(&clean_path)),
            });
        }

        let bytes = file_size(file_path);
        let apk_name = basename_any(&clean_path).to_string();
        let output = engine_state.run_adb(
            &[
                "-s",
                clean_serial.as_str(),
                "install",
                "-r",
                clean_path.as_str(),
            ],
            ADB_INSTALL_TIMEOUT,
        )?;

        let (success, message) = parse_adb_install_output(&output, &apk_name);
        Ok(FileActionResult {
            action: FileTransferAction::InstallApk,
            success,
            bytes,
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
    engine: State<'_, EngineState>,
    serial: String,
    path: String,
    dest_dir: Option<String>,
) -> Result<FileActionResult, String> {
    let clean_serial = validate_serial(&serial)?;
    let clean_path = validate_local_path(&path)?;
    let remote_dir = normalize_remote_dest_dir(dest_dir.as_deref())?;
    let engine_state = engine.inner().clone();

    tauri::async_runtime::spawn_blocking(move || {
        let local_path = Path::new(&clean_path);
        if !local_path.exists() {
            return Ok(FileActionResult {
                action: FileTransferAction::PushFile,
                success: false,
                bytes: None,
                source_path: clean_path.clone(),
                destination: Some(remote_dir),
                message: format!("File was not found: {}", basename_any(&clean_path)),
            });
        }

        let bytes = file_size(local_path);
        let file_name = basename_any(&clean_path).to_string();
        let output = engine_state.run_adb(
            &[
                "-s",
                clean_serial.as_str(),
                "push",
                clean_path.as_str(),
                remote_dir.as_str(),
            ],
            ADB_PUSH_TIMEOUT,
        )?;

        let details = combined_output(&output);
        if output.success {
            let message = format!("Pushed {file_name} to {remote_dir}");
            Ok(FileActionResult {
                action: FileTransferAction::PushFile,
                success: true,
                bytes,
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
                bytes,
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
pub async fn pick_save_folder(window: tauri::Window) -> Option<PathBuf> {
    rfd::AsyncFileDialog::new()
        .set_parent(&window)
        .set_title("Save Folder")
        .pick_folder()
        .await
        .map(|folder| folder.path().to_owned())
}

#[tauri::command]
pub async fn pick_transfer_files(window: tauri::Window) -> Vec<PathBuf> {
    rfd::AsyncFileDialog::new()
        .set_parent(&window)
        .set_title("Send files or install APKs")
        .pick_files()
        .await
        .unwrap_or_default()
        .into_iter()
        .map(|file| file.path().to_owned())
        .collect()
}

#[tauri::command]
pub async fn take_screenshot(
    app: AppHandle,
    engine: State<'_, EngineState>,
    serial: String,
    save_dir: Option<PathBuf>,
) -> Result<ScreenshotResult, String> {
    let clean_serial = validate_serial(&serial)?;
    let engine_state = engine.inner().clone();

    tauri::async_runtime::spawn_blocking(move || {
        let png_bytes = capture_screenshot_with_fallback(clean_serial.as_str(), |args| {
            engine_state.run_adb_binary(args, ADB_SCREENSHOT_TIMEOUT, MAX_SCREENSHOT_BYTES)
        })?;

        let dir = screenshot_dir(save_dir, resolve_default_screenshots_dir(&app))?;
        std::fs::create_dir_all(&dir)
            .map_err(|err| format!("Failed to create screenshots folder: {err}"))?;

        let filename = format_screenshot_filename(current_unix_secs());
        let full_path = unique_file_path(&dir, &filename);

        std::fs::write(&full_path, &png_bytes)
            .map_err(|err| format!("Failed to save screenshot file: {err}"))?;

        let path_str = full_path
            .to_str()
            .ok_or_else(|| "Screenshot path contains non-UTF-8 characters.".to_string())?
            .to_string();

        let saved_name = basename_any(&path_str).to_string();
        Ok(ScreenshotResult {
            path: path_str,
            bytes: png_bytes.len(),
            message: format!("Saved {saved_name}"),
        })
    })
    .await
    .map_err(|err| format!("Screenshot task failed: {err}"))?
}

#[tauri::command]
pub fn get_default_screenshots_dir(app: AppHandle) -> Result<String, String> {
    let dir = resolve_default_screenshots_dir(&app);
    dir.to_str()
        .map(str::to_string)
        .ok_or_else(|| "Default screenshots directory path is not valid UTF-8.".to_string())
}

#[tauri::command]
pub async fn reveal_in_file_manager(app: AppHandle, target_path: String) -> Result<(), String> {
    let clean_path = validate_local_path(&target_path)?;
    let default_dirs = vec![
        resolve_default_screenshots_dir(&app),
        resolve_default_recordings_dir(&app),
    ];

    tauri::async_runtime::spawn_blocking(move || {
        let target = resolve_reveal_target(Path::new(&clean_path), &default_dirs)?;
        let spec = build_platform_reveal_command(&target)?;

        let mut cmd = new_command(spec.program);
        cmd.args(&spec.args)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null());

        let mut child = cmd.spawn().map_err(|err| {
            if err.kind() == std::io::ErrorKind::NotFound {
                format!("File manager command '{}' was not found.", spec.program)
            } else {
                format!("Failed to open file manager: {err}")
            }
        })?;

        std::thread::spawn(move || {
            let _ = child.wait();
        });

        Ok(())
    })
    .await
    .map_err(|err| format!("Open folder task failed: {err}"))?
}

#[cfg(test)]
mod tests {
    use super::{
        basename_any, build_linux_reveal_command, build_macos_reveal_command,
        build_windows_reveal_command, capture_screenshot_with_fallback, classify_drop_path,
        extract_screenshot_png, format_screenshot_filename, normalize_remote_dest_dir,
        parse_adb_install_output, resolve_reveal_target, validate_png_payload, FileTransferAction,
        RevealTarget, ADB_SCREENSHOT_TIMEOUT, DEFAULT_PUSH_DEST_DIR, PNG_IEND_CHUNK, PNG_MAGIC,
    };
    use crate::process::{BinaryCommandOutput, CommandOutput};
    use std::ffi::OsString;
    use std::path::PathBuf;
    use std::time::{Duration, SystemTime, UNIX_EPOCH};

    #[test]
    fn screenshot_folder_defaults_and_validates_explicit_selection() {
        let folder = std::env::current_dir().unwrap();
        let default = folder.join("Pictures");
        assert_eq!(super::screenshot_dir(None, default.clone()), Ok(default.clone()));
        assert_eq!(
            super::screenshot_dir(Some(folder.clone()), default.clone()),
            Ok(folder)
        );
        assert!(super::screenshot_dir(Some(PathBuf::from(".")), default).is_err());
    }

    #[test]
    fn transfer_size_only_reports_regular_files() {
        let file = std::env::current_exe().unwrap();
        assert!(super::file_size(&file).is_some_and(|bytes| bytes > 0));
        assert_eq!(super::file_size(file.parent().unwrap()), None);
    }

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
        assert!(validate_png_payload(PNG_MAGIC).is_err());
        assert!(validate_png_payload(b"").is_err());
        assert!(validate_png_payload(b"error: device offline").is_err());
        assert!(ADB_SCREENSHOT_TIMEOUT >= Duration::from_secs(15));
    }

    #[test]
    fn accepts_valid_png_when_screencap_emits_multi_display_warning() {
        let mut valid_png = Vec::from(&b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01"[..]);
        valid_png.extend_from_slice(PNG_IEND_CHUNK);

        let output = BinaryCommandOutput {
            status_code: Some(0),
            success: true,
            stdout: valid_png.clone(),
            stdout_truncated: false,
            stderr: "[Warning] Multiple displays were found, but no display id was specified! Defaulting to the first display found, however this may not be what you want.\n".to_string(),
        };

        assert_eq!(extract_screenshot_png(&output), Ok(valid_png.as_slice()));

        let mut calls = Vec::new();
        let captured = capture_screenshot_with_fallback("emulator-5554", |args| {
            calls.push(args.iter().map(|s| (*s).to_string()).collect::<Vec<_>>());
            Ok(output.clone())
        })
        .expect("valid PNG with multi-display stderr warning should succeed");

        assert_eq!(captured, valid_png);
        assert_eq!(calls.len(), 1);
        assert_eq!(
            calls[0],
            vec!["-s", "emulator-5554", "exec-out", "screencap", "-p"]
        );

        // Also accept when adb exec-out prepends the warning text directly onto stdout.
        let mut merged_stdout = b"[Warning] Multiple displays were found, but no display id was specified! Defaulting to the first display...\n\n".to_vec();
        merged_stdout.extend_from_slice(&valid_png);
        let merged_output = BinaryCommandOutput {
            status_code: Some(0),
            success: true,
            stdout: merged_stdout,
            stdout_truncated: false,
            stderr: String::new(),
        };
        assert_eq!(
            extract_screenshot_png(&merged_output),
            Ok(valid_png.as_slice())
        );
    }

    #[test]
    fn retries_with_primary_display_id_on_empty_or_failed_screencap() {
        let valid_png = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01".to_vec();
        let mut calls = Vec::new();

        let captured = capture_screenshot_with_fallback("emulator-5554", |args| {
            calls.push(args.iter().map(|s| (*s).to_string()).collect::<Vec<_>>());
            if calls.len() == 1 {
                Ok(BinaryCommandOutput {
                    status_code: Some(0),
                    success: true,
                    stdout: Vec::new(),
                    stdout_truncated: false,
                    stderr: "[Warning] Multiple displays were found, but no display id was specified!"
                        .to_string(),
                })
            } else {
                Ok(BinaryCommandOutput {
                    status_code: Some(0),
                    success: true,
                    stdout: valid_png.clone(),
                    stdout_truncated: false,
                    stderr: String::new(),
                })
            }
        })
        .expect("fallback to display 0 should succeed");

        assert_eq!(captured, valid_png);
        assert_eq!(calls.len(), 2);
        assert_eq!(
            calls[0],
            vec!["-s", "emulator-5554", "exec-out", "screencap", "-p"]
        );
        assert_eq!(
            calls[1],
            vec![
                "-s",
                "emulator-5554",
                "exec-out",
                "screencap",
                "-d",
                "0",
                "-p"
            ]
        );
    }

    #[test]
    fn reports_exit_status_and_stderr_when_retry_also_fails() {
        let mut attempt = 0;
        let err = capture_screenshot_with_fallback("emulator-5554", |_| {
            attempt += 1;
            Ok(BinaryCommandOutput {
                status_code: Some(1),
                success: false,
                stdout: Vec::new(),
                stdout_truncated: false,
                stderr: if attempt == 1 {
                    "[Warning] Multiple displays were found".to_string()
                } else {
                    "Invalid display id 0".to_string()
                },
            })
        })
        .expect_err("failing both attempts should return an error");

        assert_eq!(attempt, 2);
        assert!(err.contains("exit code 1"));
        assert!(err.contains("Invalid display id 0"));

        let truncated = BinaryCommandOutput {
            status_code: Some(0),
            success: true,
            stdout: b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR".to_vec(),
            stdout_truncated: true,
            stderr: String::new(),
        };
        assert!(extract_screenshot_png(&truncated).is_err());
    }

    #[test]
    fn resolves_reveal_target_for_files_dirs_fallback_and_default_creation() {
        let unique = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let root = std::env::temp_dir().join(format!(
            "mirandro-reveal-test-{}-{unique}",
            std::process::id()
        ));
        std::fs::create_dir_all(&root).expect("create test root directory");

        let shot_file = root.join("mirandro-shot-20261215-123456.png");
        std::fs::write(&shot_file, b"png").expect("write test screenshot file");

        // 1. Existing file resolves directly to RevealTarget::File.
        assert_eq!(
            resolve_reveal_target(&shot_file, &[]),
            Ok(RevealTarget::File(shot_file.clone()))
        );

        // 2. Existing directory resolves directly to RevealTarget::Directory.
        assert_eq!(
            resolve_reveal_target(&root, &[]),
            Ok(RevealTarget::Directory(root.clone()))
        );

        // 3. Deleted/missing file falls back to its existing parent directory.
        let missing_file = root.join("deleted-shot.png");
        assert_eq!(
            resolve_reveal_target(&missing_file, &[]),
            Ok(RevealTarget::Directory(root.clone()))
        );

        // 4. Default folder that does not exist yet is created cleanly and opened.
        let default_screenshots = root.join("Pictures").join("Mirandro");
        assert!(!default_screenshots.exists());
        assert_eq!(
            resolve_reveal_target(&default_screenshots, std::slice::from_ref(&default_screenshots)),
            Ok(RevealTarget::Directory(default_screenshots.clone()))
        );
        assert!(default_screenshots.is_dir());

        // 5. Missing path whose parent also does not exist returns an error.
        let completely_missing = root.join("no-such-folder").join("shot.png");
        assert!(resolve_reveal_target(&completely_missing, &[]).is_err());

        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn builds_platform_file_manager_commands_for_files_and_directories() {
        let posix_dir = PathBuf::from("/sample/Pictures/Mirandro");
        let posix_file = posix_dir.join("mirandro-shot-20261215-123456.png");
        let win_dir = PathBuf::from(r"C:\Sample\Pictures\Mirandro");
        let win_file = PathBuf::from(r"C:\Sample\Pictures\Mirandro\mirandro-shot.png");

        // macOS: open -R <file> or open <dir>
        let mac_file_cmd = build_macos_reveal_command(&RevealTarget::File(posix_file.clone()));
        assert_eq!(mac_file_cmd.program, "open");
        assert_eq!(
            mac_file_cmd.args,
            vec![OsString::from("-R"), posix_file.as_os_str().to_os_string()]
        );

        let mac_dir_cmd = build_macos_reveal_command(&RevealTarget::Directory(posix_dir.clone()));
        assert_eq!(mac_dir_cmd.program, "open");
        assert_eq!(mac_dir_cmd.args, vec![posix_dir.as_os_str().to_os_string()]);

        // Windows: explorer /select,<file> or explorer <dir>
        let win_file_cmd = build_windows_reveal_command(&RevealTarget::File(win_file.clone()));
        assert_eq!(win_file_cmd.program, "explorer");
        assert_eq!(
            win_file_cmd.args,
            vec![OsString::from(
                r"/select,C:\Sample\Pictures\Mirandro\mirandro-shot.png"
            )]
        );

        let win_dir_cmd = build_windows_reveal_command(&RevealTarget::Directory(win_dir.clone()));
        assert_eq!(win_dir_cmd.program, "explorer");
        assert_eq!(win_dir_cmd.args, vec![win_dir.as_os_str().to_os_string()]);

        // Linux: xdg-open <parent_or_dir>
        let linux_file_cmd = build_linux_reveal_command(&RevealTarget::File(posix_file));
        assert_eq!(linux_file_cmd.program, "xdg-open");
        assert_eq!(
            linux_file_cmd.args,
            vec![posix_dir.as_os_str().to_os_string()]
        );

        let linux_dir_cmd = build_linux_reveal_command(&RevealTarget::Directory(posix_dir.clone()));
        assert_eq!(linux_dir_cmd.program, "xdg-open");
        assert_eq!(
            linux_dir_cmd.args,
            vec![posix_dir.as_os_str().to_os_string()]
        );
    }
}
