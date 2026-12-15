<script lang="ts">
  import { onMount } from 'svelte';
  import { invoke } from '@tauri-apps/api/core';
  import { listen, type UnlistenFn } from '@tauri-apps/api/event';
  import TopBar from './lib/components/TopBar.svelte';
  import TelemetryStrip from './lib/components/TelemetryStrip.svelte';
  import TabNav from './lib/components/TabNav.svelte';
  import ControlTab from './lib/components/ControlTab.svelte';
  import AdvancedTab from './lib/components/AdvancedTab.svelte';
  import PlaceholderTab from './lib/components/PlaceholderTab.svelte';
  import type {
    AdbActionResult,
    AdbDevice,
    CustomQualityConfig,
    DependencyStatus,
    MirrorConfig,
    QualityPreset,
    SessionSnapshot,
    TabId,
    TcpProbeResult,
    TelemetrySnapshot,
    WifiNotice,
  } from './lib/types';

  const SESSION_EVENT = 'mirandro://session-state';
  const TELEMETRY_EVENT = 'mirandro://telemetry';

  // Navigation
  let activeTab = $state<TabId>('control');

  // Dependencies
  let deps = $state<DependencyStatus | null>(null);
  let depsLoading = $state(true);
  let depsError = $state<string | null>(null);

  // ADB devices
  let devices = $state<AdbDevice[]>([]);
  let devicesLoading = $state(false);
  let devicesError = $state<string | null>(null);
  let selectedSerial = $state<string | null>(null);
  let lastRefreshedAt = $state<string | null>(null);

  // Wi-Fi setup
  let wifiHost = $state('');
  let wifiPort = $state('5555');
  let wifiBusy = $state<'probe' | 'connect' | 'tcpip' | null>(null);
  let wifiNotice = $state<WifiNotice | null>(null);

  // Mirror & Recording options
  let quality = $state<QualityPreset>('balanced');
  let customMaxSize = $state('1280');
  let customBitRate = $state('4M');
  let customMaxFps = $state('60');
  let turnScreenOff = $state(false);
  let stayAwake = $state(true);
  let audioEnabled = $state(true);
  let recordEnabled = $state(false);
  let defaultRecordDir = $state<string | null>(null);
  let customRecordDir = $state('');

  // Session state
  let session = $state<SessionSnapshot>({
    status: 'idle',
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

  let depsReady = $derived(Boolean(deps?.scrcpy_found && deps?.adb_found));
  let missingDeps = $derived(Boolean(deps && (!deps.scrcpy_found || !deps.adb_found)));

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
        return { config: null, error: 'Max resolution must be a number (0 for native, or 240–4320).' };
      }
      const parsed = Number.parseInt(sizeTrimmed, 10);
      if (parsed !== 0 && (parsed < 240 || parsed > 4320)) {
        return { config: null, error: 'Max resolution must be 0 (native) or between 240 and 4320.' };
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

  let effectiveTargetLabel = $derived.by(() => {
    if (selectedDevice) {
      return selectedDevice.model
        ? `${selectedDevice.model} (${selectedDevice.serial})`
        : selectedDevice.serial;
    }
    if (hasDirectWifiTarget && parsedWifiPort !== null) {
      const host = wifiHost.trim();
      return host.includes(':') && !host.startsWith('[')
        ? `[${host}]:${parsedWifiPort}`
        : `${host}:${parsedWifiPort}`;
    }
    return null;
  });

  let effectiveRecordDir = $derived.by(() => {
    const custom = customRecordDir.trim();
    return custom.length > 0 ? custom : defaultRecordDir;
  });

  let canStartMirror = $derived(
    depsReady &&
      !isSessionActive &&
      !sessionBusy &&
      parsedCustomQuality.error === null &&
      ((selectedDevice !== null && selectedDevice.state === 'device') ||
        (selectedDevice === null && hasDirectWifiTarget))
  );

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

  function nowTimeLabel(): string {
    return new Date().toLocaleTimeString([], {
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
    });
  }

  // Sync telemetry polling target whenever selected ready device changes.
  $effect(() => {
    const readySerial =
      selectedDevice && selectedDevice.state === 'device' ? selectedDevice.serial : null;
    const adbReady = Boolean(deps?.adb_found);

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

  async function refreshDevices(preferredSerial?: string | null) {
    devicesLoading = true;
    devicesError = null;
    try {
      const list = await invoke<AdbDevice[]>('list_devices');
      devices = list;
      lastRefreshedAt = nowTimeLabel();

      if (preferredSerial && list.some((d) => d.serial === preferredSerial)) {
        selectedSerial = preferredSerial;
      } else if (selectedSerial && list.some((d) => d.serial === selectedSerial)) {
        // Keep current selection when still present.
      } else {
        const firstReady = list.find((d) => d.state === 'device');
        selectedSerial = firstReady?.serial ?? list[0]?.serial ?? null;
      }
    } catch (err) {
      devicesError = formatError(err);
    } finally {
      devicesLoading = false;
    }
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
        text: result.message,
        meta:
          result.latency_ms !== null
            ? `${result.host}:${result.port} · ${result.latency_ms} ms`
            : `${result.host}:${result.port}`,
      };
    } catch (err) {
      wifiNotice = { tone: 'error', text: formatError(err) };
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
        text: result.message,
        meta: [result.target, latency].filter(Boolean).join(' · ') || undefined,
      };

      if (result.success) {
        await refreshDevices(result.target);
      }
    } catch (err) {
      wifiNotice = { tone: 'error', text: formatError(err) };
    } finally {
      wifiBusy = null;
    }
  }

  async function handleEnableTcpip() {
    const usb = readyUsbDevice;
    if (!usb) {
      wifiNotice = {
        tone: 'warning',
        text: 'Connect an authorized USB device first to enable ADB over TCP/IP.',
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
      wifiNotice = {
        tone: result.success ? 'success' : 'error',
        text: result.message,
        meta: `${usb.model ?? usb.serial} · port ${parsedWifiPort}`,
      };
      if (result.success) {
        await refreshDevices();
      }
    } catch (err) {
      wifiNotice = { tone: 'error', text: formatError(err) };
    } finally {
      wifiBusy = null;
    }
  }

  async function handleStartMirror() {
    sessionActionError = null;
    if (!canStartMirror) {
      return;
    }

    const customDirTrimmed = customRecordDir.trim();
    const config: MirrorConfig = {
      serial: selectedDevice ? selectedDevice.serial : null,
      wifi_host: selectedDevice ? null : wifiHost.trim() || null,
      wifi_port: selectedDevice ? null : parsedWifiPort,
      quality,
      custom_quality: quality === 'custom' ? parsedCustomQuality.config : null,
      turn_screen_off: turnScreenOff,
      stay_awake: stayAwake,
      audio_enabled: audioEnabled,
      record_enabled: recordEnabled,
      record_dir: customDirTrimmed.length > 0 ? customDirTrimmed : null,
      record_path: null,
    };

    sessionBusy = true;
    try {
      const snapshot = await invoke<SessionSnapshot>('start_mirror', { config });
      session = snapshot;
    } catch (err) {
      sessionActionError = formatError(err);
    } finally {
      sessionBusy = false;
    }
  }

  async function handleStopMirror() {
    sessionActionError = null;
    sessionBusy = true;
    try {
      const snapshot = await invoke<SessionSnapshot>('stop_mirror');
      session = snapshot;
    } catch (err) {
      sessionActionError = formatError(err);
    } finally {
      sessionBusy = false;
    }
  }

  async function refreshAll() {
    await refreshDependencies();
    if (deps?.adb_found) {
      await refreshDevices();
    }
  }

  onMount(() => {
    let unlistenSession: UnlistenFn | null = null;
    let unlistenTelemetry: UnlistenFn | null = null;
    let disposed = false;

    void (async () => {
      try {
        const stopSession = await listen<SessionSnapshot>(SESSION_EVENT, (event) => {
          session = event.payload;
          sessionActionError = null;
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
        session = await invoke<SessionSnapshot>('get_session_status');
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

      await refreshAll();
    })();

    return () => {
      disposed = true;
      unlistenSession?.();
      unlistenTelemetry?.();
    };
  });
</script>

<main class="min-h-full bg-surface-base text-zinc-100">
  <div class="mx-auto flex max-w-3xl flex-col gap-3.5 px-5 py-4">
    <!-- Top Device & Status Bar -->
    <TopBar
      {devices}
      {selectedSerial}
      {devicesLoading}
      adbFound={Boolean(deps?.adb_found)}
      {session}
      {osName}
      onSelectSerial={(serial) => {
        selectedSerial = serial;
      }}
      onRefreshDevices={() => refreshDevices()}
    />

    <!-- Live Telemetry Strip -->
    <TelemetryStrip {session} {telemetry} />

    <!-- Missing Dependency Alert (always visible regardless of active tab) -->
    {#if missingDeps}
      <div
        class="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-amber-500/30 bg-amber-500/10 px-3.5 py-2 text-xs text-amber-200"
        role="alert"
      >
        <span>
          Missing external tool ({!deps?.scrcpy_found && !deps?.adb_found
            ? 'scrcpy & adb'
            : !deps?.scrcpy_found
              ? 'scrcpy'
              : 'adb'}):
          <code class="ml-1 rounded bg-surface-base px-1.5 py-0.5 font-mono text-[11px] text-amber-100">
            {currentInstallHint}
          </code>
        </span>
        <button
          type="button"
          onclick={refreshAll}
          disabled={depsLoading}
          class="rounded-md border border-amber-400/30 bg-surface-base/60 px-2.5 py-0.5 text-[11px] font-medium text-amber-100 transition-colors hover:bg-surface-base"
        >
          {depsLoading ? 'Checking...' : 'Recheck'}
        </button>
      </div>
    {:else if depsError}
      <div
        class="rounded-lg border border-rose-500/30 bg-rose-500/10 px-3.5 py-2 text-xs text-rose-200"
        role="alert"
      >
        {depsError}
      </div>
    {/if}

    <!-- Tab Navigation -->
    <TabNav
      {activeTab}
      {missingDeps}
      onSelectTab={(tab) => {
        activeTab = tab;
      }}
    />

    <!-- Active Tab Panel -->
    {#if activeTab === 'control'}
      <ControlTab
        {devices}
        {devicesLoading}
        {devicesError}
        {selectedSerial}
        adbFound={Boolean(deps?.adb_found)}
        {quality}
        {customMaxSize}
        {customBitRate}
        {customMaxFps}
        customValidationError={parsedCustomQuality.error}
        {turnScreenOff}
        {stayAwake}
        {audioEnabled}
        {recordEnabled}
        {effectiveRecordDir}
        {session}
        {sessionBusy}
        {sessionActionError}
        {effectiveTargetLabel}
        {canStartMirror}
        onRefreshDevices={() => refreshDevices()}
        onSelectSerial={(serial) => {
          selectedSerial = serial;
        }}
        onSelectQuality={(preset) => {
          quality = preset;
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
        }}
        onToggleStayAwake={() => {
          stayAwake = !stayAwake;
        }}
        onToggleAudio={() => {
          audioEnabled = !audioEnabled;
        }}
        onToggleRecord={() => {
          recordEnabled = !recordEnabled;
        }}
        onStartMirror={handleStartMirror}
        onStopMirror={handleStopMirror}
        onOpenAdvanced={() => {
          activeTab = 'advanced';
        }}
      />
    {:else if activeTab === 'apps'}
      <PlaceholderTab
        tabId="apps"
        title="App Manager"
        description="Inspect installed Android packages, launch apps directly on your device, and install APKs over ADB."
        highlights={[
          'Searchable user & system package list',
          'One-click app launch & APK sideload',
          'Force-stop & cache cleanup for user apps',
          'Protected safety guardrails for critical packages',
        ]}
        footnote="Safety policy: com.tailscale.ipn is permanently protected and will never allow force-stop, clear data, or uninstall."
      />
    {:else if activeTab === 'files'}
      <PlaceholderTab
        tabId="files"
        title="File Transfer"
        description="Browse device storage and transfer files between your computer and Android device over USB or Wi-Fi ADB."
        highlights={[
          'Quick browse for Downloads, DCIM, and Documents',
          'Drag-and-drop push to /sdcard/Download',
          'Pull screenshots and recordings to desktop',
          'Bounded progress tracking with clean cancellation',
        ]}
      />
    {:else}
      <AdvancedTab
        {deps}
        {depsLoading}
        {depsError}
        {missingDeps}
        installHint={currentInstallHint}
        {osName}
        {wifiHost}
        {wifiPort}
        {parsedWifiPort}
        {wifiBusy}
        {wifiNotice}
        {readyUsbDevice}
        {defaultRecordDir}
        {customRecordDir}
        {isSessionActive}
        onChangeWifiHost={(val) => {
          wifiHost = val;
        }}
        onChangeWifiPort={(val) => {
          wifiPort = val;
        }}
        onProbeTcp={handleProbeTcp}
        onConnectWifi={handleConnectWifi}
        onEnableTcpip={handleEnableTcpip}
        onChangeCustomRecordDir={(val) => {
          customRecordDir = val;
        }}
        onResetRecordDir={() => {
          customRecordDir = '';
        }}
        onRecheckDeps={refreshAll}
      />
    {/if}

    <footer class="flex items-center justify-between pt-1 text-[11px] text-zinc-500">
      <span>Phase 2 &middot; Telemetry, Tray &amp; Recording</span>
      {#if lastRefreshedAt}
        <span class="tabular-nums">Devices refreshed {lastRefreshedAt}</span>
      {/if}
    </footer>
  </div>
</main>
