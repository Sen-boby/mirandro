use crate::engine::CommandSpec;
use std::ffi::OsStr;
use std::fmt;
use std::io::{self, Read};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::mpsc;
use std::thread;
use std::time::{Duration, Instant};

#[cfg(unix)]
use std::os::unix::fs::PermissionsExt;

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

#[cfg(target_os = "windows")]
const CREATE_NEW_PROCESS_GROUP: u32 = 0x0000_0200;

const MAX_CAPTURE_BYTES: usize = 2 * 1024 * 1024;
const POLL_INTERVAL: Duration = Duration::from_millis(15);
const PIPE_DRAIN_GRACE: Duration = Duration::from_millis(500);

#[derive(Debug, Clone)]
pub struct CommandOutput {
    pub status_code: Option<i32>,
    pub success: bool,
    pub stdout: String,
    pub stderr: String,
}

#[derive(Debug, Clone)]
pub struct BinaryCommandOutput {
    pub status_code: Option<i32>,
    pub success: bool,
    pub stdout: Vec<u8>,
    pub stdout_truncated: bool,
    pub stderr: String,
}

#[derive(Debug)]
pub enum ProcessError {
    NotFound { program: String },
    TimedOut { program: String, timeout: Duration },
    Io { program: String, source: io::Error },
}

impl fmt::Display for ProcessError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ProcessError::NotFound { program } => {
                write!(f, "Executable '{program}' was not found on PATH.")
            }
            ProcessError::TimedOut { program, timeout } => {
                write!(
                    f,
                    "Command '{program}' timed out after {}ms.",
                    timeout.as_millis()
                )
            }
            ProcessError::Io { program, source } => {
                write!(f, "Failed to run '{program}': {source}")
            }
        }
    }
}

impl std::error::Error for ProcessError {}

/// Construct a `Command` configured to hide console windows on Windows.
pub fn new_command<S: AsRef<OsStr>>(program: S) -> Command {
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

/// Construct a `Command` for long-lived background sessions (`scrcpy`).
///
/// On Windows this applies both `CREATE_NO_WINDOW` (no flashing console) and
/// `CREATE_NEW_PROCESS_GROUP` (isolated group for graceful `CTRL_BREAK_EVENT`).
pub fn new_long_lived_command<S: AsRef<OsStr>>(program: S) -> Command {
    #[cfg(target_os = "windows")]
    {
        let mut cmd = Command::new(program);
        cmd.creation_flags(CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP);
        cmd
    }
    #[cfg(not(target_os = "windows"))]
    {
        Command::new(program)
    }
}

fn apply_spec_to_command(cmd: &mut Command, spec: &CommandSpec) {
    cmd.args(&spec.args);
    for key in &spec.env_removals {
        cmd.env_remove(key);
    }
    for (key, value) in &spec.env_overrides {
        cmd.env(key, value);
    }
}

/// Build a short-lived `Command` directly from a `CommandSpec` with array arguments,
/// explicit environment overrides/removals, zero shell interpolation, and
/// `CREATE_NO_WINDOW` on Windows.
pub fn build_command_from_spec(spec: &CommandSpec) -> Command {
    let mut cmd = new_command(&spec.program);
    apply_spec_to_command(&mut cmd, spec);
    cmd
}

/// Build a long-lived `Command` (`scrcpy`) directly from a `CommandSpec` with array arguments,
/// explicit environment overrides/removals, zero shell interpolation, and
/// `CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP` on Windows.
pub fn build_long_lived_command_from_spec(spec: &CommandSpec) -> Command {
    let mut cmd = new_long_lived_command(&spec.program);
    apply_spec_to_command(&mut cmd, spec);
    cmd
}

/// Locate an external CLI tool (`adb`, `scrcpy`, etc.) via PATH with platform fallbacks.
pub fn locate_binary(name: &str) -> Option<PathBuf> {
    #[cfg(target_os = "windows")]
    let locator = "where";
    #[cfg(not(target_os = "windows"))]
    let locator = "which";

    if let Ok(output) = run_command_with_timeout(locator, [name], Duration::from_secs(3)) {
        if output.success {
            if let Some(first_line) = output
                .stdout
                .lines()
                .map(str::trim)
                .find(|line| !line.is_empty())
            {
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

    #[cfg(target_os = "windows")]
    {
        if name.eq_ignore_ascii_case("adb") {
            if let Some(local_app_data) = std::env::var_os("LOCALAPPDATA") {
                let candidate = PathBuf::from(local_app_data)
                    .join("Android")
                    .join("Sdk")
                    .join("platform-tools")
                    .join("adb.exe");
                if candidate.is_file() {
                    return Some(candidate);
                }
            }
        }
    }

    None
}

/// Check whether `path` is a regular file that can be executed on the current OS.
///
/// On Unix this verifies the file exists as a regular file and has at least one execute bit set.
/// On Windows and other platforms it checks that `path` is a regular file.
pub fn is_executable_file(path: &Path) -> bool {
    let Ok(metadata) = std::fs::metadata(path) else {
        return false;
    };
    #[cfg(unix)]
    {
        metadata.is_file() && metadata.permissions().mode() & 0o111 != 0
    }

    #[cfg(not(unix))]
    {
        metadata.is_file()
    }
}

/// Resolve an external tool to its discovered path, or fall back to its bare name.
pub fn resolve_binary(name: &str) -> PathBuf {
    locate_binary(name).unwrap_or_else(|| PathBuf::from(name))
}

fn spawn_pipe_drainer<R: Read + Send + 'static>(mut reader: R) -> mpsc::Receiver<String> {
    let (tx, rx) = mpsc::sync_channel(1);
    thread::spawn(move || {
        let mut captured = Vec::new();
        let mut chunk = [0u8; 4096];

        loop {
            match reader.read(&mut chunk) {
                Ok(0) => break,
                Ok(n) => {
                    if captured.len() < MAX_CAPTURE_BYTES {
                        let remaining = MAX_CAPTURE_BYTES - captured.len();
                        let take = remaining.min(n);
                        captured.extend_from_slice(&chunk[..take]);
                    }
                    // Continue draining remaining bytes to EOF so the child never blocks on a full pipe.
                }
                Err(_) => break,
            }
        }

        let _ = tx.send(String::from_utf8_lossy(&captured).into_owned());
    });
    rx
}

fn spawn_binary_pipe_drainer<R: Read + Send + 'static>(
    mut reader: R,
    max_bytes: usize,
) -> mpsc::Receiver<(Vec<u8>, bool)> {
    let (tx, rx) = mpsc::sync_channel(1);
    thread::spawn(move || {
        let mut captured = Vec::new();
        let mut truncated = false;
        let mut chunk = [0u8; 16384];

        loop {
            match reader.read(&mut chunk) {
                Ok(0) => break,
                Ok(n) => {
                    if captured.len() < max_bytes {
                        let remaining = max_bytes - captured.len();
                        let take = remaining.min(n);
                        captured.extend_from_slice(&chunk[..take]);
                        if take < n {
                            truncated = true;
                        }
                    } else {
                        truncated = true;
                    }
                    // Continue draining remaining bytes to EOF so the child never blocks on a full pipe.
                }
                Err(_) => break,
            }
        }

        let _ = tx.send((captured, truncated));
    });
    rx
}

fn run_prepared_command_with_timeout(
    mut cmd: Command,
    program_name: String,
    timeout: Duration,
) -> Result<CommandOutput, ProcessError> {
    cmd.stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());

    let mut child = cmd.spawn().map_err(|source| {
        if source.kind() == io::ErrorKind::NotFound {
            ProcessError::NotFound {
                program: program_name.clone(),
            }
        } else {
            ProcessError::Io {
                program: program_name.clone(),
                source,
            }
        }
    })?;

    let stdout_rx = child.stdout.take().map(spawn_pipe_drainer);
    let stderr_rx = child.stderr.take().map(spawn_pipe_drainer);

    let deadline = Instant::now() + timeout;

    loop {
        match child.try_wait() {
            Ok(Some(status)) => {
                let stdout = stdout_rx
                    .and_then(|rx| rx.recv_timeout(PIPE_DRAIN_GRACE).ok())
                    .unwrap_or_default();
                let stderr = stderr_rx
                    .and_then(|rx| rx.recv_timeout(PIPE_DRAIN_GRACE).ok())
                    .unwrap_or_default();

                return Ok(CommandOutput {
                    status_code: status.code(),
                    success: status.success(),
                    stdout,
                    stderr,
                });
            }
            Ok(None) => {
                let now = Instant::now();
                if now >= deadline {
                    let _ = child.kill();
                    let _ = child.wait();
                    return Err(ProcessError::TimedOut {
                        program: program_name,
                        timeout,
                    });
                }
                let remaining = deadline.saturating_duration_since(now);
                thread::sleep(POLL_INTERVAL.min(remaining));
            }
            Err(source) => {
                let _ = child.kill();
                let _ = child.wait();
                return Err(ProcessError::Io {
                    program: program_name,
                    source,
                });
            }
        }
    }
}

/// Run a short-lived command with an explicit timeout, bounded pipe draining,
/// and guaranteed child reaping on timeout (zero zombies, zero pipe hangs).
pub fn run_command_with_timeout<S, I, A>(
    program: S,
    args: I,
    timeout: Duration,
) -> Result<CommandOutput, ProcessError>
where
    S: AsRef<OsStr>,
    I: IntoIterator<Item = A>,
    A: AsRef<OsStr>,
{
    let program_ref = program.as_ref();
    let program_name = program_ref.to_string_lossy().into_owned();
    let mut cmd = new_command(program_ref);
    cmd.args(args);
    run_prepared_command_with_timeout(cmd, program_name, timeout)
}

/// Run a short-lived `CommandSpec` with explicit environment hygiene,
/// timeout enforcement, bounded pipe draining, and guaranteed child reaping.
pub fn run_command_spec_with_timeout(
    spec: &CommandSpec,
    timeout: Duration,
) -> Result<CommandOutput, ProcessError> {
    let program_name = spec.program.to_string_lossy().into_owned();
    let cmd = build_command_from_spec(spec);
    run_prepared_command_with_timeout(cmd, program_name, timeout)
}

/// Run a short-lived `CommandSpec` that emits binary stdout (such as `adb exec-out screencap -p`)
/// with explicit environment hygiene, timeout enforcement, bounded binary pipe draining,
/// and guaranteed child reaping.
pub fn run_command_spec_binary_with_timeout(
    spec: &CommandSpec,
    timeout: Duration,
    max_stdout_bytes: usize,
) -> Result<BinaryCommandOutput, ProcessError> {
    let program_name = spec.program.to_string_lossy().into_owned();

    let mut cmd = build_command_from_spec(spec);
    cmd.stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());

    let mut child = cmd.spawn().map_err(|source| {
        if source.kind() == io::ErrorKind::NotFound {
            ProcessError::NotFound {
                program: program_name.clone(),
            }
        } else {
            ProcessError::Io {
                program: program_name.clone(),
                source,
            }
        }
    })?;

    let stdout_rx = child
        .stdout
        .take()
        .map(|reader| spawn_binary_pipe_drainer(reader, max_stdout_bytes));
    let stderr_rx = child.stderr.take().map(spawn_pipe_drainer);

    let deadline = Instant::now() + timeout;

    loop {
        match child.try_wait() {
            Ok(Some(status)) => {
                let (stdout, stdout_truncated) = stdout_rx
                    .and_then(|rx| rx.recv_timeout(PIPE_DRAIN_GRACE).ok())
                    .unwrap_or_default();
                let stderr = stderr_rx
                    .and_then(|rx| rx.recv_timeout(PIPE_DRAIN_GRACE).ok())
                    .unwrap_or_default();

                return Ok(BinaryCommandOutput {
                    status_code: status.code(),
                    success: status.success(),
                    stdout,
                    stdout_truncated,
                    stderr,
                });
            }
            Ok(None) => {
                let now = Instant::now();
                if now >= deadline {
                    let _ = child.kill();
                    let _ = child.wait();
                    return Err(ProcessError::TimedOut {
                        program: program_name,
                        timeout,
                    });
                }
                let remaining = deadline.saturating_duration_since(now);
                thread::sleep(POLL_INTERVAL.min(remaining));
            }
            Err(source) => {
                let _ = child.kill();
                let _ = child.wait();
                return Err(ProcessError::Io {
                    program: program_name,
                    source,
                });
            }
        }
    }
}

/// Spawn a long-lived background session (`scrcpy`) directly from a `CommandSpec`
/// with stdin redirected to null and stdout/stderr piped so the caller can stream
/// and drain output without blocking.
pub fn spawn_long_lived_spec(spec: &CommandSpec) -> Result<Child, io::Error> {
    let mut cmd = build_long_lived_command_from_spec(spec);
    cmd.stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    cmd.spawn()
}

/// Request a graceful termination of a running child process by PID.
///
/// - Unix: sends `SIGTERM`.
/// - Windows: sends `CTRL_BREAK_EVENT` to the child's process group (temporarily
///   attaching to the child's hidden console when the parent is a GUI process).
///
/// Returns `true` if a graceful signal was dispatched.
pub fn send_graceful_stop(pid: u32) -> bool {
    #[cfg(unix)]
    {
        let Ok(pid_t) = libc::pid_t::try_from(pid) else {
            return false;
        };
        if pid_t <= 0 {
            return false;
        }
        // SAFETY: Caller ensures `pid` belongs to an un-reaped tracked child process.
        unsafe { libc::kill(pid_t, libc::SIGTERM) == 0 }
    }

    #[cfg(target_os = "windows")]
    {
        windows_signal::send_ctrl_break(pid)
    }

    #[cfg(not(any(unix, target_os = "windows")))]
    {
        let _ = pid;
        false
    }
}

/// Windows secondary graceful-close hook: sends `WM_CLOSE` to top-level windows
/// owned by `pid` via `taskkill /PID <pid>` (without `/F`, with `CREATE_NO_WINDOW`)
/// so SDL windows such as `scrcpy` can flush recordings and shut down cleanly.
#[cfg(target_os = "windows")]
pub fn send_windows_close_fallback(pid: u32) {
    let _ = run_command_with_timeout(
        "taskkill",
        ["/PID", &pid.to_string()],
        Duration::from_millis(1500),
    );
}

#[cfg(target_os = "windows")]
mod windows_signal {
    const CTRL_BREAK_EVENT: u32 = 1;

    #[link(name = "kernel32")]
    extern "system" {
        fn AttachConsole(dw_process_id: u32) -> i32;
        fn FreeConsole() -> i32;
        fn GenerateConsoleCtrlEvent(dw_ctrl_event: u32, dw_process_group_id: u32) -> i32;
    }

    pub fn send_ctrl_break(pid: u32) -> bool {
        // SAFETY: Win32 console control APIs called with the tracked child's process group ID.
        unsafe {
            if GenerateConsoleCtrlEvent(CTRL_BREAK_EVENT, pid) != 0 {
                return true;
            }
            if AttachConsole(pid) != 0 {
                let sent = GenerateConsoleCtrlEvent(CTRL_BREAK_EVENT, pid) != 0;
                let _ = FreeConsole();
                return sent;
            }
        }
        false
    }
}

#[cfg(test)]
mod tests {
    #[cfg(unix)]
    use super::run_command_spec_with_timeout;
    use super::{
        build_command_from_spec, build_long_lived_command_from_spec, is_executable_file,
        run_command_with_timeout, ProcessError,
    };
    use crate::engine::CommandSpec;
    use std::ffi::OsStr;
    use std::path::PathBuf;
    use std::time::Duration;

    #[test]
    fn executable_check_requires_a_regular_file_and_unix_execute_bits() {
        let executable = std::env::current_exe().unwrap();
        assert!(is_executable_file(&executable));
        assert!(!is_executable_file(executable.parent().unwrap()));

        let file = std::env::temp_dir().join(format!("mirandro-probe-{}", std::process::id()));
        std::fs::File::create_new(&file).unwrap();
        let accepted = is_executable_file(&file);
        std::fs::remove_file(&file).unwrap();
        assert_eq!(accepted, cfg!(not(unix)));
        assert!(!is_executable_file(&file));
    }

    #[test]
    fn reports_missing_executable_cleanly() {
        let result = run_command_with_timeout(
            "mirandro-nonexistent-binary-test-only",
            ["--version"],
            Duration::from_secs(1),
        );
        assert!(matches!(result, Err(ProcessError::NotFound { .. })));
    }

    #[cfg(unix)]
    #[test]
    fn enforces_command_timeout_and_reaps_child() {
        let result = run_command_with_timeout("sleep", ["5"], Duration::from_millis(120));
        assert!(matches!(result, Err(ProcessError::TimedOut { .. })));
    }

    #[test]
    fn builds_commands_from_spec_with_array_args_and_exact_env_mutations() {
        let spec = CommandSpec {
            program: PathBuf::from("/bundle/engine/tool"),
            args: vec![
                "--window-title".to_string(),
                "Mirandro; $(id)".to_string(),
                "--max-fps=60".to_string(),
            ],
            env_overrides: vec![
                ("ADB".to_string(), "/bundle/engine/adb".to_string()),
                (
                    "SCRCPY_SERVER_PATH".to_string(),
                    "/bundle/engine/scrcpy-server".to_string(),
                ),
            ],
            env_removals: vec!["STALE_ENGINE_VAR".to_string()],
        };

        for cmd in [
            build_command_from_spec(&spec),
            build_long_lived_command_from_spec(&spec),
        ] {
            assert_eq!(cmd.get_program(), OsStr::new("/bundle/engine/tool"));
            let args: Vec<&OsStr> = cmd.get_args().collect();
            assert_eq!(
                args,
                vec![
                    OsStr::new("--window-title"),
                    OsStr::new("Mirandro; $(id)"),
                    OsStr::new("--max-fps=60"),
                ]
            );
            let envs: Vec<(&OsStr, Option<&OsStr>)> = cmd.get_envs().collect();
            assert!(envs.contains(&(OsStr::new("STALE_ENGINE_VAR"), None)));
            assert!(envs.contains(&(OsStr::new("ADB"), Some(OsStr::new("/bundle/engine/adb")))));
            assert!(envs.contains(&(
                OsStr::new("SCRCPY_SERVER_PATH"),
                Some(OsStr::new("/bundle/engine/scrcpy-server")),
            )));
        }
    }

    #[cfg(unix)]
    #[test]
    fn runs_command_spec_applying_env_overrides_and_removals() {
        let spec = CommandSpec {
            program: PathBuf::from("env"),
            args: Vec::new(),
            env_overrides: vec![("MIRANDRO_SPEC_TEST".to_string(), "ok-value".to_string())],
            env_removals: vec!["HOME".to_string()],
        };
        let output = run_command_spec_with_timeout(&spec, Duration::from_secs(2))
            .expect("env command spec should succeed");
        assert!(output.success);
        assert!(output
            .stdout
            .lines()
            .any(|line| line == "MIRANDRO_SPEC_TEST=ok-value"));
        assert!(!output.stdout.lines().any(|line| line.starts_with("HOME=")));
    }
}
