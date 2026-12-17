<script lang="ts">
  import { onMount, tick } from 'svelte';
  import { invoke } from '@tauri-apps/api/core';
  import { listen, type UnlistenFn } from '@tauri-apps/api/event';
  import HelpDialog from './lib/components/HelpDialog.svelte';
  import RecoveryBanner from './lib/components/RecoveryBanner.svelte';
  import TopBar from './lib/components/TopBar.svelte';
  import Icon from './lib/components/Icon.svelte';
  import TabNav from './lib/components/TabNav.svelte';
  import ControlTab from './lib/components/ControlTab.svelte';
  import AppsTab from './lib/components/AppsTab.svelte';
  import FilesTab from './lib/components/FilesTab.svelte';
  import SettingsTab from './lib/components/SettingsTab.svelte';
  import {
    applyResolvedTheme,
    getSystemPrefersDark,
    loadThemePreference,
    resolveTheme,
    saveThemePreference,
  } from './lib/theme';
  import type {
    AdbActionResult,
    AdbDevice,
    CameraRotation,
    CustomQualityConfig,
    DependencyStatus,
    DeviceBrightness,
    EnginePreference,
    EngineStatus,
    FriendlyError,
    RecoveryAction,
    ResetResult,
    SessionNotice,
    MirrorConfig,
    MirrorMode,
    QualityPreset,
    ScreenshotNotice,
    ScreenshotResult,
    SessionSnapshot,
    TabId,
    TcpProbeResult,
    TelemetrySnapshot,
    ThemePreference,
    WifiNotice,
  } from './lib/types';

  const SESSION_EVENT = 'mirandro://session-state';
  const TELEMETRY_EVENT = 'mirandro://telemetry';
  const LAST_WIFI_HOST_KEY = 'mirandro:last-wifi-host';

  function loadLastWifiHost(): string {
    try {
      if (typeof localStorage !== 'undefined') {
        return localStorage.getItem(LAST_WIFI_HOST_KEY)?.trim() ?? '';
      }
    } catch {
      // Ignore storage access errors.
    }
    return '';
  }

  function saveLastWifiHost(host: string) {
    try {
      if (typeof localStorage !== 'undefined' && host.trim()) {
        localStorage.setItem(LAST_WIFI_HOST_KEY, host.trim());
      }
    } catch {
      // Ignore storage access errors.
    }
  }

  // Theme (System / Day / Night)
  let themePreference = $state<ThemePreference>(loadThemePreference());
  let systemPrefersDark = $state<boolean>(getSystemPrefersDark());
  let resolvedTheme = $derived(resolveTheme(themePreference, systemPrefersDark));

  $effect(() => {
    void applyResolvedTheme(resolvedTheme, themePreference);
  });

  function handleSetThemePreference(preference: ThemePreference) {
    themePreference = preference;
    saveThemePreference(preference);
  }

  function handleCycleTheme() {
    handleSetThemePreference(resolvedTheme === 'day' ? 'night' : 'day');
  }

  // Navigation
  let activeTab = $state<TabId>('control');

  // Dependencies & Engine runtime status
  let deps = $state<DependencyStatus | null>(null);
  let depsLoading = $state(true);
  let depsError = $state<string | null>(null);
  let engineStatus = $state<EngineStatus | null>(null);
  let recheckingEngine = $state(false);
  let engineError = $state<string | null>(null);

  // ADB devices
  let devices = $state<AdbDevice[]>([]);
  let devicesLoading = $state(false);
  let devicesError = $state<string | null>(null);
  let selectedSerial = $state<string | null>(null);
  let refreshVersion = $state(0);

  // Wi-Fi setup
  let wifiHost = $state(loadLastWifiHost());
  let wifiPort = $state('5555');
  let wifiBusy = $state<'probe' | 'connect' | 'tcpip' | 'detect' | null>(null);
  let wifiNotice = $state<WifiNotice | null>(null);
  let lastAutoDetectedUsbSerial: string | null = null;

  // Mirror & Recording options
  let quality = $state<QualityPreset>('balanced');
  let customMaxSize = $state('1280');
  let customBitRate = $state('4M');
  let customMaxFps = $state('60');
  let mirrorMode = $state<MirrorMode>('display');
  let turnScreenOff = $state(false);
  let screenDimmed = $derived(turnScreenOff && mirrorMode === 'display');
  let stayAwake = $state(true);
  let audioEnabled = $state(true);
  let cameraAudio = $state(false);
  let cameraRotation = $state<CameraRotation>(0);
  let cameraFlip = $state(false);
  let orientationBusy = $state(false);
  let recordEnabled = $state(false);
  let defaultRecordDir = $state<string | null>(null);
  let customRecordDir = $state('');

  // Device screen brightness (Display mode when Turn screen off is OFF)
  let deviceBrightness = $state<DeviceBrightness | null>(null);
  let brightnessPercent = $state<number>(50);
  let brightnessLoading = $state(false);
  let brightnessUpdating = $state(false);
  let brightnessError = $state<string | null>(null);
  let brightnessDebounceTimer: ReturnType<typeof setTimeout> | null = null;
  let brightnessFetchSeq = 0;
  let brightnessWriteSeq = 0;

  // Quick screenshot feedback
  let defaultScreenshotsDir = $state<string | null>(null);
  let lastScreenshotPath = $state<string | null>(null);
  let screenshotBusy = $state(false);
  let screenshotNotice = $state<ScreenshotNotice | null>(null);
  let openingFolder = $state(false);
  let screenshotOpenError = $state<string | null>(null);
  let recordOpenError = $state<string | null>(null);

  // Session state
  let session = $state<SessionSnapshot>({
    status: 'idle',
    friendly_error: null,
    target: null,
    preset: null,
    pid: null,
    message: null,
    exit_code: null,
    recording_path: null,
    is_recording: false,
  });
  let sessionBusy = $state(false);
  let sessionActionError = $state<string | null>(null);

  let friendlyError = $state<FriendlyError | null>(null);
  let notice = $state<SessionNotice | null>(null);
  let help = $state<'setup_guide' | 'how_to_fix' | null>(null);
  let resetting = $state(false);
  let showSetup = $derived(!friendlyError && session.status !== 'live' && !devices.some(d => d.state === 'device'));

  function applySession(snapshot: SessionSnapshot) {
    session = snapshot;
    friendlyError = snapshot.friendly_error;
    sessionActionError = null;
    if (snapshot.status !== 'live' && snapshot.status !== 'connecting') notice = null;
  }

  function showActionError(err: unknown) {
    if (err && typeof err === 'object' && 'primary_action' in err && 'message' in err) {
      friendlyError = err as FriendlyError;
    } else {
      sessionActionError = formatError(err);
    }
  }

  // Live telemetry state
  let telemetry = $state<TelemetrySnapshot>({
    target: null,
    active: false,
    is_wifi: false,
    battery: null,
    ping_ms: null,
    fps: null,
    updated_at_ms: null,
    error: null,
  });

  let scrcpyAvailable = $derived(
    engineStatus ? engineStatus.scrcpyAvailable : Boolean(deps?.scrcpy_found)
  );
  let adbAvailable = $derived(
    engineStatus ? engineStatus.adbAvailable : Boolean(deps?.adb_found)
  );
  let depsReady = $derived(scrcpyAvailable && adbAvailable);
  let missingDeps = $derived(
    engineStatus !== null
      ? engineStatus.activeSource === 'unavailable' ||
          !engineStatus.scrcpyAvailable ||
          !engineStatus.adbAvailable
      : Boolean(deps && (!deps.scrcpy_found || !deps.adb_found))
  );

  let selectedDevice = $derived(
    selectedSerial ? devices.find((d) => d.serial === selectedSerial) ?? null : null
  );

  let readyUsbDevice = $derived.by(() => {
    if (selectedDevice && selectedDevice.transport === 'usb' && selectedDevice.state === 'device') {
      return selectedDevice;
    }
    return devices.find((d) => d.transport === 'usb' && d.state === 'device') ?? null;
  });

  let parsedWifiPort = $derived.by(() => {
    const raw = wifiPort.trim();
    if (!/^\d+$/.test(raw)) {
      return null;
    }
    const num = Number.parseInt(raw, 10);
    if (!Number.isInteger(num) || num < 1 || num > 65535) {
      return null;
    }
    return num;
  });

  let parsedCustomQuality = $derived.by((): {
    config: CustomQualityConfig | null;
    error: string | null;
  } => {
    if (quality !== 'custom') {
      return { config: null, error: null };
    }

    const sizeTrimmed = customMaxSize.trim();
    let maxSize: number | null = null;
    if (sizeTrimmed.length > 0) {
      if (!/^\d+$/.test(sizeTrimmed)) {
        return {
          config: null,
          error: 'Max resolution must be a number (0 for native, or 240 to 4320).',
        };
      }
      const parsed = Number.parseInt(sizeTrimmed, 10);
      if (parsed !== 0 && (parsed < 240 || parsed > 4320)) {
        return {
          config: null,
          error: 'Max resolution must be 0 (native) or between 240 and 4320.',
        };
      }
      maxSize = parsed;
    }

    const rateTrimmed = customBitRate.trim();
    let videoBitRate: string | null = null;
    if (rateTrimmed.length > 0) {
      if (!/^\d+[kKmM]?$/.test(rateTrimmed)) {
        return {
          config: null,
          error: 'Bitrate must be a positive number with optional K or M suffix (e.g. 4M, 8000K).',
        };
      }
      const numericPart = Number.parseInt(rateTrimmed.replace(/[kKmM]$/, ''), 10);
      if (!Number.isFinite(numericPart) || numericPart <= 0) {
        return { config: null, error: 'Video bitrate must be greater than zero.' };
      }
      videoBitRate = rateTrimmed.toUpperCase();
    }

    const fpsTrimmed = customMaxFps.trim();
    let maxFps: number | null = null;
    if (fpsTrimmed.length > 0) {
      if (!/^\d+$/.test(fpsTrimmed)) {
        return { config: null, error: 'Max FPS must be a whole number between 1 and 240.' };
      }
      const parsed = Number.parseInt(fpsTrimmed, 10);
      if (parsed < 1 || parsed > 240) {
        return { config: null, error: 'Max FPS must be between 1 and 240.' };
      }
      maxFps = parsed;
    }

    return {
      config: {
        max_size: maxSize,
        video_bit_rate: videoBitRate,
        max_fps: maxFps,
      },
      error: null,
    };
  });

  let isSessionActive = $derived(
    session.status === 'connecting' || session.status === 'live'
  );

  let hasDirectWifiTarget = $derived(
    wifiHost.trim().length > 0 && parsedWifiPort !== null
  );

  let canStartMirror = $derived(
    depsReady &&
      !isSessionActive &&
      !sessionBusy && !resetting &&
      parsedCustomQuality.error === null &&
      ((selectedDevice !== null && selectedDevice.state === 'device') ||
        (selectedDevice === null && hasDirectWifiTarget))
  );

  let hasReadyDevice = $derived(
    Boolean(adbAvailable && selectedDevice && selectedDevice.state === 'device')
  );
  let canTakeScreenshot = $derived(hasReadyDevice && !screenshotBusy);
  let recordArmed = $derived(hasReadyDevice && recordEnabled);

  let osName = $derived.by(() => {
    switch (deps?.os) {
      case 'macos':
        return 'macOS';
      case 'windows':
        return 'Windows';
      case 'linux':
        return 'Linux';
      default:
        return deps?.os ? deps.os : 'Detecting...';
    }
  });

  let currentInstallHint = $derived.by(() => {
    switch (deps?.os) {
      case 'macos':
        return 'brew install scrcpy';
      case 'windows':
        return 'winget install Genymobile.scrcpy';
      case 'linux':
        return 'sudo apt install scrcpy adb';
      default:
        return 'Install scrcpy and Android Platform Tools (adb) and add them to PATH.';
    }
  });

  function formatError(err: unknown): string {
    if (err instanceof Error && err.message) {
      return err.message;
    }
    return String(err);
  }

  // Sync telemetry polling target whenever selected ready device changes.
  $effect(() => {
    const readySerial =
      selectedDevice && selectedDevice.state === 'device' ? selectedDevice.serial : null;
    const adbReady = adbAvailable;

    if (!adbReady) {
      return;
    }

    void invoke<TelemetrySnapshot>('set_telemetry_target', {
      serial: readySerial,
      wifiHost: null,
      wifiPort: null,
    })
      .then((snap) => {
        telemetry = snap;
      })
      .catch(() => {
        // Ignore when running outside Tauri webview.
      });
  });

  // Silently auto-detect Wi-Fi IP in the background when a USB device is active and IP is empty.
  $effect(() => {
    const usb = readyUsbDevice;
    const adbReady = adbAvailable;
    const currentHost = wifiHost.trim();

    if (!adbReady || !usb) {
      lastAutoDetectedUsbSerial = null;
      return;
    }
    if (currentHost.length > 0 || lastAutoDetectedUsbSerial === usb.serial) {
      return;
    }

    const targetSerial = usb.serial;
    lastAutoDetectedUsbSerial = targetSerial;

    void invoke<string | null>('detect_device_wifi_ip', { serial: targetSerial })
      .then((detectedIp) => {
        if (detectedIp && wifiHost.trim() === '' && readyUsbDevice?.serial === targetSerial) {
          wifiHost = detectedIp;
        }
      })
      .catch(() => {
        // Silent background detection; ignore errors.
      });
  });

  // Fetch current device brightness when a ready device is selected.
  $effect(() => {
    const readySerial =
      adbAvailable && selectedDevice && selectedDevice.state === 'device'
        ? selectedDevice.serial
        : null;

    if (brightnessDebounceTimer !== null) {
      clearTimeout(brightnessDebounceTimer);
      brightnessDebounceTimer = null;
    }

    const seq = ++brightnessFetchSeq;
    brightnessWriteSeq += 1;
    brightnessUpdating = false;

    if (!readySerial) {
      deviceBrightness = null;
      brightnessLoading = false;
      brightnessError = null;
      return;
    }

    brightnessLoading = true;
    brightnessError = null;

    void invoke<DeviceBrightness>('get_device_brightness', { serial: readySerial })
      .then((result) => {
        if (seq !== brightnessFetchSeq) {
          return;
        }
        deviceBrightness = result;
        brightnessPercent = result.percent;
        brightnessError = null;
      })
      .catch(() => {
        if (seq !== brightnessFetchSeq) {
          return;
        }
        deviceBrightness = null;
        brightnessError = 'Brightness control is unavailable on this device.';
      })
      .finally(() => {
        if (seq === brightnessFetchSeq) {
          brightnessLoading = false;
        }
      });
  });

  function syncDepsFromEngineStatus(status: EngineStatus) {
    deps = {
      scrcpy_found: status.scrcpyAvailable,
      scrcpy_version: status.scrcpyVersion,
      adb_found: status.adbAvailable,
      adb_version: status.adbVersion,
      os: deps?.os ?? '',
    };
  }

  async function refreshDependencies() {
    depsLoading = true;
    depsError = null;
    try {
      deps = await invoke<DependencyStatus>('check_dependencies');
    } catch (err) {
      depsError = formatError(err) || 'Unable to verify external tools.';
    } finally {
      depsLoading = false;
    }
  }

  async function loadEngineStatus() {
    recheckingEngine = true;
    engineError = null;
    try {
      const status = await invoke<EngineStatus>('get_engine_status');
      engineStatus = status;
      syncDepsFromEngineStatus(status);
    } catch (err) {
      engineError = formatError(err) || 'Unable to read engine status.';
    } finally {
      recheckingEngine = false;
    }
  }

  async function handleSetEnginePreference(preference: EnginePreference) {
    if (recheckingEngine || engineStatus?.preference === preference) {
      return;
    }

    recheckingEngine = true;
    engineError = null;
    depsError = null;
    try {
      const status = await invoke<EngineStatus>('set_engine_preference', { preference });
      engineStatus = status;
      syncDepsFromEngineStatus(status);
      if (status.adbAvailable) {
        await refreshDevices();
      }
    } catch (err) {
      engineError = formatError(err) || 'Unable to update engine preference.';
    } finally {
      recheckingEngine = false;
    }
  }

  async function handleRecheckEngine() {
    if (recheckingEngine) {
      return;
    }

    recheckingEngine = true;
    depsLoading = true;
    engineError = null;
    depsError = null;
    try {
      const status = await invoke<EngineStatus>('recheck_engine_status');
      engineStatus = status;
      syncDepsFromEngineStatus(status);
      if (status.adbAvailable) {
        await refreshDevices();
      }
    } catch (err) {
      const msg = formatError(err) || 'Unable to recheck engine status.';
      engineError = msg;
      depsError = msg;
    } finally {
      recheckingEngine = false;
      depsLoading = false;
    }
  }

  function applyDevices(list: AdbDevice[], preferredSerial?: string | null) {
    devices = list;
    refreshVersion += 1;

    if (isSessionActive && session.target) {
      selectedSerial = list.find((d) => d.serial === session.target)?.serial ?? null;
    } else if (preferredSerial && list.some((d) => d.serial === preferredSerial)) {
      selectedSerial = preferredSerial;
    } else if (selectedSerial && list.some((d) => d.serial === selectedSerial && d.state === 'device')) {
      // Keep the current phone while it is ready.
    } else {
      const firstReady = list.find((d) => d.state === 'device');
      selectedSerial = firstReady?.serial ?? list[0]?.serial ?? null;
    }
    if (list.some(d => d.state === 'device') &&
        (friendlyError?.code === 'no_device' || friendlyError?.code === 'unauthorized')) {
      friendlyError = null;
    }
  }

  let scanId = 0;
  async function refreshDevices(preferredSerial?: string | null) {
    if (resetting) return;
    const id = ++scanId;
    devicesLoading = true;
    devicesError = null;
    try {
      const list = await invoke<AdbDevice[]>('list_devices');
      if (id === scanId) applyDevices(list, preferredSerial);
    } catch (err) {
      if (id === scanId) devicesError = formatError(err);
    } finally {
      if (id === scanId) devicesLoading = false;
    }
  }

  async function resetConnection() {
    if (resetting) return;
    resetting = true;
    ++scanId;
    devicesLoading = false;
    devicesError = null;
    sessionActionError = null;
    try {
      const result = await invoke<ResetResult>('reset_adb_connection');
      applyDevices(result.devices);
      friendlyError = result.error;
      if (!result.success && !result.error) sessionActionError = 'Could not reset the connection.';
    } catch (err) {
      showActionError(err);
    } finally {
      resetting = false;
    }
  }

  function recover(action: RecoveryAction) {
    if (action === 'retry') void refreshDevices();
    else if (action === 'reset_connection') void resetConnection();
    else help = action;
  }

  async function handleProbeTcp() {
    const host = wifiHost.trim();
    if (!host) {
      wifiNotice = { tone: 'warning', text: 'Enter a Wi-Fi host or IP address first.' };
      return;
    }
    if (parsedWifiPort === null) {
      wifiNotice = { tone: 'warning', text: 'Port must be a number between 1 and 65535.' };
      return;
    }

    wifiBusy = 'probe';
    wifiNotice = null;
    try {
      const result = await invoke<TcpProbeResult>('probe_tcp', {
        host,
        port: parsedWifiPort,
      });
      wifiNotice = {
        tone: result.reachable
          ? 'success'
          : result.status === 'refused' || result.status === 'timeout'
            ? 'warning'
            : 'error',
        text: result.reachable ? 'Phone reachable' : 'Phone unreachable',
        meta: result.latency_ms !== null ? `${result.latency_ms} ms` : undefined,
      };
    } catch {
      wifiNotice = { tone: 'error', text: 'Check the phone connection and try again.' };
    } finally {
      wifiBusy = null;
    }
  }

  async function handleConnectWifi() {
    const host = wifiHost.trim();
    if (!host) {
      wifiNotice = { tone: 'warning', text: 'Enter a Wi-Fi host or IP address first.' };
      return;
    }
    if (parsedWifiPort === null) {
      wifiNotice = { tone: 'warning', text: 'Port must be a number between 1 and 65535.' };
      return;
    }

    wifiBusy = 'connect';
    wifiNotice = null;
    try {
      const result = await invoke<AdbActionResult>('connect_wifi', {
        host,
        port: parsedWifiPort,
      });
      const latency =
        result.probe?.latency_ms !== null && result.probe?.latency_ms !== undefined
          ? `${result.probe.latency_ms} ms`
          : undefined;

      wifiNotice = {
        tone: result.success
          ? 'success'
          : result.probe?.status === 'refused' || result.probe?.status === 'timeout'
            ? 'warning'
            : 'error',
        text: result.success ? 'Wi-Fi connected' : 'Could not connect. Check the IP and port.',
        meta: latency,
      };

      if (result.success) {
        saveLastWifiHost(host);
        await refreshDevices(result.target);
      }
    } catch {
      wifiNotice = { tone: 'error', text: 'Check the phone connection and try again.' };
    } finally {
      wifiBusy = null;
    }
  }

  async function handleEnableTcpip() {
    const usb = readyUsbDevice;
    if (!usb) {
      wifiNotice = {
        tone: 'warning',
        text: 'Connect a phone by USB first.',
      };
      return;
    }
    if (parsedWifiPort === null) {
      wifiNotice = { tone: 'warning', text: 'Port must be a number between 1 and 65535.' };
      return;
    }

    wifiBusy = 'tcpip';
    wifiNotice = null;
    try {
      const result = await invoke<AdbActionResult>('enable_tcpip', {
        serial: usb.serial,
        port: parsedWifiPort,
      });
      if (result.success) {
        let detectedIp: string | null = null;
        try {
          detectedIp = await invoke<string | null>('detect_device_wifi_ip', {
            serial: usb.serial,
          });
        } catch {
          detectedIp = null;
        }

        if (detectedIp) {
          wifiHost = detectedIp;
          wifiNotice = {
            tone: 'success',
            text: 'Wi-Fi enabled. Unplug USB and select Connect Wi-Fi.',
          };
        } else {
          wifiNotice = {
            tone: 'success',
            text: 'Wi-Fi enabled. Check the phone IP before connecting.',
          };
        }
        await refreshDevices();
      } else {
        wifiNotice = {
          tone: 'error',
          text: 'Could not enable Wi-Fi.',
        };
      }
    } catch {
      wifiNotice = { tone: 'error', text: 'Check the phone connection and try again.' };
    } finally {
      wifiBusy = null;
    }
  }

  async function handleDetectWifiIp() {
    const usb = readyUsbDevice;
    if (!usb) {
      wifiNotice = {
        tone: 'warning',
        text: 'Connect a phone by USB first.',
      };
      return;
    }

    wifiBusy = 'detect';
    wifiNotice = null;
    try {
      const detectedIp = await invoke<string | null>('detect_device_wifi_ip', {
        serial: usb.serial,
      });
      if (detectedIp) {
        wifiHost = detectedIp;
        wifiNotice = {
          tone: 'success',
          text: 'Phone IP detected.',
        };
      } else {
        wifiNotice = {
          tone: 'warning',
          text: 'Could not detect a Wi-Fi IP on the USB device. Ensure Wi-Fi is connected on the phone.',
        };
      }
    } catch {
      wifiNotice = { tone: 'error', text: 'Check the phone connection and try again.' };
    } finally {
      wifiBusy = null;
    }
  }

  function buildMirrorConfig(): MirrorConfig {
    const customDirTrimmed = customRecordDir.trim();
    return {
      serial: selectedDevice ? selectedDevice.serial : null,
      wifi_host: selectedDevice ? null : wifiHost.trim() || null,
      wifi_port: selectedDevice ? null : parsedWifiPort,
      quality,
      custom_quality: quality === 'custom' ? parsedCustomQuality.config : null,
      mirror_mode: mirrorMode,
      turn_screen_off: turnScreenOff,
      stay_awake: stayAwake,
      audio_enabled: audioEnabled,
      camera_audio: cameraAudio,
      camera_rotation: cameraRotation,
      camera_flip: cameraFlip,
      record_enabled: recordArmed,
      record_dir: customDirTrimmed.length > 0 ? customDirTrimmed : null,
      record_path: null,
    };
  }

  async function handleTakeScreenshot() {
    if (!canTakeScreenshot || !selectedDevice) {
      return;
    }

    screenshotBusy = true;
    screenshotNotice = null;
    screenshotOpenError = null;
    try {
      const result = await invoke<ScreenshotResult>('take_screenshot', {
        saveDir: customRecordDir || null,
        serial: selectedDevice.serial,
      });
      lastScreenshotPath = result.path;
      const kb = Math.max(1, Math.round(result.bytes / 1024));
      screenshotNotice = {
        tone: 'success',
        text: `${result.message} (${kb} KB)`,
        path: result.path,
      };
    } catch (err) {
      screenshotNotice = {
        tone: 'error',
        text: formatError(err),
      };
    } finally {
      screenshotBusy = false;
    }
  }

  async function handleRevealInFileManager(
    targetPath: string,
    scope: 'screenshot' | 'recording'
  ) {
    const trimmed = targetPath.trim();
    if (!trimmed || openingFolder) {
      return;
    }

    openingFolder = true;
    if (scope === 'screenshot') {
      screenshotOpenError = null;
    } else {
      recordOpenError = null;
    }

    try {
      await invoke('reveal_in_file_manager', { targetPath: trimmed });
    } catch (err) {
      const msg = formatError(err);
      if (scope === 'screenshot') {
        screenshotOpenError = msg;
      } else {
        recordOpenError = msg;
      }
    } finally {
      openingFolder = false;
    }
  }

  async function handleStartMirror() {
    sessionActionError = null;
    if (!canStartMirror) {
      return;
    }

    const config = buildMirrorConfig();

    sessionBusy = true;
    try {
      const snapshot = await invoke<SessionSnapshot>('start_mirror', { config });
      applySession(snapshot);
    } catch (err) {
      showActionError(err);
    } finally {
      sessionBusy = false;
    }
  }

  async function handleStopMirror() {
    sessionActionError = null;
    sessionBusy = true;
    try {
      const snapshot = await invoke<SessionSnapshot>('stop_mirror');
      applySession(snapshot);
    } catch (err) {
      showActionError(err);
    } finally {
      sessionBusy = false;
    }
  }

  async function restartActiveCameraSessionIfNeeded() {
    if (!isSessionActive || mirrorMode === 'display') {
      return;
    }
    if (orientationBusy || sessionBusy) {
      return;
    }

    orientationBusy = true;
    sessionBusy = true;
    sessionActionError = null;
    try {
      await invoke<SessionSnapshot>('stop_mirror');
      const config = buildMirrorConfig();
      const snapshot = await invoke<SessionSnapshot>('start_mirror', { config });
      applySession(snapshot);
    } catch (err) {
      showActionError(err);
    } finally {
      sessionBusy = false;
      orientationBusy = false;
    }
  }

  function handleSelectCameraRotation(rotation: CameraRotation) {
    if (orientationBusy || (isSessionActive && sessionBusy) || cameraRotation === rotation) {
      return;
    }
    cameraRotation = rotation;
    void restartActiveCameraSessionIfNeeded();
  }

  function handleToggleCameraFlip() {
    if (orientationBusy || (isSessionActive && sessionBusy)) {
      return;
    }
    cameraFlip = !cameraFlip;
    void restartActiveCameraSessionIfNeeded();
  }

  function clearBrightnessDebounce() {
    if (brightnessDebounceTimer !== null) {
      clearTimeout(brightnessDebounceTimer);
      brightnessDebounceTimer = null;
    }
  }

  function handleChangeBrightness(nextPercent: number) {
    if (!Number.isFinite(nextPercent)) {
      return;
    }
    const clamped = Math.max(0, Math.min(100, Math.round(nextPercent)));
    brightnessPercent = clamped;

    if (!hasReadyDevice || !selectedDevice || screenDimmed) {
      return;
    }

    clearBrightnessDebounce();
    brightnessError = null;

    const targetSerial = selectedDevice.serial;
    const knownMaxRaw = deviceBrightness?.maxRaw ?? null;
    const writeSeq = ++brightnessWriteSeq;

    brightnessDebounceTimer = setTimeout(() => {
      brightnessDebounceTimer = null;
      brightnessUpdating = true;

      void invoke<DeviceBrightness>('set_device_brightness', {
        serial: targetSerial,
        percent: clamped,
        maxRaw: knownMaxRaw,
      })
        .then((updated) => {
          if (writeSeq !== brightnessWriteSeq || selectedDevice?.serial !== targetSerial) {
            return;
          }
          deviceBrightness = updated;
          brightnessPercent = updated.percent;
          brightnessError = null;
        })
        .catch(() => {
          if (writeSeq !== brightnessWriteSeq || selectedDevice?.serial !== targetSerial) {
            return;
          }
          brightnessError = 'Unable to update brightness on this device.';
        })
        .finally(() => {
          if (writeSeq === brightnessWriteSeq) {
            brightnessUpdating = false;
          }
        });
    }, 180);
  }

  async function handleSetBrightnessAuto() {
    if (!hasReadyDevice || !selectedDevice || screenDimmed || brightnessUpdating) {
      return;
    }

    clearBrightnessDebounce();
    const targetSerial = selectedDevice.serial;
    const writeSeq = ++brightnessWriteSeq;
    brightnessUpdating = true;
    brightnessError = null;

    try {
      const updated = await invoke<DeviceBrightness>('set_device_brightness_auto', {
        serial: targetSerial,
      });
      if (writeSeq === brightnessWriteSeq && selectedDevice?.serial === targetSerial) {
        deviceBrightness = updated;
        brightnessPercent = updated.percent;
      }
    } catch {
      if (writeSeq === brightnessWriteSeq && selectedDevice?.serial === targetSerial) {
        brightnessError = 'Unable to restore adaptive brightness on this device.';
      }
    } finally {
      if (writeSeq === brightnessWriteSeq) {
        brightnessUpdating = false;
      }
    }
  }

  async function refreshAll() {
    await refreshDependencies();
    await loadEngineStatus();
    if (engineStatus?.adbAvailable ?? deps?.adb_found) {
      await refreshDevices();
    }
  }

  onMount(() => {
    let unlistenNotice: UnlistenFn | null = null;
    let unlistenSession: UnlistenFn | null = null;
    let unlistenTelemetry: UnlistenFn | null = null;
    let disposed = false;

    const mediaQuery =
      typeof window !== 'undefined' && typeof window.matchMedia === 'function'
        ? window.matchMedia('(prefers-color-scheme: dark)')
        : null;

    const handleColorSchemeChange = (event: MediaQueryListEvent) => {
      systemPrefersDark = event.matches;
    };

    if (mediaQuery) {
      systemPrefersDark = mediaQuery.matches;
      mediaQuery.addEventListener('change', handleColorSchemeChange);
    }

    void listen<SessionNotice>('mirandro://session-notice', (event) => {
      notice = event.payload;
    }).then(stop => {
      if (disposed) stop();
      else unlistenNotice = stop;
    }).catch(() => { /* Preview outside Tauri. */ });

    void (async () => {
      try {
        const stopSession = await listen<SessionSnapshot>(SESSION_EVENT, (event) => {
          applySession(event.payload);
        });
        if (disposed) {
          stopSession();
        } else {
          unlistenSession = stopSession;
        }
      } catch {
        // Ignore when running preview outside Tauri webview.
      }

      try {
        const stopTelemetry = await listen<TelemetrySnapshot>(TELEMETRY_EVENT, (event) => {
          telemetry = event.payload;
        });
        if (disposed) {
          stopTelemetry();
        } else {
          unlistenTelemetry = stopTelemetry;
        }
      } catch {
        // Ignore when running preview outside Tauri webview.
      }

      try {
        applySession(await invoke<SessionSnapshot>('get_session_status'));
      } catch {
        // Handled by dependency error state if backend is unavailable.
      }

      try {
        telemetry = await invoke<TelemetrySnapshot>('get_telemetry');
      } catch {
        // Ignore outside Tauri runtime.
      }

      try {
        defaultRecordDir = await invoke<string>('get_default_recordings_dir');
      } catch {
        // Ignore outside Tauri runtime.
      }

      try {
        defaultScreenshotsDir = await invoke<string>('get_default_screenshots_dir');
      } catch {
        // Ignore outside Tauri runtime.
      }

      await refreshAll();
    })();

    return () => {
      disposed = true;
      clearBrightnessDebounce();
      mediaQuery?.removeEventListener('change', handleColorSchemeChange);
      unlistenNotice?.();
      unlistenSession?.();
      unlistenTelemetry?.();
    };
  });

  let locked = $derived(isSessionActive || sessionBusy);
  let recording = $derived(session.is_recording && session.status === 'live');
  let elapsed = $state(0);
  $effect(() => {
    if (!recording) return;
    const start = performance.now();
    elapsed = 0;
    const timer = setInterval(() => {
      elapsed = Math.floor((performance.now() - start) / 1000);
    }, 1000);
    return () => clearInterval(timer);
  });

  let canvas = $state<HTMLElement>();
  $effect(() => {
    // Files stays mounted to preserve transfers, so reset the shared scroll position here.
    void activeTab;
    void friendlyError;
    void notice;
    if (canvas) canvas.scrollTop = 0;
  });

  async function openWirelessSetup() {
    activeTab = 'settings';
    await tick();
    document.getElementById('wifi-host-input')?.focus();
  }
</script>

<div class="workspace">
  <TopBar
    {devices}
    {selectedDevice}
    devicesLoading={devicesLoading || resetting}
    {locked}
    liveTarget={session.status === 'live' ? session.target : null}
    {telemetry}
    {resolvedTheme}
    onSelectSerial={(serial) => selectedSerial = serial}
    onRefreshDevices={() => adbAvailable ? refreshDevices() : refreshAll()}
    onConnect={openWirelessSetup}
    onCycleTheme={handleCycleTheme}
  />

  <TabNav {activeTab} {missingDeps} onSelectTab={(tab) => activeTab = tab} />

  <main bind:this={canvas}>
    {#if friendlyError}
      {#key friendlyError}
        <RecoveryBanner error={friendlyError} {resetting} scanning={devicesLoading}
          onAction={recover} buildConfig={buildMirrorConfig} />
      {/key}
    {/if}
    {#if notice}
      <div class="ui-card mb-3 flex items-center justify-between gap-3 p-3">
        <span role="status">{notice}</span>
        <button class="pill" onclick={() => notice = null}>Dismiss</button>
      </div>
    {/if}
    <FilesTab active={activeTab === 'files'} {selectedDevice} adbFound={adbAvailable} />
    {#if activeTab === 'control'}
      {#if showSetup}
        <section class="ui-card setup" aria-label="Connect a phone">
          <span><Icon name="cable" />1. Plug USB data cable</span>
          <span><Icon name="debug" />2. Turn on USB Debugging</span>
          <span><Icon name="check" />3. Tap Allow on phone</span>
          <button class="pill" onclick={() => help = 'setup_guide'}>Still not detected on Windows?</button>
        </section>
      {/if}
      <ControlTab
        {locked}
        {quality}
        {customMaxSize}
        {customBitRate}
        {customMaxFps}
        customValidationError={parsedCustomQuality.error}
        {mirrorMode}
        turnScreenOff={screenDimmed}
        {stayAwake}
        {audioEnabled}
        {cameraAudio}
        {cameraRotation}
        {cameraFlip}
        {orientationBusy}
        {hasReadyDevice}
        {deviceBrightness}
        {brightnessPercent}
        {brightnessLoading}
        {brightnessUpdating}
        {brightnessError}
        {sessionBusy}
        onSelectQuality={(preset) => {
          quality = preset;
        }}
        onSelectMirrorMode={(mode) => {
          mirrorMode = mode;
        }}
        onChangeCustomMaxSize={(val) => {
          customMaxSize = val;
        }}
        onChangeCustomBitRate={(val) => {
          customBitRate = val;
        }}
        onChangeCustomMaxFps={(val) => {
          customMaxFps = val;
        }}
        onToggleTurnScreenOff={() => {
          turnScreenOff = !turnScreenOff;
          if (turnScreenOff && brightnessDebounceTimer !== null) {
            clearBrightnessDebounce();
            brightnessUpdating = false;
            if (deviceBrightness) brightnessPercent = deviceBrightness.percent;
          }
        }}
        onToggleStayAwake={() => {
          stayAwake = !stayAwake;
        }}
        onToggleAudio={() => {
          audioEnabled = !audioEnabled;
        }}
        onToggleCameraAudio={() => {
          cameraAudio = !cameraAudio;
        }}
        onSelectCameraRotation={handleSelectCameraRotation}
        onToggleCameraFlip={handleToggleCameraFlip}
        onChangeBrightness={handleChangeBrightness}
        onSetBrightnessAuto={handleSetBrightnessAuto}
      />
    {:else if activeTab === 'apps'}
      <AppsTab
        {refreshVersion}
        {selectedDevice}
        adbFound={adbAvailable}
        scrcpyFound={scrcpyAvailable}
        buildLaunchConfig={buildMirrorConfig}
      />
    {:else if activeTab === 'settings'}
      <SettingsTab
        {resetting}
        onResetConnection={resetConnection}
        {deps}
        {depsLoading}
        {depsError}
        {missingDeps}
        {engineStatus}
        {recheckingEngine}
        {engineError}
        installHint={currentInstallHint}
        {osName}
        {themePreference}
        {wifiHost}
        {wifiPort}
        {parsedWifiPort}
        {wifiBusy}
        {wifiNotice}
        {readyUsbDevice}
        {defaultScreenshotsDir}
        {defaultRecordDir}
        {customRecordDir}
        isSessionActive={locked || screenshotBusy}
        {openingFolder}
        {recordOpenError}
        onSetThemePreference={handleSetThemePreference}
        onChangeWifiHost={(val) => {
          wifiHost = val;
          wifiNotice = null;
        }}
        onChangeWifiPort={(val) => {
          wifiPort = val;
          wifiNotice = null;
        }}
        onProbeTcp={handleProbeTcp}
        onConnectWifi={handleConnectWifi}
        onEnableTcpip={handleEnableTcpip}
        onDetectWifiIp={handleDetectWifiIp}
        onChangeCustomRecordDir={(val) => {
          customRecordDir = val;
          recordOpenError = null;
        }}
        onResetRecordDir={() => {
          customRecordDir = '';
          recordOpenError = null;
        }}
        onOpenRecordFolder={(path) => handleRevealInFileManager(path, 'recording')}
        onSetEnginePreference={handleSetEnginePreference}
        onRecheckEngine={handleRecheckEngine}
      />
    {/if}
  </main>

  <footer class="ui-card">
    {#if sessionActionError || (session.status === 'error' && !session.friendly_error && !friendlyError)}
      <p role="alert">{sessionActionError || session.message || 'Mirror stopped unexpectedly'}</p>
    {:else if missingDeps || depsError || engineError}
      <p role="alert">Engine unavailable. Check Settings.</p>
    {:else if devicesError}
      <p role="alert">Could not load phones. Try again.</p>
    {/if}
    {#if screenshotNotice}
      <div class="capture" role="status">
        {#if screenshotNotice.tone === 'success' && lastScreenshotPath}
          <button class="underline" disabled={openingFolder}
            onclick={() => lastScreenshotPath && handleRevealInFileManager(lastScreenshotPath, 'screenshot')}>
            Show saved image
          </button>
        {:else}
          <span class="text-danger">{screenshotNotice.text}</span>
        {/if}
        {#if screenshotOpenError}<span class="text-danger">{screenshotOpenError}</span>{/if}
        <button onclick={() => screenshotNotice = null}>Dismiss</button>
      </div>
    {/if}
    <div class="actions">
      <button class="pill" disabled={!canTakeScreenshot} onclick={handleTakeScreenshot}>
        <Icon name="shot" />{screenshotBusy ? 'Saving…' : 'Screenshot'}
      </button>
      <button class="pill" class:recording aria-pressed={locked ? session.is_recording : recordArmed}
        disabled={locked || !hasReadyDevice} title="Record when mirroring starts"
        onclick={() => recordEnabled = !recordEnabled}>
        <Icon name="record" />
        {#if recording}
          Recording {String(Math.floor(elapsed / 60)).padStart(2, '0')}:{String(elapsed % 60).padStart(2, '0')}
        {:else}
          Record
        {/if}
      </button>
      <button class="primary" class:stop={isSessionActive}
        disabled={isSessionActive ? sessionBusy : !canStartMirror}
        onclick={isSessionActive ? handleStopMirror : handleStartMirror}>
        <Icon name={isSessionActive ? 'stop' : 'start'} />
        {isSessionActive ? 'Stop Mirror' : 'Start Mirror'}
      </button>
    </div>
  </footer>
</div>
"
{#if help}
  <HelpDialog mode={help} onClose={() => help = null} />
{/if}
