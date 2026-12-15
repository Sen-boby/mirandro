export interface DependencyStatus {
  scrcpy_found: boolean;
  scrcpy_version: string | null;
  adb_found: boolean;
  adb_version: string | null;
  os: string;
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

export type QualityPreset = 'saver' | 'balanced' | 'sharp';

export type SessionStatus = 'idle' | 'connecting' | 'live' | 'error';

export interface MirrorConfig {
  serial: string | null;
  wifi_host: string | null;
  wifi_port: number | null;
  quality: QualityPreset;
  turn_screen_off: boolean;
  stay_awake: boolean;
  audio_enabled: boolean;
  record_path: string | null;
}

export interface SessionSnapshot {
  status: SessionStatus;
  target: string | null;
  preset: QualityPreset | null;
  pid: number | null;
  message: string | null;
  exit_code: number | null;
}
