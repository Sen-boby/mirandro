<script lang="ts">
  import { onMount } from 'svelte';
  import { invoke } from '@tauri-apps/api/core';
  import { listen, type UnlistenFn } from '@tauri-apps/api/event';
  import type {
    AdbActionResult,
    AdbDevice,
    DependencyStatus,
    MirrorConfig,
    QualityPreset,
    SessionSnapshot,
    TcpProbeResult,
  } from './lib/types';

  const SESSION_EVENT = 'mirandro://session-state';

  interface PresetOption {
    id: QualityPreset;
    label: string;
    detail: string;
  }

  const QUALITY_PRESETS: PresetOption[] = [
    { id: 'saver', label: 'Saver', detail: '960p · 2M · 30fps' },
    { id: 'balanced', label: 'Balanced', detail: '1080p · 3M · 60fps' },
    { id: 'sharp', label: 'Sharp', detail: '1600p · 6M · 60fps' },
  ];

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
  let wifiNotice = $state<{
    tone: 'success' | 'warning' | 'error';
    text: string;
    meta?: string;
  } | null>(null);

  // Mirror options
  let quality = $state<QualityPreset>('balanced');
  let turnScreenOff = $state(false);
  let stayAwake = $state(true);
  let audioEnabled = $state(true);

  // Session state
  let session = $state<SessionSnapshot>({
    status: 'idle',
    target: null,
    preset: null,
    pid: null,
    message: null,
    exit_code: null,
  });
  let sessionBusy = $state(false);
  let sessionActionError = $state<string | null>(null);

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

  let canStartMirror = $derived(
    depsReady &&
      !isSessionActive &&
      !sessionBusy &&
      ((selectedDevice !== null && selectedDevice.state === 'device') ||
        (selectedDevice === null && hasDirectWifiTarget))
  );

  function formatOsName(os: string | undefined): string {
    switch (os) {
      case 'macos':
        return 'macOS';
      case 'windows':
        return 'Windows';
      case 'linux':
        return 'Linux';
      default:
        return os ? os : 'Detecting...';
    }
  }

  function installHint(os: string | undefined): string {
    switch (os) {
      case 'macos':
        return 'brew install scrcpy';
      case 'windows':
        return 'winget install Genymobile.scrcpy';
      case 'linux':
        return 'sudo apt install scrcpy adb';
      default:
        return 'Install scrcpy and Android Platform Tools (adb) and add them to PATH.';
    }
  }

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

  function deviceStateBadge(state: string): { label: string; classes: string } {
    switch (state) {
      case 'device':
        return {
          label: 'Ready',
          classes: 'border-emerald-500/25 bg-emerald-500/10 text-emerald-300',
        };
      case 'unauthorized':
      case 'authorizing':
        return {
          label: 'Authorize on phone',
          classes: 'border-amber-500/25 bg-amber-500/10 text-amber-300',
        };
      case 'offline':
        return {
          label: 'Offline',
          classes: 'border-rose-500/25 bg-rose-500/10 text-rose-300',
        };
      default:
        return {
          label: state,
          classes: 'border-amber-500/25 bg-amber-500/10 text-amber-300',
        };
    }
  }

  function sessionBadge(status: SessionSnapshot['status']): {
    label: string;
    dot: string;
    pill: string;
  } {
    switch (status) {
      case 'live':
        return {
          label: 'Live',
          dot: 'bg-emerald-400',
          pill: 'border-emerald-500/30 bg-emerald-500/15 text-emerald-300',
        };
      case 'connecting':
        return {
          label: 'Connecting',
          dot: 'bg-amber-400 animate-pulse motion-reduce:animate-none',
          pill: 'border-amber-500/30 bg-amber-500/15 text-amber-300',
        };
      case 'error':
        return {
          label: 'Error',
          dot: 'bg-rose-400',
          pill: 'border-rose-500/30 bg-rose-500/15 text-rose-300',
        };
      default:
        return {
          label: 'Idle',
          dot: 'bg-zinc-400',
          pill: 'border-white/[0.08] bg-surface-card text-zinc-300',
        };
    }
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

    const config: MirrorConfig = {
      serial: selectedDevice ? selectedDevice.serial : null,
      wifi_host: selectedDevice ? null : wifiHost.trim() || null,
      wifi_port: selectedDevice ? null : parsedWifiPort,
      quality,
      turn_screen_off: turnScreenOff,
      stay_awake: stayAwake,
      audio_enabled: audioEnabled,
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
    let unlisten: UnlistenFn | null = null;
    let disposed = false;

    void (async () => {
      try {
        const stopListening = await listen<SessionSnapshot>(SESSION_EVENT, (event) => {
          session = event.payload;
          sessionActionError = null;
        });
        if (disposed) {
          stopListening();
        } else {
          unlisten = stopListening;
        }
      } catch {
        // Ignore when running preview outside Tauri webview.
      }

      try {
        session = await invoke<SessionSnapshot>('get_session_status');
      } catch {
        // Handled by dependency error state below if backend is unavailable.
      }

      await refreshAll();
    })();

    return () => {
      disposed = true;
      unlisten?.();
    };
  });

  let activeSessionBadge = $derived(sessionBadge(session.status));
</script>

<main class="min-h-full bg-surface-base text-zinc-100">
  <div class="mx-auto flex max-w-3xl flex-col gap-5 px-6 py-6">
    <!-- Header -->
    <header class="flex items-center justify-between gap-4 border-b border-white/[0.08] pb-4">
      <div class="flex items-center gap-3">
        <div>
          <div class="flex items-center gap-2">
            <h1 class="text-lg font-semibold tracking-tight text-zinc-50">Mirandro</h1>
            <span
              class="rounded-md border border-white/[0.08] bg-surface-card px-1.5 py-0.5 text-[11px] font-medium text-zinc-300 tabular-nums"
            >
              v2.0
            </span>
          </div>
          <p class="text-xs text-zinc-400">Cross-platform Android mirroring engine</p>
        </div>
      </div>

      <div class="flex items-center gap-2">
        <span
          class="inline-flex items-center gap-1.5 rounded-md border px-2.5 py-1 text-xs font-medium {activeSessionBadge.pill}"
          role="status"
          aria-live="polite"
        >
          <span class="h-1.5 w-1.5 rounded-full {activeSessionBadge.dot}"></span>
          {activeSessionBadge.label}
        </span>

        <span
          class="inline-flex items-center gap-1.5 rounded-md border border-white/[0.08] bg-surface-elevated px-2.5 py-1 text-xs font-medium text-zinc-300"
          aria-label="Detected operating system"
        >
          {formatOsName(deps?.os)}
        </span>
      </div>
    </header>

    <!-- Compact Dependency Strip -->
    <section
      class="rounded-lg border border-white/[0.08] bg-surface-elevated"
      aria-label="System dependencies"
    >
      <div class="flex flex-wrap items-center justify-between gap-3 px-4 py-2.5">
        <div class="flex flex-wrap items-center gap-x-5 gap-y-1.5 text-xs">
          <div class="flex items-center gap-2">
            <span
              class="h-1.5 w-1.5 rounded-full {depsLoading && !deps
                ? 'bg-zinc-500'
                : deps?.scrcpy_found
                  ? 'bg-emerald-400'
                  : 'bg-rose-400'}"
            ></span>
            <span class="font-mono font-medium text-zinc-200">scrcpy</span>
            <span class="font-mono text-zinc-400 tabular-nums">
              {#if depsLoading && !deps}
                checking...
              {:else if deps?.scrcpy_found}
                {deps.scrcpy_version ?? 'found'}
              {:else}
                missing
              {/if}
            </span>
          </div>

          <div class="flex items-center gap-2">
            <span
              class="h-1.5 w-1.5 rounded-full {depsLoading && !deps
                ? 'bg-zinc-500'
                : deps?.adb_found
                  ? 'bg-emerald-400'
                  : 'bg-rose-400'}"
            ></span>
            <span class="font-mono font-medium text-zinc-200">adb</span>
            <span class="font-mono text-zinc-400 tabular-nums">
              {#if depsLoading && !deps}
                checking...
              {:else if deps?.adb_found}
                {deps.adb_version ?? 'found'}
              {:else}
                missing
              {/if}
            </span>
          </div>
        </div>

        <button
          type="button"
          onclick={refreshAll}
          disabled={depsLoading}
          aria-label="Recheck system dependencies"
          class="inline-flex items-center gap-1.5 rounded-md border border-white/[0.08] bg-surface-card px-2.5 py-1 text-xs font-medium text-zinc-300 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
        >
          {depsLoading ? 'Checking...' : 'Recheck'}
        </button>
      </div>

      {#if depsError}
        <div
          class="border-t border-white/[0.08] bg-rose-500/10 px-4 py-2 text-xs text-rose-200"
          role="alert"
        >
          {depsError}
        </div>
      {:else if missingDeps}
        <div class="border-t border-white/[0.08] bg-amber-500/10 px-4 py-2 text-xs text-amber-200">
          Install missing tools and click Recheck:
          <code class="ml-1.5 rounded bg-surface-base px-1.5 py-0.5 font-mono text-[11px] text-amber-100">
            {installHint(deps?.os)}
          </code>
        </div>
      {/if}
    </section>

    <!-- Device Discovery & Wi-Fi Connection -->
    <section
      class="rounded-lg border border-white/[0.08] bg-surface-elevated"
      aria-labelledby="devices-heading"
    >
      <div class="flex items-center justify-between gap-4 border-b border-white/[0.08] px-4 py-3">
        <div class="flex items-center gap-2">
          <h2 id="devices-heading" class="text-sm font-medium text-zinc-100">Devices</h2>
          <span
            class="rounded-md border border-white/[0.08] bg-surface-card px-2 py-0.5 text-[11px] font-medium text-zinc-400 tabular-nums"
          >
            {devices.length}
          </span>
        </div>

        <button
          type="button"
          onclick={() => refreshDevices()}
          disabled={devicesLoading || !deps?.adb_found}
          aria-label="Refresh ADB devices"
          class="inline-flex items-center gap-1.5 rounded-md border border-white/[0.1] bg-surface-card px-3 py-1.5 text-xs font-medium text-zinc-200 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
        >
          <svg
            class="h-3.5 w-3.5 {devicesLoading ? 'animate-spin motion-reduce:animate-none' : ''}"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            stroke-width="2"
            aria-hidden="true"
          >
            <path
              stroke-linecap="round"
              stroke-linejoin="round"
              d="M4 4v5h5M20 20v-5h-5M5.64 18.36A9 9 0 0 0 19.5 14.5M18.36 5.64A9 9 0 0 0 4.5 9.5"
            />
          </svg>
          <span>{devicesLoading ? 'Scanning...' : 'Refresh'}</span>
        </button>
      </div>

      <div class="p-4">
        {#if devicesError}
          <div
            class="rounded-md border border-rose-500/25 bg-rose-500/10 px-3 py-2 text-xs text-rose-200"
            role="alert"
          >
            {devicesError}
          </div>
        {:else if devices.length === 0}
          <div
            class="rounded-md border border-dashed border-white/[0.1] bg-surface-card/40 px-4 py-4 text-center text-xs text-zinc-400"
          >
            {#if devicesLoading}
              Scanning ADB devices...
            {:else}
              No ADB devices found. Plug in an Android phone over USB or connect over Wi-Fi below.
            {/if}
          </div>
        {:else}
          <div class="flex flex-col gap-2" role="radiogroup" aria-label="Detected ADB devices">
            {#each devices as device (device.serial)}
              {@const isSelected = selectedSerial === device.serial}
              {@const badge = deviceStateBadge(device.state)}
              <button
                type="button"
                role="radio"
                aria-checked={isSelected}
                disabled={isSessionActive}
                onclick={() => {
                  selectedSerial = isSelected ? null : device.serial;
                }}
                class="flex w-full items-center justify-between gap-3 rounded-md border px-3.5 py-2.5 text-left transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-60 {isSelected
                  ? 'border-emerald-500/45 bg-emerald-500/[0.08]'
                  : 'border-white/[0.08] bg-surface-card hover:bg-surface-hover'}"
              >
                <div class="flex min-w-0 items-center gap-3">
                  <span
                    class="flex h-4 w-4 shrink-0 items-center justify-center rounded-full border {isSelected
                      ? 'border-emerald-400 bg-emerald-400/20'
                      : 'border-zinc-600'}"
                    aria-hidden="true"
                  >
                    {#if isSelected}
                      <span class="h-1.5 w-1.5 rounded-full bg-emerald-400"></span>
                    {/if}
                  </span>

                  <div class="min-w-0">
                    <div class="flex items-center gap-2">
                      <span class="truncate text-sm font-medium text-zinc-100">
                        {device.model ?? device.serial}
                      </span>
                      <span
                        class="rounded border border-white/[0.1] bg-surface-base px-1.5 py-0.5 text-[10px] font-medium uppercase tracking-wide text-zinc-300"
                      >
                        {device.transport === 'usb' ? 'USB' : 'Wi-Fi'}
                      </span>
                    </div>
                    <p class="truncate font-mono text-xs text-zinc-400 tabular-nums">
                      {device.serial}
                    </p>
                  </div>
                </div>

                <span
                  class="shrink-0 rounded-md border px-2 py-0.5 text-[11px] font-medium {badge.classes}"
                >
                  {badge.label}
                </span>
              </button>
            {/each}
          </div>
        {/if}
      </div>

      <!-- Wi-Fi / TCP/IP Controls -->
      <div class="border-t border-white/[0.08] bg-surface-card/40 px-4 py-3.5">
        <div class="mb-2.5 flex items-center justify-between gap-2">
          <span class="text-xs font-medium text-zinc-300">Wi-Fi &amp; TCP/IP Connection</span>
          {#if readyUsbDevice}
            <span class="text-[11px] text-zinc-500">
              USB ready: <span class="font-mono text-zinc-400">{readyUsbDevice.model ?? readyUsbDevice.serial}</span>
            </span>
          {/if}
        </div>

        <div class="flex flex-wrap items-center gap-2">
          <input
            type="text"
            bind:value={wifiHost}
            placeholder="Device IP or hostname"
            autocomplete="off"
            spellcheck="false"
            aria-label="Wi-Fi host"
            class="min-w-[180px] flex-1 rounded-md border border-white/[0.1] bg-surface-base px-3 py-1.5 font-mono text-xs text-zinc-100 placeholder:text-zinc-500 focus:border-emerald-400/60 focus:outline-none focus:ring-1 focus:ring-emerald-400/40"
          />

          <input
            type="text"
            inputmode="numeric"
            maxlength={5}
            bind:value={wifiPort}
            placeholder="5555"
            aria-label="Wi-Fi port"
            class="w-20 rounded-md border border-white/[0.1] bg-surface-base px-2.5 py-1.5 font-mono text-xs text-zinc-100 tabular-nums placeholder:text-zinc-500 focus:border-emerald-400/60 focus:outline-none focus:ring-1 focus:ring-emerald-400/40"
          />

          <button
            type="button"
            onclick={handleProbeTcp}
            disabled={wifiBusy !== null || !wifiHost.trim() || parsedWifiPort === null}
            class="rounded-md border border-white/[0.1] bg-surface-card px-2.5 py-1.5 text-xs font-medium text-zinc-200 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {wifiBusy === 'probe' ? 'Probing...' : 'Probe'}
          </button>

          <button
            type="button"
            onclick={handleConnectWifi}
            disabled={wifiBusy !== null || !deps?.adb_found || !wifiHost.trim() || parsedWifiPort === null}
            class="rounded-md border border-emerald-500/30 bg-emerald-500/15 px-3 py-1.5 text-xs font-medium text-emerald-200 transition-colors hover:bg-emerald-500/25 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {wifiBusy === 'connect' ? 'Connecting...' : 'Connect Wi-Fi'}
          </button>

          <button
            type="button"
            onclick={handleEnableTcpip}
            disabled={wifiBusy !== null || !deps?.adb_found || !readyUsbDevice || parsedWifiPort === null}
            title={readyUsbDevice
              ? `Enable ADB over TCP/IP on ${readyUsbDevice.serial}`
              : 'Connect an authorized USB device first'}
            class="rounded-md border border-white/[0.1] bg-surface-card px-3 py-1.5 text-xs font-medium text-zinc-200 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {wifiBusy === 'tcpip' ? 'Enabling...' : 'Enable TCP/IP'}
          </button>
        </div>

        {#if wifiNotice}
          <div
            class="mt-2.5 flex flex-wrap items-center justify-between gap-2 rounded-md border px-3 py-2 text-xs {wifiNotice.tone ===
            'success'
              ? 'border-emerald-500/25 bg-emerald-500/10 text-emerald-200'
              : wifiNotice.tone === 'warning'
                ? 'border-amber-500/25 bg-amber-500/10 text-amber-200'
                : 'border-rose-500/25 bg-rose-500/10 text-rose-200'}"
            role={wifiNotice.tone === 'error' ? 'alert' : 'status'}
          >
            <span>{wifiNotice.text}</span>
            {#if wifiNotice.meta}
              <span class="font-mono text-[11px] opacity-80 tabular-nums">{wifiNotice.meta}</span>
            {/if}
          </div>
        {/if}
      </div>
    </section>

    <!-- Mirror Settings & Primary Control -->
    <section
      class="rounded-lg border border-white/[0.08] bg-surface-elevated"
      aria-labelledby="mirror-heading"
    >
      <div class="border-b border-white/[0.08] px-4 py-3">
        <h2 id="mirror-heading" class="text-sm font-medium text-zinc-100">Mirror Controls</h2>
      </div>

      <div class="flex flex-col gap-5 p-4">
        <!-- Quality Preset -->
        <div class="space-y-2">
          <span class="block text-xs font-medium text-zinc-300">Quality Preset</span>
          <div
            class="grid grid-cols-3 gap-2"
            role="radiogroup"
            aria-label="Quality preset"
          >
            {#each QUALITY_PRESETS as option (option.id)}
              {@const active = quality === option.id}
              <button
                type="button"
                role="radio"
                aria-checked={active}
                disabled={isSessionActive}
                onclick={() => {
                  quality = option.id;
                }}
                class="flex flex-col items-start rounded-md border px-3 py-2 text-left transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-60 {active
                  ? 'border-emerald-500/45 bg-emerald-500/[0.1] text-zinc-50'
                  : 'border-white/[0.08] bg-surface-card text-zinc-300 hover:bg-surface-hover'}"
              >
                <span class="text-xs font-medium">{option.label}</span>
                <span class="mt-0.5 font-mono text-[11px] text-zinc-400 tabular-nums">
                  {option.detail}
                </span>
              </button>
            {/each}
          </div>
        </div>

        <!-- Core Toggles -->
        <div class="grid grid-cols-1 gap-2 sm:grid-cols-3">
          <button
            type="button"
            role="switch"
            aria-checked={turnScreenOff}
            disabled={isSessionActive}
            onclick={() => {
              turnScreenOff = !turnScreenOff;
            }}
            class="flex items-center justify-between gap-3 rounded-md border border-white/[0.08] bg-surface-card px-3 py-2.5 text-left transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-60"
          >
            <div>
              <span class="block text-xs font-medium text-zinc-100">Turn screen off</span>
              <span class="block text-[11px] text-zinc-500">Dim device display</span>
            </div>
            <span
              class="relative inline-flex h-5 w-9 shrink-0 items-center rounded-full border transition-colors motion-reduce:transition-none {turnScreenOff
                ? 'border-emerald-400/50 bg-emerald-500/30'
                : 'border-white/[0.12] bg-surface-base'}"
              aria-hidden="true"
            >
              <span
                class="inline-block h-3.5 w-3.5 transform rounded-full transition-transform motion-reduce:transition-none {turnScreenOff
                  ? 'translate-x-4 bg-emerald-300'
                  : 'translate-x-0.5 bg-zinc-400'}"
              ></span>
            </span>
          </button>

          <button
            type="button"
            role="switch"
            aria-checked={stayAwake}
            disabled={isSessionActive}
            onclick={() => {
              stayAwake = !stayAwake;
            }}
            class="flex items-center justify-between gap-3 rounded-md border border-white/[0.08] bg-surface-card px-3 py-2.5 text-left transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-60"
          >
            <div>
              <span class="block text-xs font-medium text-zinc-100">Stay awake</span>
              <span class="block text-[11px] text-zinc-500">Keep awake plugged in</span>
            </div>
            <span
              class="relative inline-flex h-5 w-9 shrink-0 items-center rounded-full border transition-colors motion-reduce:transition-none {stayAwake
                ? 'border-emerald-400/50 bg-emerald-500/30'
                : 'border-white/[0.12] bg-surface-base'}"
              aria-hidden="true"
            >
              <span
                class="inline-block h-3.5 w-3.5 transform rounded-full transition-transform motion-reduce:transition-none {stayAwake
                  ? 'translate-x-4 bg-emerald-300'
                  : 'translate-x-0.5 bg-zinc-400'}"
              ></span>
            </span>
          </button>

          <button
            type="button"
            role="switch"
            aria-checked={audioEnabled}
            disabled={isSessionActive}
            onclick={() => {
              audioEnabled = !audioEnabled;
            }}
            class="flex items-center justify-between gap-3 rounded-md border border-white/[0.08] bg-surface-card px-3 py-2.5 text-left transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-60"
          >
            <div>
              <span class="block text-xs font-medium text-zinc-100">Audio</span>
              <span class="block text-[11px] text-zinc-500">Forward phone audio</span>
            </div>
            <span
              class="relative inline-flex h-5 w-9 shrink-0 items-center rounded-full border transition-colors motion-reduce:transition-none {audioEnabled
                ? 'border-emerald-400/50 bg-emerald-500/30'
                : 'border-white/[0.12] bg-surface-base'}"
              aria-hidden="true"
            >
              <span
                class="inline-block h-3.5 w-3.5 transform rounded-full transition-transform motion-reduce:transition-none {audioEnabled
                  ? 'translate-x-4 bg-emerald-300'
                  : 'translate-x-0.5 bg-zinc-400'}"
              ></span>
            </span>
          </button>
        </div>
      </div>

      <!-- Primary Action Bar -->
      <div
        class="flex flex-wrap items-center justify-between gap-4 border-t border-white/[0.08] bg-surface-card/50 px-4 py-3.5"
      >
        <div class="min-w-0 flex-1 space-y-0.5">
          {#if sessionActionError}
            <p class="text-xs text-rose-300" role="alert">{sessionActionError}</p>
          {:else if session.status === 'error'}
            <p class="text-xs text-rose-300" role="alert">
              {session.message ?? 'Mirror session failed.'}
            </p>
          {:else if isSessionActive}
            <p class="truncate text-xs text-zinc-200">
              {session.message ?? 'Mirroring active.'}
              {#if session.target}
                <span class="ml-1.5 font-mono text-zinc-400 tabular-nums">{session.target}</span>
              {/if}
              {#if session.pid}
                <span class="ml-1.5 font-mono text-[11px] text-zinc-500 tabular-nums">
                  PID {session.pid}
                </span>
              {/if}
            </p>
          {:else if effectiveTargetLabel}
            <p class="truncate text-xs text-zinc-400">
              Target:
              <span class="ml-1 font-mono text-zinc-200 tabular-nums">{effectiveTargetLabel}</span>
            </p>
          {:else}
            <p class="text-xs text-zinc-500">
              Select a ready device or enter a Wi-Fi host to start mirroring.
            </p>
          {/if}
        </div>

        {#if isSessionActive}
          <button
            type="button"
            onclick={handleStopMirror}
            disabled={sessionBusy}
            class="inline-flex items-center gap-2 rounded-md border border-rose-500/40 bg-rose-500/20 px-4 py-2 text-xs font-semibold text-rose-100 transition-colors hover:bg-rose-500/30 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-rose-400/60 disabled:cursor-not-allowed disabled:opacity-50"
          >
            <span class="h-2 w-2 rounded-sm bg-rose-300"></span>
            <span>{sessionBusy ? 'Stopping...' : 'Stop'}</span>
          </button>
        {:else}
          <button
            type="button"
            onclick={handleStartMirror}
            disabled={!canStartMirror}
            class="inline-flex items-center gap-2 rounded-md border border-emerald-400/40 bg-emerald-500/20 px-4 py-2 text-xs font-semibold text-emerald-100 transition-colors hover:bg-emerald-500/30 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-45"
          >
            <span class="h-2 w-2 rounded-full bg-emerald-300"></span>
            <span>{sessionBusy ? 'Starting...' : 'Start Mirror'}</span>
          </button>
        {/if}
      </div>
    </section>

    <footer class="flex items-center justify-between text-xs text-zinc-500">
      <span>Phase 1 &middot; Cross-Platform Core Engine</span>
      {#if lastRefreshedAt}
        <span class="tabular-nums">Devices refreshed {lastRefreshedAt}</span>
      {/if}
    </footer>
  </div>
</main>
