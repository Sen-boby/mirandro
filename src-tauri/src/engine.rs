use crate::process::{
    is_executable_file, resolve_binary, run_command_spec_binary_with_timeout,
    run_command_spec_with_timeout, spawn_long_lived_spec, BinaryCommandOutput, CommandOutput,
};
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::process::Child;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tauri::Manager;

const ENGINE_PROBE_TIMEOUT: Duration = Duration::from_secs(5);
pub const ENGINE_SETTINGS_FILENAME: &str = "engine-settings.json";

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct EngineSettingsFile {
    #[serde(default)]
    preference: EnginePreference,
}

pub fn engine_settings_path(config_dir: &Path) -> PathBuf {
    config_dir.join(ENGINE_SETTINGS_FILENAME)
}

/// Load the persisted `EnginePreference` from `config_dir/engine-settings.json`.
/// Falls back cleanly to `EnginePreference::Auto` when missing, unreadable, or corrupt.
pub fn load_engine_preference(config_dir: &Path) -> EnginePreference {
    let path = engine_settings_path(config_dir);
    let contents = match std::fs::read_to_string(&path) {
        Ok(text) => text,
        Err(_) => return EnginePreference::Auto,
    };

    serde_json::from_str::<EngineSettingsFile>(&contents)
        .map(|settings| settings.preference)
        .unwrap_or(EnginePreference::Auto)
}

/// Persist `EnginePreference` as JSON inside `config_dir/engine-settings.json`.
pub fn save_engine_preference(
    config_dir: &Path,
    preference: EnginePreference,
) -> Result<(), String> {
    std::fs::create_dir_all(config_dir)
        .map_err(|err| format!("Failed to create config directory: {err}"))?;

    let payload = EngineSettingsFile { preference };
    let serialized = serde_json::to_string_pretty(&payload)
        .map_err(|err| format!("Failed to serialize engine preference: {err}"))?;

    let path = engine_settings_path(config_dir);
    std::fs::write(&path, format!("{serialized}\n"))
        .map_err(|err| format!("Failed to save engine preference: {err}"))
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EnginePreference {
    #[default]
    Auto,
    SystemPath,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EngineSource {
    Bundled,
    SystemPath,
    Unavailable,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EngineStatus {
    pub preference: EnginePreference,
    pub active_source: EngineSource,
    pub scrcpy_available: bool,
    pub adb_available: bool,
    pub scrcpy_version: Option<String>,
    pub adb_version: Option<String>,
    pub scrcpy_path: Option<String>,
    pub adb_path: Option<String>,
    pub fallback_reason: Option<String>,
    pub error_message: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CommandSpec {
    pub program: PathBuf,
    pub args: Vec<String>,
    pub env_overrides: Vec<(String, String)>,
    pub env_removals: Vec<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum BinaryKind {
    Scrcpy,
    Adb,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProbeSuccess {
    pub path: PathBuf,
    pub version: String,
}

/// System boundary adapter for locating bundled engine assets and checking file permissions.
pub trait ResourceLocator: Send + Sync {
    /// Resolve the bundled engine subfolder for a platform tag (e.g. `macos-arm64` -> `<resources>/engine/macos-arm64`).
    fn bundled_engine_dir(&self, platform_subfolder: &str) -> Option<PathBuf>;

    /// Check whether a regular file exists at `path`.
    fn file_exists(&self, path: &Path) -> bool;

    /// Check whether an executable file exists at `path`.
    fn is_executable(&self, path: &Path) -> bool;
}

/// System boundary adapter for executing `--version` probes on bundled and System PATH binaries.
pub trait BinaryProbe: Send + Sync {
    /// Probe a bundled binary at `path` using `--version` and explicit environment overrides.
    fn probe_bundled(
        &self,
        kind: BinaryKind,
        path: &Path,
        env_overrides: &[(String, String)],
    ) -> Result<ProbeSuccess, String>;

    /// Probe a system binary located via PATH using `--version` (clearing stale bundled env vars).
    fn probe_system(&self, kind: BinaryKind) -> Result<ProbeSuccess, String>;
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum HostPlatform {
    MacosArm64,
    MacosX86_64,
    WindowsX64,
    LinuxX64,
}

impl HostPlatform {
    fn from_os_arch(os: &str, arch: &str) -> Option<Self> {
        match (os, arch) {
            ("macos", "aarch64") => Some(Self::MacosArm64),
            ("macos", "x86_64") => Some(Self::MacosX86_64),
            ("windows", "x86_64") => Some(Self::WindowsX64),
            ("linux", "x86_64") => Some(Self::LinuxX64),
            _ => None,
        }
    }

    fn subfolder(self) -> &'static str {
        match self {
            Self::MacosArm64 => "macos-arm64",
            Self::MacosX86_64 => "macos-x86_64",
            Self::WindowsX64 => "windows-x64",
            Self::LinuxX64 => "linux-x64",
        }
    }

    fn scrcpy_filename(self) -> &'static str {
        match self {
            Self::WindowsX64 => "scrcpy.exe",
            Self::MacosArm64 | Self::MacosX86_64 | Self::LinuxX64 => "scrcpy",
        }
    }

    fn adb_filename(self) -> &'static str {
        match self {
            Self::WindowsX64 => "adb.exe",
            Self::MacosArm64 | Self::MacosX86_64 | Self::LinuxX64 => "adb",
        }
    }
}

pub struct EngineRuntime<L: ResourceLocator, P: BinaryProbe> {
    locator: L,
    probe: P,
    host_os: &'static str,
    host_arch: &'static str,
}

impl<L: ResourceLocator, P: BinaryProbe> EngineRuntime<L, P> {
    pub fn new(locator: L, probe: P) -> Self {
        Self::with_platform(locator, probe, std::env::consts::OS, std::env::consts::ARCH)
    }

    pub fn with_platform(
        locator: L,
        probe: P,
        host_os: &'static str,
        host_arch: &'static str,
    ) -> Self {
        Self {
            locator,
            probe,
            host_os,
            host_arch,
        }
    }

    fn try_resolve_bundled(&self) -> Result<(ProbeSuccess, ProbeSuccess), String> {
        let platform = HostPlatform::from_os_arch(self.host_os, self.host_arch).ok_or_else(
            || {
                format!(
                    "Bundled engine is not available for {}/{}.",
                    self.host_os, self.host_arch
                )
            },
        )?;

        let bundled_dir = self
            .locator
            .bundled_engine_dir(platform.subfolder())
            .ok_or_else(|| {
                format!(
                    "Bundled engine directory not found for {}.",
                    platform.subfolder()
                )
            })?;

        let scrcpy_path = bundled_dir.join(platform.scrcpy_filename());
        let server_path = bundled_dir.join("scrcpy-server");
        let adb_path = bundled_dir.join(platform.adb_filename());

        if !self.locator.is_executable(&scrcpy_path) {
            return Err(format!(
                "Bundled {} is missing or not executable.",
                platform.scrcpy_filename()
            ));
        }
        if !self.locator.file_exists(&server_path) {
            return Err("Bundled scrcpy-server is missing.".to_string());
        }
        if !self.locator.is_executable(&adb_path) {
            return Err(format!(
                "Bundled {} is missing or not executable.",
                platform.adb_filename()
            ));
        }

        let adb_path_str = adb_path.to_string_lossy().into_owned();
        let server_path_str = server_path.to_string_lossy().into_owned();

        let adb_env = vec![("ADB".to_string(), adb_path_str.clone())];
        let adb_probe = self
            .probe
            .probe_bundled(BinaryKind::Adb, &adb_path, &adb_env)
            .map_err(|err| format!("Bundled adb failed version probe: {err}"))?;

        let scrcpy_env = vec![
            ("ADB".to_string(), adb_path_str),
            ("SCRCPY_SERVER_PATH".to_string(), server_path_str),
        ];
        let scrcpy_probe = self
            .probe
            .probe_bundled(BinaryKind::Scrcpy, &scrcpy_path, &scrcpy_env)
            .map_err(|err| format!("Bundled scrcpy failed version probe: {err}"))?;

        Ok((scrcpy_probe, adb_probe))
    }

    fn resolve_system(
        &self,
        preference: EnginePreference,
        fallback_reason: Option<String>,
    ) -> EngineStatus {
        let scrcpy_res = self.probe.probe_system(BinaryKind::Scrcpy);
        let adb_res = self.probe.probe_system(BinaryKind::Adb);

        match (scrcpy_res, adb_res) {
            (Ok(scrcpy), Ok(adb)) => EngineStatus {
                preference,
                active_source: EngineSource::SystemPath,
                scrcpy_available: true,
                adb_available: true,
                scrcpy_version: Some(scrcpy.version),
                adb_version: Some(adb.version),
                scrcpy_path: Some(scrcpy.path.to_string_lossy().into_owned()),
                adb_path: Some(adb.path.to_string_lossy().into_owned()),
                fallback_reason,
                error_message: None,
            },
            (scrcpy_res, adb_res) => {
                let missing = match (scrcpy_res.is_ok(), adb_res.is_ok()) {
                    (false, false) => "scrcpy and adb",
                    (false, true) => "scrcpy",
                    (true, false) => "adb",
                    (true, true) => unreachable!(),
                };
                let error_message = match preference {
                    EnginePreference::Auto => format!(
                        "Neither the bundled engine nor system PATH provides working {missing}. Install {missing} on your PATH or reinstall Mirandro."
                    ),
                    EnginePreference::SystemPath => format!(
                        "System PATH does not provide working {missing}. Install {missing} on your PATH or switch engine preference to Auto."
                    ),
                };

                EngineStatus {
                    preference,
                    active_source: EngineSource::Unavailable,
                    scrcpy_available: scrcpy_res.is_ok(),
                    adb_available: adb_res.is_ok(),
                    scrcpy_version: scrcpy_res.as_ref().ok().map(|p| p.version.clone()),
                    adb_version: adb_res.as_ref().ok().map(|p| p.version.clone()),
                    scrcpy_path: scrcpy_res
                        .as_ref()
                        .ok()
                        .map(|p| p.path.to_string_lossy().into_owned()),
                    adb_path: adb_res
                        .as_ref()
                        .ok()
                        .map(|p| p.path.to_string_lossy().into_owned()),
                    fallback_reason,
                    error_message: Some(error_message),
                }
            }
        }
    }

    pub fn resolve_engine(&self, preference: EnginePreference) -> EngineStatus {
        match preference {
            EnginePreference::SystemPath => self.resolve_system(EnginePreference::SystemPath, None),
            EnginePreference::Auto => match self.try_resolve_bundled() {
                Ok((scrcpy, adb)) => EngineStatus {
                    preference,
                    active_source: EngineSource::Bundled,
                    scrcpy_available: true,
                    adb_available: true,
                    scrcpy_version: Some(scrcpy.version),
                    adb_version: Some(adb.version),
                    scrcpy_path: Some(scrcpy.path.to_string_lossy().into_owned()),
                    adb_path: Some(adb.path.to_string_lossy().into_owned()),
                    fallback_reason: None,
                    error_message: None,
                },
                Err(reason) => self.resolve_system(preference, Some(reason)),
            },
        }
    }

    pub fn prepare_adb(
        &self,
        status: &EngineStatus,
        args: &[&str],
    ) -> Result<CommandSpec, String> {
        let prepared_args = args.iter().map(|arg| (*arg).to_string()).collect();

        match status.active_source {
            EngineSource::Unavailable => Err(status
                .error_message
                .clone()
                .unwrap_or_else(|| "No working adb engine is available.".to_string())),
            EngineSource::Bundled => {
                if !status.adb_available {
                    return Err("Bundled adb is unavailable.".to_string());
                }
                let adb_path = status
                    .adb_path
                    .as_deref()
                    .ok_or_else(|| "Bundled adb path is missing.".to_string())?;

                Ok(CommandSpec {
                    program: PathBuf::from(adb_path),
                    args: prepared_args,
                    env_overrides: vec![("ADB".to_string(), adb_path.to_string())],
                    env_removals: Vec::new(),
                })
            }
            EngineSource::SystemPath => {
                if !status.adb_available {
                    return Err("System PATH adb is unavailable.".to_string());
                }
                let adb_path = status
                    .adb_path
                    .as_deref()
                    .ok_or_else(|| "System PATH adb path is missing.".to_string())?;

                Ok(CommandSpec {
                    program: PathBuf::from(adb_path),
                    args: prepared_args,
                    env_overrides: Vec::new(),
                    env_removals: vec!["ADB".to_string(), "SCRCPY_SERVER_PATH".to_string()],
                })
            }
        }
    }

    pub fn prepare_scrcpy(
        &self,
        status: &EngineStatus,
        args: &[&str],
    ) -> Result<CommandSpec, String> {
        let prepared_args = args.iter().map(|arg| (*arg).to_string()).collect();

        match status.active_source {
            EngineSource::Unavailable => Err(status
                .error_message
                .clone()
                .unwrap_or_else(|| "No working scrcpy engine is available.".to_string())),
            EngineSource::Bundled => {
                if !status.scrcpy_available || !status.adb_available {
                    return Err("Bundled scrcpy/adb engine is incomplete.".to_string());
                }
                let scrcpy_path = status
                    .scrcpy_path
                    .as_deref()
                    .ok_or_else(|| "Bundled scrcpy path is missing.".to_string())?;
                let adb_path = status
                    .adb_path
                    .as_deref()
                    .ok_or_else(|| "Bundled adb path is missing.".to_string())?;
                let server_path = Path::new(scrcpy_path)
                    .parent()
                    .ok_or_else(|| {
                        "Bundled scrcpy path has no parent directory for scrcpy-server.".to_string()
                    })?
                    .join("scrcpy-server");

                Ok(CommandSpec {
                    program: PathBuf::from(scrcpy_path),
                    args: prepared_args,
                    env_overrides: vec![
                        ("ADB".to_string(), adb_path.to_string()),
                        (
                            "SCRCPY_SERVER_PATH".to_string(),
                            server_path.to_string_lossy().into_owned(),
                        ),
                    ],
                    env_removals: Vec::new(),
                })
            }
            EngineSource::SystemPath => {
                if !status.scrcpy_available {
                    return Err("System PATH scrcpy is unavailable.".to_string());
                }
                let scrcpy_path = status
                    .scrcpy_path
                    .as_deref()
                    .ok_or_else(|| "System PATH scrcpy path is missing.".to_string())?;

                Ok(CommandSpec {
                    program: PathBuf::from(scrcpy_path),
                    args: prepared_args,
                    env_overrides: Vec::new(),
                    env_removals: vec!["ADB".to_string(), "SCRCPY_SERVER_PATH".to_string()],
                })
            }
        }
    }

    /// Execute a bounded-timeout `adb` command using the resolved engine status and environment hygiene.
    pub fn run_adb(
        &self,
        status: &EngineStatus,
        args: &[&str],
        timeout: Duration,
    ) -> Result<CommandOutput, String> {
        let spec = self.prepare_adb(status, args)?;
        run_command_spec_with_timeout(&spec, timeout).map_err(|err| err.to_string())
    }

    /// Execute a bounded-timeout `adb` command that captures raw binary stdout (such as `exec-out screencap -p`).
    pub fn run_adb_binary(
        &self,
        status: &EngineStatus,
        args: &[&str],
        timeout: Duration,
        max_stdout_bytes: usize,
    ) -> Result<BinaryCommandOutput, String> {
        let spec = self.prepare_adb(status, args)?;
        run_command_spec_binary_with_timeout(&spec, timeout, max_stdout_bytes)
            .map_err(|err| err.to_string())
    }

    /// Spawn a long-lived `scrcpy` process (mirroring, recording, camera, or virtual display)
    /// using the resolved engine status and environment hygiene.
    pub fn spawn_scrcpy<S: AsRef<str>>(
        &self,
        status: &EngineStatus,
        args: &[S],
    ) -> Result<Child, String> {
        let borrowed: Vec<&str> = args.iter().map(AsRef::as_ref).collect();
        let spec = self.prepare_scrcpy(status, &borrowed)?;
        // Recheck even when a previously working engine is cached.
        if status.active_source == EngineSource::Bundled {
            verify_server(&spec.program.with_file_name("scrcpy-server"))?;
        }
        spawn_long_lived_spec(&spec).map_err(|err| {
            if err.kind() == std::io::ErrorKind::NotFound {
                format!(
                    "scrcpy executable was not found at '{}'.",
                    spec.program.display()
                )
            } else {
                format!("Failed to start scrcpy: {err}")
            }
        })
    }
}

/// Production OS adapter that locates bundled engine assets under the app resource directory.
#[derive(Debug, Clone)]
pub struct OsResourceLocator {
    resource_dir: Option<PathBuf>,
}

impl OsResourceLocator {
    pub fn new(resource_dir: Option<PathBuf>) -> Self {
        Self { resource_dir }
    }
}

// Android server shared by the v5.1 archives. Update with engine-manifest.json.
fn verify_server(path: &Path) -> Result<(), String> {
    use sha2::{Digest, Sha256};
    use std::io::Read;
    const EXPECTED: [u8; 32] = [
        0x7a, 0xdb, 0x82, 0xc9, 0x63, 0x4e, 0x1, 0x5d, 0xf3, 0xb3, 0x4d, 0x7e, 0xef, 0x44, 0xa2,
        0xa0, 0xfd, 0xe4, 0xcd, 0x2a, 0x5d, 0x30, 0x2a, 0x88, 0x6e, 0x43, 0x8e, 0x47, 0xf1, 0x5c,
        0x17, 0x39,
    ];
    let mut file = std::fs::File::open(path)
        .map_err(|err| format!("Bundled scrcpy-server missing or inaccessible: {err}"))?;
    let mut hash = Sha256::new();
    let mut buf = [0; 8192];
    loop {
        let n = file
            .read(&mut buf)
            .map_err(|err| format!("Cannot read bundled scrcpy-server: {err}"))?;
        if n == 0 {
            break;
        }
        hash.update(&buf[..n]);
    }
    if hash.finalize()[..] != EXPECTED {
        return Err("Bundled scrcpy-server integrity check failed.".into());
    }
    Ok(())
}

impl ResourceLocator for OsResourceLocator {
    fn bundled_engine_dir(&self, platform_subfolder: &str) -> Option<PathBuf> {
        let root = self.resource_dir.as_ref()?;
        let direct = root.join("engine").join(platform_subfolder);
        if direct.is_dir() {
            return Some(direct);
        }
        let nested = root.join("resources").join("engine").join(platform_subfolder);
        if nested.is_dir() {
            return Some(nested);
        }
        None
    }

    fn file_exists(&self, path: &Path) -> bool {
        path.is_file()
    }

    fn is_executable(&self, path: &Path) -> bool {
        is_executable_file(path)
    }
}

/// Production OS adapter that probes bundled and System PATH executables with a 5-second timeout.
#[derive(Debug, Clone, Copy, Default)]
pub struct OsBinaryProbe;

impl OsBinaryProbe {
    fn parse_version(kind: BinaryKind, output: &str) -> Option<String> {
        match kind {
            BinaryKind::Scrcpy => parse_scrcpy_version(output),
            BinaryKind::Adb => parse_adb_version(output),
        }
    }

    fn probe_executable(
        kind: BinaryKind,
        executable: &Path,
        env_overrides: &[(String, String)],
        env_removals: &[&str],
    ) -> Result<ProbeSuccess, String> {
        let spec = CommandSpec {
            program: executable.to_path_buf(),
            args: vec!["--version".to_string()],
            env_overrides: env_overrides.to_vec(),
            env_removals: env_removals.iter().map(|key| (*key).to_string()).collect(),
        };
        let output = run_command_spec_with_timeout(&spec, ENGINE_PROBE_TIMEOUT)
            .map_err(|err| err.to_string())?;

        if !output.success {
            let detail = output
                .stderr
                .lines()
                .chain(output.stdout.lines())
                .map(str::trim)
                .find(|line| !line.is_empty());
            return match (output.status_code, detail) {
                (Some(code), Some(msg)) => Err(format!("exited with code {code}: {msg}")),
                (Some(code), None) => Err(format!("exited with code {code}")),
                (None, Some(msg)) => Err(format!("terminated abnormally: {msg}")),
                (None, None) => Err("terminated abnormally without output".to_string()),
            };
        }

        let raw = if output.stdout.trim().is_empty() {
            &output.stderr
        } else {
            &output.stdout
        };

        let version = Self::parse_version(kind, raw)
            .ok_or_else(|| "returned empty version output".to_string())?;

        Ok(ProbeSuccess {
            path: executable.to_path_buf(),
            version,
        })
    }
}

impl BinaryProbe for OsBinaryProbe {
    fn probe_bundled(
        &self,
        kind: BinaryKind,
        path: &Path,
        env_overrides: &[(String, String)],
    ) -> Result<ProbeSuccess, String> {
        Self::probe_executable(kind, path, env_overrides, &[])
    }

    fn probe_system(&self, kind: BinaryKind) -> Result<ProbeSuccess, String> {
        let name = match kind {
            BinaryKind::Scrcpy => "scrcpy",
            BinaryKind::Adb => "adb",
        };
        let executable = resolve_binary(name);
        Self::probe_executable(kind, &executable, &[], &["ADB", "SCRCPY_SERVER_PATH"])
    }
}

pub(crate) fn parse_scrcpy_version(output: &str) -> Option<String> {
    let first_line = output.lines().map(str::trim).find(|line| !line.is_empty())?;
    let mut parts = first_line.split_whitespace();
    match (parts.next(), parts.next()) {
        (Some(bin), Some(ver)) if bin.eq_ignore_ascii_case("scrcpy") => Some(ver.to_string()),
        _ => Some(first_line.to_string()),
    }
}

pub(crate) fn parse_adb_version(output: &str) -> Option<String> {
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

impl EngineRuntime<OsResourceLocator, OsBinaryProbe> {
    pub fn new_os(resource_dir: Option<PathBuf>) -> Self {
        Self::new(OsResourceLocator::new(resource_dir), OsBinaryProbe)
    }
}

struct EngineManagerInner<L: ResourceLocator, P: BinaryProbe> {
    runtime: Arc<EngineRuntime<L, P>>,
    preference: EnginePreference,
    cached_status: Option<EngineStatus>,
}

/// Thread-safe, cloneable shared engine runtime state with preference management
/// and cached status resolution to avoid redundant binary probing across callers.
pub struct EngineManager<L: ResourceLocator, P: BinaryProbe> {
    inner: Arc<Mutex<EngineManagerInner<L, P>>>,
}

impl<L: ResourceLocator, P: BinaryProbe> Clone for EngineManager<L, P> {
    fn clone(&self) -> Self {
        Self {
            inner: Arc::clone(&self.inner),
        }
    }
}

impl<L: ResourceLocator, P: BinaryProbe> EngineManager<L, P> {
    pub fn from_runtime(runtime: EngineRuntime<L, P>, preference: EnginePreference) -> Self {
        Self {
            inner: Arc::new(Mutex::new(EngineManagerInner {
                runtime: Arc::new(runtime),
                preference,
                cached_status: None,
            })),
        }
    }

    pub fn preference(&self) -> EnginePreference {
        let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        guard.preference
    }

    pub fn set_preference(&self, preference: EnginePreference) {
        let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if guard.preference != preference {
            guard.preference = preference;
            guard.cached_status = None;
        }
    }

    /// Force a fresh engine resolution probe under the active preference and update the shared cache.
    pub fn refresh_status(&self) -> EngineStatus {
        let (runtime, preference) = {
            let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
            (Arc::clone(&guard.runtime), guard.preference)
        };

        let status = runtime.resolve_engine(preference);

        let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if guard.preference == preference && Arc::ptr_eq(&guard.runtime, &runtime) {
            guard.cached_status = Some(status.clone());
        }
        status
    }

    fn active_runtime_and_status(&self) -> (Arc<EngineRuntime<L, P>>, EngineStatus) {
        let (runtime, preference) = {
            let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
            if let Some(status) = guard.cached_status.as_ref() {
                if status.preference == guard.preference
                    && status.active_source != EngineSource::Unavailable
                {
                    return (Arc::clone(&guard.runtime), status.clone());
                }
            }
            (Arc::clone(&guard.runtime), guard.preference)
        };

        let status = runtime.resolve_engine(preference);

        let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if guard.preference == preference && Arc::ptr_eq(&guard.runtime, &runtime) {
            guard.cached_status = Some(status.clone());
        }
        (runtime, status)
    }

    /// Return the active resolved `EngineStatus`, reusing the cached working status when valid.
    pub fn active_status(&self) -> EngineStatus {
        self.active_runtime_and_status().1
    }

    pub fn prepare_adb(&self, args: &[&str]) -> Result<CommandSpec, String> {
        let (runtime, status) = self.active_runtime_and_status();
        runtime.prepare_adb(&status, args)
    }

    pub fn prepare_scrcpy(&self, args: &[&str]) -> Result<CommandSpec, String> {
        let (runtime, status) = self.active_runtime_and_status();
        runtime.prepare_scrcpy(&status, args)
    }

    pub fn run_adb(&self, args: &[&str], timeout: Duration) -> Result<CommandOutput, String> {
        let (runtime, status) = self.active_runtime_and_status();
        runtime.run_adb(&status, args, timeout)
    }

    pub fn run_adb_binary(
        &self,
        args: &[&str],
        timeout: Duration,
        max_stdout_bytes: usize,
    ) -> Result<BinaryCommandOutput, String> {
        let (runtime, status) = self.active_runtime_and_status();
        runtime.run_adb_binary(&status, args, timeout, max_stdout_bytes)
    }

    pub fn spawn_scrcpy<S: AsRef<str>>(&self, args: &[S]) -> Result<Child, String> {
        let (runtime, status) = self.active_runtime_and_status();
        runtime.spawn_scrcpy(&status, args)
    }
}

pub type EngineState = EngineManager<OsResourceLocator, OsBinaryProbe>;

impl EngineState {
    pub fn new() -> Self {
        Self::with_resource_dir(None)
    }

    pub fn with_resource_dir(resource_dir: Option<PathBuf>) -> Self {
        Self::from_runtime(EngineRuntime::new_os(resource_dir), EnginePreference::Auto)
    }

    pub fn set_resource_dir(&self, resource_dir: Option<PathBuf>) {
        let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        guard.runtime = Arc::new(EngineRuntime::new_os(resource_dir));
        guard.cached_status = None;
    }
}

impl Default for EngineState {
    fn default() -> Self {
        Self::new()
    }
}

#[tauri::command]
pub async fn get_engine_status(
    engine: tauri::State<'_, EngineState>,
) -> Result<EngineStatus, String> {
    let engine_state = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || engine_state.active_status())
        .await
        .map_err(|err| format!("Failed to resolve engine status: {err}"))
}

#[tauri::command]
pub async fn set_engine_preference(
    app: tauri::AppHandle,
    engine: tauri::State<'_, EngineState>,
    preference: EnginePreference,
) -> Result<EngineStatus, String> {
    let config_dir = app
        .path()
        .app_config_dir()
        .map_err(|err| format!("Failed to resolve app config directory: {err}"))?;
    let engine_state = engine.inner().clone();

    tauri::async_runtime::spawn_blocking(move || {
        save_engine_preference(&config_dir, preference)?;
        engine_state.set_preference(preference);
        Ok(engine_state.refresh_status())
    })
    .await
    .map_err(|err| format!("Failed to update engine preference: {err}"))?
}

#[tauri::command]
pub async fn recheck_engine_status(
    engine: tauri::State<'_, EngineState>,
) -> Result<EngineStatus, String> {
    let engine_state = engine.inner().clone();
    tauri::async_runtime::spawn_blocking(move || engine_state.refresh_status())
        .await
        .map_err(|err| format!("Failed to recheck engine status: {err}"))
}

#[cfg(test)]
mod tests {
    use super::{
        BinaryKind, BinaryProbe, EnginePreference, EngineRuntime, EngineSource, ProbeSuccess,
        ResourceLocator,
    };
    use std::collections::{HashMap, HashSet};
    use std::path::{Path, PathBuf};
    use std::sync::atomic::{AtomicUsize, Ordering};

    struct MockResourceLocator {
        resource_root: Option<PathBuf>,
        regular_files: HashSet<PathBuf>,
        executable_files: HashSet<PathBuf>,
        dir_lookup_count: AtomicUsize,
    }

    impl MockResourceLocator {
        fn with_bundled_set(root: &str, platform_subfolder: &str, exe_suffix: &str) -> Self {
            let root_path = PathBuf::from(root);
            let dir = root_path.join("engine").join(platform_subfolder);
            let scrcpy = dir.join(format!("scrcpy{exe_suffix}"));
            let adb = dir.join(format!("adb{exe_suffix}"));
            let server = dir.join("scrcpy-server");

            let mut regular_files = HashSet::new();
            regular_files.insert(scrcpy.clone());
            regular_files.insert(adb.clone());
            regular_files.insert(server);

            let mut executable_files = HashSet::new();
            executable_files.insert(scrcpy);
            executable_files.insert(adb);

            Self {
                resource_root: Some(root_path),
                regular_files,
                executable_files,
                dir_lookup_count: AtomicUsize::new(0),
            }
        }
    }

    impl ResourceLocator for MockResourceLocator {
        fn bundled_engine_dir(&self, platform_subfolder: &str) -> Option<PathBuf> {
            self.dir_lookup_count.fetch_add(1, Ordering::SeqCst);
            self.resource_root
                .as_ref()
                .map(|root| root.join("engine").join(platform_subfolder))
        }

        fn file_exists(&self, path: &Path) -> bool {
            self.regular_files.contains(path)
        }

        fn is_executable(&self, path: &Path) -> bool {
            self.executable_files.contains(path)
        }
    }

    struct MockBinaryProbe {
        bundled_results: HashMap<(BinaryKind, PathBuf), Result<String, String>>,
        system_scrcpy: Result<ProbeSuccess, String>,
        system_adb: Result<ProbeSuccess, String>,
        bundled_probe_count: AtomicUsize,
    }

    impl MockBinaryProbe {
        fn new_healthy_bundled(scrcpy_path: PathBuf, adb_path: PathBuf) -> Self {
            let mut bundled_results = HashMap::new();
            bundled_results.insert((BinaryKind::Scrcpy, scrcpy_path), Ok("3.3.1".to_string()));
            bundled_results.insert(
                (BinaryKind::Adb, adb_path),
                Ok("1.0.41 (35.0.2)".to_string()),
            );
            Self {
                bundled_results,
                system_scrcpy: Ok(ProbeSuccess {
                    path: PathBuf::from("/usr/local/bin/scrcpy"),
                    version: "3.1.0".to_string(),
                }),
                system_adb: Ok(ProbeSuccess {
                    path: PathBuf::from("/usr/local/bin/adb"),
                    version: "1.0.41 (34.0.5)".to_string(),
                }),
                bundled_probe_count: AtomicUsize::new(0),
            }
        }
    }

    impl BinaryProbe for MockBinaryProbe {
        fn probe_bundled(
            &self,
            kind: BinaryKind,
            path: &Path,
            _env_overrides: &[(String, String)],
        ) -> Result<ProbeSuccess, String> {
            self.bundled_probe_count.fetch_add(1, Ordering::SeqCst);
            match self.bundled_results.get(&(kind, path.to_path_buf())) {
                Some(Ok(version)) => Ok(ProbeSuccess {
                    path: path.to_path_buf(),
                    version: version.clone(),
                }),
                Some(Err(err)) => Err(err.clone()),
                None => Err(format!("Unexpected bundled probe for {}", path.display())),
            }
        }

        fn probe_system(&self, kind: BinaryKind) -> Result<ProbeSuccess, String> {
            match kind {
                BinaryKind::Scrcpy => self.system_scrcpy.clone(),
                BinaryKind::Adb => self.system_adb.clone(),
            }
        }
    }

    #[test]
    fn resolves_bundled_engine_for_all_supported_host_targets() {
        let cases = [
            (
                "macos",
                "aarch64",
                "macos-arm64",
                "",
                "/bundle/engine/macos-arm64/scrcpy",
                "/bundle/engine/macos-arm64/adb",
            ),
            (
                "macos",
                "x86_64",
                "macos-x86_64",
                "",
                "/bundle/engine/macos-x86_64/scrcpy",
                "/bundle/engine/macos-x86_64/adb",
            ),
            (
                "windows",
                "x86_64",
                "windows-x64",
                ".exe",
                "/bundle/engine/windows-x64/scrcpy.exe",
                "/bundle/engine/windows-x64/adb.exe",
            ),
            (
                "linux",
                "x86_64",
                "linux-x64",
                "",
                "/bundle/engine/linux-x64/scrcpy",
                "/bundle/engine/linux-x64/adb",
            ),
        ];

        for (os, arch, subfolder, suffix, expected_scrcpy, expected_adb) in cases {
            let scrcpy_key = PathBuf::from("/bundle")
                .join("engine")
                .join(subfolder)
                .join(format!("scrcpy{suffix}"));
            let adb_key = PathBuf::from("/bundle")
                .join("engine")
                .join(subfolder)
                .join(format!("adb{suffix}"));
            let locator = MockResourceLocator::with_bundled_set("/bundle", subfolder, suffix);
            let probe = MockBinaryProbe::new_healthy_bundled(scrcpy_key, adb_key);
            let runtime = EngineRuntime::with_platform(locator, probe, os, arch);

            let status = runtime.resolve_engine(EnginePreference::Auto);

            assert_eq!(status.preference, EnginePreference::Auto);
            assert_eq!(status.active_source, EngineSource::Bundled);
            assert!(status.scrcpy_available);
            assert!(status.adb_available);
            assert_eq!(status.scrcpy_version.as_deref(), Some("3.3.1"));
            assert_eq!(status.adb_version.as_deref(), Some("1.0.41 (35.0.2)"));
            assert_eq!(
                status.scrcpy_path.as_deref().map(Path::new),
                Some(Path::new(expected_scrcpy))
            );
            assert_eq!(
                status.adb_path.as_deref().map(Path::new),
                Some(Path::new(expected_adb))
            );
            assert_eq!(status.fallback_reason, None);
            assert_eq!(status.error_message, None);
        }
    }

    #[test]
    fn rejects_bundled_set_atomically_when_scrcpy_server_is_missing() {
        let mut locator = MockResourceLocator::with_bundled_set("/bundle", "macos-arm64", "");
        let missing_server = PathBuf::from("/bundle")
            .join("engine")
            .join("macos-arm64")
            .join("scrcpy-server");
        locator.regular_files.remove(&missing_server);

        let scrcpy_key = PathBuf::from("/bundle")
            .join("engine")
            .join("macos-arm64")
            .join("scrcpy");
        let adb_key = PathBuf::from("/bundle")
            .join("engine")
            .join("macos-arm64")
            .join("adb");
        let probe = MockBinaryProbe::new_healthy_bundled(scrcpy_key, adb_key);
        let runtime = EngineRuntime::with_platform(locator, probe, "macos", "aarch64");

        let status = runtime.resolve_engine(EnginePreference::Auto);

        assert_eq!(status.preference, EnginePreference::Auto);
        assert_eq!(status.active_source, EngineSource::SystemPath);
        assert!(status.scrcpy_available);
        assert!(status.adb_available);
        assert_eq!(status.scrcpy_version.as_deref(), Some("3.1.0"));
        assert_eq!(status.adb_version.as_deref(), Some("1.0.41 (34.0.5)"));
        assert_eq!(
            status.scrcpy_path.as_deref().map(Path::new),
            Some(Path::new("/usr/local/bin/scrcpy"))
        );
        assert_eq!(
            status.adb_path.as_deref().map(Path::new),
            Some(Path::new("/usr/local/bin/adb"))
        );
        assert_eq!(
            status.fallback_reason.as_deref(),
            Some("Bundled scrcpy-server is missing.")
        );
        assert_eq!(status.error_message, None);
        assert_eq!(runtime.probe.bundled_probe_count.load(Ordering::SeqCst), 0);
    }

    #[test]
    fn falls_back_to_system_path_when_bundled_probe_fails() {
        let locator = MockResourceLocator::with_bundled_set("/bundle", "macos-arm64", "");
        let scrcpy_key = PathBuf::from("/bundle")
            .join("engine")
            .join("macos-arm64")
            .join("scrcpy");
        let adb_key = PathBuf::from("/bundle")
            .join("engine")
            .join("macos-arm64")
            .join("adb");
        let mut probe = MockBinaryProbe::new_healthy_bundled(scrcpy_key.clone(), adb_key);
        probe.bundled_results.insert(
            (BinaryKind::Scrcpy, scrcpy_key),
            Err("killed by Gatekeeper (signal 9)".to_string()),
        );
        let runtime = EngineRuntime::with_platform(locator, probe, "macos", "aarch64");

        let status = runtime.resolve_engine(EnginePreference::Auto);

        assert_eq!(status.preference, EnginePreference::Auto);
        assert_eq!(status.active_source, EngineSource::SystemPath);
        assert!(status.scrcpy_available);
        assert!(status.adb_available);
        assert_eq!(status.scrcpy_version.as_deref(), Some("3.1.0"));
        assert_eq!(status.adb_version.as_deref(), Some("1.0.41 (34.0.5)"));
        assert_eq!(
            status.scrcpy_path.as_deref().map(Path::new),
            Some(Path::new("/usr/local/bin/scrcpy"))
        );
        assert_eq!(
            status.adb_path.as_deref().map(Path::new),
            Some(Path::new("/usr/local/bin/adb"))
        );
        assert_eq!(
            status.fallback_reason.as_deref(),
            Some("Bundled scrcpy failed version probe: killed by Gatekeeper (signal 9)")
        );
        assert_eq!(status.error_message, None);
    }

    #[test]
    fn returns_unavailable_with_actionable_error_when_bundled_and_system_both_fail() {
        let locator = MockResourceLocator {
            resource_root: None,
            regular_files: HashSet::new(),
            executable_files: HashSet::new(),
            dir_lookup_count: AtomicUsize::new(0),
        };
        let probe = MockBinaryProbe {
            bundled_results: HashMap::new(),
            system_scrcpy: Err("scrcpy was not found on system PATH".to_string()),
            system_adb: Err("adb was not found on system PATH".to_string()),
            bundled_probe_count: AtomicUsize::new(0),
        };
        let runtime = EngineRuntime::with_platform(locator, probe, "linux", "x86_64");

        let status = runtime.resolve_engine(EnginePreference::Auto);

        assert_eq!(status.preference, EnginePreference::Auto);
        assert_eq!(status.active_source, EngineSource::Unavailable);
        assert!(!status.scrcpy_available);
        assert!(!status.adb_available);
        assert_eq!(status.scrcpy_version, None);
        assert_eq!(status.adb_version, None);
        assert_eq!(status.scrcpy_path, None);
        assert_eq!(status.adb_path, None);
        assert_eq!(
            status.fallback_reason.as_deref(),
            Some("Bundled engine directory not found for linux-x64.")
        );
        assert_eq!(
            status.error_message.as_deref(),
            Some("Neither the bundled engine nor system PATH provides working scrcpy and adb. Install scrcpy and adb on your PATH or reinstall Mirandro.")
        );
    }

    #[test]
    fn system_path_preference_skips_healthy_bundled_engine_and_leaves_fallback_reason_none() {
        let locator = MockResourceLocator::with_bundled_set("/bundle", "macos-arm64", "");
        let scrcpy_key = PathBuf::from("/bundle")
            .join("engine")
            .join("macos-arm64")
            .join("scrcpy");
        let adb_key = PathBuf::from("/bundle")
            .join("engine")
            .join("macos-arm64")
            .join("adb");
        let probe = MockBinaryProbe::new_healthy_bundled(scrcpy_key, adb_key);
        let runtime = EngineRuntime::with_platform(locator, probe, "macos", "aarch64");

        let status = runtime.resolve_engine(EnginePreference::SystemPath);

        assert_eq!(status.preference, EnginePreference::SystemPath);
        assert_eq!(status.active_source, EngineSource::SystemPath);
        assert!(status.scrcpy_available);
        assert!(status.adb_available);
        assert_eq!(status.scrcpy_version.as_deref(), Some("3.1.0"));
        assert_eq!(status.adb_version.as_deref(), Some("1.0.41 (34.0.5)"));
        assert_eq!(
            status.scrcpy_path.as_deref().map(Path::new),
            Some(Path::new("/usr/local/bin/scrcpy"))
        );
        assert_eq!(
            status.adb_path.as_deref().map(Path::new),
            Some(Path::new("/usr/local/bin/adb"))
        );
        assert_eq!(status.fallback_reason, None);
        assert_eq!(status.error_message, None);
        assert_eq!(runtime.locator.dir_lookup_count.load(Ordering::SeqCst), 0);
        assert_eq!(runtime.probe.bundled_probe_count.load(Ordering::SeqCst), 0);
    }

    #[test]
    fn prepares_bundled_and_system_command_specs_with_exact_env_hygiene_and_array_args() {
        let locator = MockResourceLocator::with_bundled_set("/bundle", "macos-arm64", "");
        let scrcpy_key = PathBuf::from("/bundle")
            .join("engine")
            .join("macos-arm64")
            .join("scrcpy");
        let adb_key = PathBuf::from("/bundle")
            .join("engine")
            .join("macos-arm64")
            .join("adb");
        let probe = MockBinaryProbe::new_healthy_bundled(scrcpy_key, adb_key);
        let runtime = EngineRuntime::with_platform(locator, probe, "macos", "aarch64");

        // Bundled mode: injects exact ADB and SCRCPY_SERVER_PATH overrides, empty env_removals.
        let bundled_status = runtime.resolve_engine(EnginePreference::Auto);
        let bundled_scrcpy = runtime
            .prepare_scrcpy(
                &bundled_status,
                &["-s", "device-1", "--window-title", "Mirandro; $(id)"],
            )
            .expect("bundled scrcpy command spec should succeed");
        assert_eq!(
            bundled_scrcpy.program.as_path(),
            Path::new("/bundle/engine/macos-arm64/scrcpy")
        );
        assert_eq!(
            bundled_scrcpy.args,
            vec![
                "-s".to_string(),
                "device-1".to_string(),
                "--window-title".to_string(),
                "Mirandro; $(id)".to_string(),
            ]
        );
        assert_eq!(bundled_scrcpy.env_overrides.len(), 2);
        assert_eq!(bundled_scrcpy.env_overrides[0].0, "ADB");
        assert_eq!(
            Path::new(&bundled_scrcpy.env_overrides[0].1),
            Path::new("/bundle/engine/macos-arm64/adb")
        );
        assert_eq!(bundled_scrcpy.env_overrides[1].0, "SCRCPY_SERVER_PATH");
        assert_eq!(
            Path::new(&bundled_scrcpy.env_overrides[1].1),
            Path::new("/bundle/engine/macos-arm64/scrcpy-server")
        );
        assert!(bundled_scrcpy.env_removals.is_empty());

        let bundled_adb = runtime
            .prepare_adb(&bundled_status, &["devices", "-l"])
            .expect("bundled adb command spec should succeed");
        assert_eq!(
            bundled_adb.program.as_path(),
            Path::new("/bundle/engine/macos-arm64/adb")
        );
        assert_eq!(
            bundled_adb.args,
            vec!["devices".to_string(), "-l".to_string()]
        );
        assert_eq!(bundled_adb.env_overrides.len(), 1);
        assert_eq!(bundled_adb.env_overrides[0].0, "ADB");
        assert_eq!(
            Path::new(&bundled_adb.env_overrides[0].1),
            Path::new("/bundle/engine/macos-arm64/adb")
        );
        assert!(bundled_adb.env_removals.is_empty());

        // SystemPath mode: empty env_overrides and explicit ADB + SCRCPY_SERVER_PATH env_removals.
        let system_status = runtime.resolve_engine(EnginePreference::SystemPath);
        let system_scrcpy = runtime
            .prepare_scrcpy(&system_status, &["--version"])
            .expect("system scrcpy command spec should succeed");
        assert_eq!(
            system_scrcpy.program.as_path(),
            Path::new("/usr/local/bin/scrcpy")
        );
        assert_eq!(system_scrcpy.args, vec!["--version".to_string()]);
        assert!(system_scrcpy.env_overrides.is_empty());
        assert_eq!(
            system_scrcpy.env_removals,
            vec!["ADB".to_string(), "SCRCPY_SERVER_PATH".to_string()]
        );

        let system_adb = runtime
            .prepare_adb(&system_status, &["version"])
            .expect("system adb command spec should succeed");
        assert_eq!(
            system_adb.program.as_path(),
            Path::new("/usr/local/bin/adb")
        );
        assert_eq!(system_adb.args, vec!["version".to_string()]);
        assert!(system_adb.env_overrides.is_empty());
        assert_eq!(
            system_adb.env_removals,
            vec!["ADB".to_string(), "SCRCPY_SERVER_PATH".to_string()]
        );

        // Unavailable mode: fails cleanly with status error message.
        let unavailable_status = super::EngineStatus {
            preference: EnginePreference::Auto,
            active_source: EngineSource::Unavailable,
            scrcpy_available: false,
            adb_available: false,
            scrcpy_version: None,
            adb_version: None,
            scrcpy_path: None,
            adb_path: None,
            fallback_reason: Some("Bundled engine missing.".to_string()),
            error_message: Some("Install scrcpy and adb on PATH.".to_string()),
        };
        assert_eq!(
            runtime.prepare_scrcpy(&unavailable_status, &["--version"]),
            Err("Install scrcpy and adb on PATH.".to_string())
        );
        assert_eq!(
            runtime.prepare_adb(&unavailable_status, &["devices"]),
            Err("Install scrcpy and adb on PATH.".to_string())
        );
    }

    #[test]
    fn serializes_engine_status_with_camel_case_fields_and_snake_case_enums() {
        let locator = MockResourceLocator::with_bundled_set("/bundle", "macos-arm64", "");
        let scrcpy_key = PathBuf::from("/bundle")
            .join("engine")
            .join("macos-arm64")
            .join("scrcpy");
        let adb_key = PathBuf::from("/bundle")
            .join("engine")
            .join("macos-arm64")
            .join("adb");
        let probe = MockBinaryProbe::new_healthy_bundled(scrcpy_key, adb_key);
        let runtime = EngineRuntime::with_platform(locator, probe, "macos", "aarch64");

        let status = runtime.resolve_engine(EnginePreference::SystemPath);
        let json = serde_json::to_value(&status).expect("EngineStatus should serialize to JSON");

        assert_eq!(json["preference"], "system_path");
        assert_eq!(json["activeSource"], "system_path");
        assert_eq!(json["scrcpyAvailable"], true);
        assert_eq!(json["adbAvailable"], true);
        assert_eq!(json["scrcpyVersion"], "3.1.0");
        assert_eq!(json["adbVersion"], "1.0.41 (34.0.5)");
        assert_eq!(json["fallbackReason"], serde_json::Value::Null);
        assert_eq!(json["errorMessage"], serde_json::Value::Null);
    }

    #[test]
    fn engine_manager_caches_resolution_and_invalidates_on_preference_change_or_refresh() {
        let locator = MockResourceLocator::with_bundled_set("/bundle", "macos-arm64", "");
        let scrcpy_key = PathBuf::from("/bundle")
            .join("engine")
            .join("macos-arm64")
            .join("scrcpy");
        let adb_key = PathBuf::from("/bundle")
            .join("engine")
            .join("macos-arm64")
            .join("adb");
        let probe = MockBinaryProbe::new_healthy_bundled(scrcpy_key, adb_key);
        let runtime = EngineRuntime::with_platform(locator, probe, "macos", "aarch64");
        let manager = super::EngineManager::from_runtime(runtime, EnginePreference::Auto);

        assert_eq!(manager.preference(), EnginePreference::Auto);

        // First call probes bundled binaries (2 probes: adb + scrcpy) and caches the working status.
        let adb_spec_1 = manager
            .prepare_adb(&["devices", "-l"])
            .expect("bundled adb spec should succeed");
        assert_eq!(
            adb_spec_1.program.as_path(),
            Path::new("/bundle/engine/macos-arm64/adb")
        );
        assert_eq!(adb_spec_1.env_overrides.len(), 1);
        assert!(adb_spec_1.env_removals.is_empty());

        // Subsequent calls reuse the cache without invoking extra probes.
        let scrcpy_spec = manager
            .prepare_scrcpy(&["--serial=DEV001", "--no-audio"])
            .expect("bundled scrcpy spec should succeed");
        assert_eq!(
            scrcpy_spec.program.as_path(),
            Path::new("/bundle/engine/macos-arm64/scrcpy")
        );
        assert_eq!(scrcpy_spec.env_overrides.len(), 2);
        assert!(scrcpy_spec.env_removals.is_empty());

        let status_cached = manager.active_status();
        assert_eq!(status_cached.active_source, EngineSource::Bundled);
        {
            let guard = manager.inner.lock().unwrap();
            assert_eq!(guard.runtime.probe.bundled_probe_count.load(Ordering::SeqCst), 2);
        }

        // Explicit refresh re-probes cleanly.
        let refreshed = manager.refresh_status();
        assert_eq!(refreshed.active_source, EngineSource::Bundled);
        {
            let guard = manager.inner.lock().unwrap();
            assert_eq!(guard.runtime.probe.bundled_probe_count.load(Ordering::SeqCst), 4);
        }

        // Switching preference to SystemPath invalidates the cache and switches all callers immediately.
        manager.set_preference(EnginePreference::SystemPath);
        assert_eq!(manager.preference(), EnginePreference::SystemPath);

        let sys_adb = manager
            .prepare_adb(&["devices", "-l"])
            .expect("system adb spec should succeed");
        assert_eq!(sys_adb.program.as_path(), Path::new("/usr/local/bin/adb"));
        assert!(sys_adb.env_overrides.is_empty());
        assert_eq!(
            sys_adb.env_removals,
            vec!["ADB".to_string(), "SCRCPY_SERVER_PATH".to_string()]
        );

        let sys_scrcpy = manager
            .prepare_scrcpy(&["--serial=DEV001"])
            .expect("system scrcpy spec should succeed");
        assert_eq!(
            sys_scrcpy.program.as_path(),
            Path::new("/usr/local/bin/scrcpy")
        );
        assert!(sys_scrcpy.env_overrides.is_empty());
        assert_eq!(
            sys_scrcpy.env_removals,
            vec!["ADB".to_string(), "SCRCPY_SERVER_PATH".to_string()]
        );
        {
            let guard = manager.inner.lock().unwrap();
            assert_eq!(guard.runtime.probe.bundled_probe_count.load(Ordering::SeqCst), 4);
        }
    }

    fn make_temp_config_dir(label: &str) -> PathBuf {
        static COUNTER: AtomicUsize = AtomicUsize::new(0);
        let id = COUNTER.fetch_add(1, Ordering::SeqCst);
        let dir = std::env::temp_dir().join(format!(
            "mirandro-engine-settings-test-{}-{}-{}",
            std::process::id(),
            label,
            id
        ));
        let _ = std::fs::remove_dir_all(&dir);
        dir
    }

    #[test]
    fn engine_preference_persists_round_trip_in_temp_dir() {
        let dir = make_temp_config_dir("roundtrip");
        assert!(!dir.exists());

        super::save_engine_preference(&dir, EnginePreference::SystemPath)
            .expect("saving SystemPath preference should succeed");
        assert!(super::engine_settings_path(&dir).is_file());
        assert_eq!(
            super::load_engine_preference(&dir),
            EnginePreference::SystemPath
        );

        super::save_engine_preference(&dir, EnginePreference::Auto)
            .expect("saving Auto preference should succeed");
        assert_eq!(super::load_engine_preference(&dir), EnginePreference::Auto);

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn missing_engine_preference_file_falls_back_to_auto() {
        let dir = make_temp_config_dir("missing");
        assert_eq!(super::load_engine_preference(&dir), EnginePreference::Auto);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn corrupt_engine_preference_file_falls_back_to_auto() {
        let dir = make_temp_config_dir("corrupt");
        std::fs::create_dir_all(&dir).expect("should create temp test dir");
        std::fs::write(super::engine_settings_path(&dir), "{ not valid json !!!")
            .expect("should write corrupt settings file");

        assert_eq!(super::load_engine_preference(&dir), EnginePreference::Auto);

        let _ = std::fs::remove_dir_all(&dir);
    }
}

#[cfg(test)]
mod integrity_tests {
    use super::*;

    #[test]
    fn rejects_missing_and_invalid_server_before_launch() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR"));
        for path in [root.join("Cargo.toml"), root.join("Cargo.toml").join("scrcpy-server")] {
            let error = verify_server(&path).unwrap_err();
            assert_eq!(crate::diagnostics::classify(&error).code, "engine_blocked");
        }
    }
}
