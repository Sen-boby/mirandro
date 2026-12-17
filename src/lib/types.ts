export interface DependencyStatus {
  scrcpy_found: boolean;
  scrcpy_version: string | null;
  adb_found: boolean;
  adb_version: string | null;
  os: string;
}

export type EnginePreference = 'auto' | 'system_path';

export type EngineSource = 'bundled' | 'system_path' | 'unavailable';

export interface EngineStatus {
  preference: EnginePreference;
  activeSource: EngineSource;
  scrcpyAvailable: boolean;
  adbAvailable: boolean;
  scrcpyVersion: string | null;
  adbVersion: string | null;
  scrcpyPath: string | null;
  adbPath: string | null;
  fallbackReason: string | null;
  errorMessage: string | null;
}

export type DeviceTransport = 'usb' | 'wifi';

export interface AdbDevice {
  serial: string;
  state: string;
  model: string | null;
  transport: DeviceTransport;
}

export type TcpProbeStatus =
  | 'reachable'
  | 'refused'
  | 'unreachable'
  | 'timeout'
  | 'invalid_target';

export interface TcpProbeResult {
  host: string;
  port: number;
  reachable: boolean;
  status: TcpProbeStatus;
  latency_ms: number | null;
  message: string;
}

export interface AdbActionResult {
  success: boolean;
  message: string;
  target: string | null;
  probe: TcpProbeResult | null;
}

export type QualityPreset = 'saver' | 'balanced' | 'sharp' | 'custom';

export type MirrorMode = 'display' | 'camera_front' | 'camera_back';

export type CameraRotation = 0 | 90 | 180 | 270;

export interface DeviceBrightness {
  percent: number;
  raw: number;
  maxRaw: number;
  autoMode: boolean;
}

export interface CustomQualityConfig {
  max_size: number | null;
  video_bit_rate: string | null;
  max_fps: number | null;
}

export type SessionStatus = 'idle' | 'connecting' | 'live' | 'error';

export interface MirrorConfig {
  serial: string | null;
  wifi_host: string | null;
  wifi_port: number | null;
  quality: QualityPreset;
  custom_quality: CustomQualityConfig | null;
  mirror_mode: MirrorMode;
  turn_screen_off: boolean;
  stay_awake: boolean;
  audio_enabled: boolean;
  camera_audio: boolean;
  camera_rotation: CameraRotation;
  camera_flip: boolean;
  record_enabled: boolean;
  record_dir: string | null;
  record_path: string | null;
}

export type RecoveryAction = 'retry' | 'reset_connection' | 'setup_guide' | 'how_to_fix';

export interface FriendlyError {
  code: string;
  message: string;
  primary_action: RecoveryAction;
  secondary_action: RecoveryAction | null;
  can_copy_report: boolean;
}

export interface ResetResult {
  success: boolean;
  devices: AdbDevice[];
  error: FriendlyError | null;
}

export type SessionNotice = string;

export interface SessionSnapshot {
  friendly_error: FriendlyError | null;
  status: SessionStatus;
  target: string | null;
  preset: QualityPreset | null;
  pid: number | null;
  message: string | null;
  exit_code: number | null;
  recording_path: string | null;
  is_recording: boolean;
}

export interface BatteryTelemetry {
  level: number | null;
  charging: boolean;
  plugged: boolean;
  power_source: string | null;
  status: string | null;
  temperature_c: number | null;
}

export interface TelemetrySnapshot {
  target: string | null;
  active: boolean;
  is_wifi: boolean;
  battery: BatteryTelemetry | null;
  ping_ms: number | null;
  fps: number | null;
  updated_at_ms: number | null;
  error: string | null;
}

export type TabId = 'control' | 'apps' | 'files' | 'settings';

export type ThemePreference = 'system' | 'day' | 'night';

export type ResolvedTheme = 'day' | 'night';

export interface WifiNotice {
  tone: 'success' | 'warning' | 'error';
  text: string;
  meta?: string;
}

export interface LaunchAppResult {
  package_name: string;
  target: string;
  pid: number;
  message: string;
}

export type FileTransferAction = 'install_apk' | 'push_file';

export interface FileActionResult {
  bytes: number | null;
  action: FileTransferAction;
  success: boolean;
  source_path: string;
  destination: string | null;
  message: string;
}

export interface ScreenshotResult {
  path: string;
  bytes: number;
  message: string;
}

export interface ScreenshotNotice {
  tone: 'success' | 'error';
  text: string;
  path?: string;
}
