<script lang="ts">
  import type {
    AdbDevice,
    DependencyStatus,
    EnginePreference,
    EngineStatus,
    WifiNotice,
  } from '../types';

  interface Props {
    deps: DependencyStatus | null;
    depsLoading: boolean;
    depsError: string | null;
    missingDeps: boolean;
    engineStatus: EngineStatus | null;
    recheckingEngine: boolean;
    engineError: string | null;
    installHint: string;
    osName: string;
    wifiHost: string;
    wifiPort: string;
    parsedWifiPort: number | null;
    wifiBusy: 'probe' | 'connect' | 'tcpip' | 'detect' | null;
    wifiNotice: WifiNotice | null;
    readyUsbDevice: AdbDevice | null;
    defaultRecordDir: string | null;
    customRecordDir: string;
    isSessionActive: boolean;
    openingFolder: boolean;
    recordOpenError: string | null;
    onChangeWifiHost: (value: string) => void;
    onChangeWifiPort: (value: string) => void;
    onProbeTcp: () => void;
    onConnectWifi: () => void;
    onEnableTcpip: () => void;
    onDetectWifiIp: () => void;
    onChangeCustomRecordDir: (value: string) => void;
    onResetRecordDir: () => void;
    onOpenRecordFolder: (path: string) => void;
    onSetEnginePreference: (preference: EnginePreference) => void;
    onRecheckEngine: () => void;
  }

  let {
    deps,
    depsLoading,
    depsError,
    missingDeps,
    engineStatus,
    recheckingEngine,
    engineError,
    installHint,
    osName,
    wifiHost,
    wifiPort,
    parsedWifiPort,
    wifiBusy,
    wifiNotice,
    readyUsbDevice,
    defaultRecordDir,
    customRecordDir,
    isSessionActive,
    openingFolder,
    recordOpenError,
    onChangeWifiHost,
    onChangeWifiPort,
    onProbeTcp,
    onConnectWifi,
    onEnableTcpip,
    onDetectWifiIp,
    onChangeCustomRecordDir,
    onResetRecordDir,
    onOpenRecordFolder,
    onSetEnginePreference,
    onRecheckEngine,
  }: Props = $props();

  let activeRecordDir = $derived(customRecordDir.trim() || defaultRecordDir);
  let activePreference = $derived<EnginePreference>(engineStatus?.preference ?? 'auto');
  let scrcpyAvailable = $derived(
    engineStatus ? engineStatus.scrcpyAvailable : Boolean(deps?.scrcpy_found)
  );
  let adbAvailable = $derived(
    engineStatus ? engineStatus.adbAvailable : Boolean(deps?.adb_found)
  );
  let scrcpyVersion = $derived(engineStatus?.scrcpyVersion ?? deps?.scrcpy_version ?? null);
  let adbVersion = $derived(engineStatus?.adbVersion ?? deps?.adb_version ?? null);
  let combinedEngineError = $derived(engineError ?? depsError);

  let activeSourceBadge = $derived.by(() => {
    if (!engineStatus) {
      return {
        label: 'Checking',
        dot: 'bg-zinc-500',
        pill: 'border-white/[0.08] bg-surface-card text-zinc-400',
      };
    }

    switch (engineStatus.activeSource) {
      case 'bundled':
        return {
          label: 'Bundled',
          dot: 'bg-emerald-400',
          pill: 'border-emerald-500/30 bg-emerald-500/15 text-emerald-300',
        };
      case 'system_path':
        return engineStatus.fallbackReason
          ? {
              label: 'System PATH',
              dot: 'bg-amber-400',
              pill: 'border-amber-500/30 bg-amber-500/15 text-amber-200',
            }
          : {
              label: 'System PATH',
              dot: 'bg-emerald-400',
              pill: 'border-white/[0.1] bg-surface-card text-zinc-200',
            };
      case 'unavailable':
        return {
          label: 'Unavailable',
          dot: 'bg-rose-400',
          pill: 'border-rose-500/30 bg-rose-500/15 text-rose-300',
        };
    }
  });
</script>

<div
  id="panel-advanced"
  role="tabpanel"
  aria-labelledby="tab-advanced"
  class="flex flex-col gap-4"
>
  <!-- Wi-Fi & TCP/IP Connection -->
  <section
    class="rounded-lg border border-white/[0.08] bg-surface-elevated"
    aria-labelledby="wifi-heading"
  >
    <div class="flex items-center justify-between gap-2 border-b border-white/[0.08] px-4 py-2.5">
      <h2 id="wifi-heading" class="text-sm font-medium text-zinc-100">
        Wi-Fi &amp; TCP/IP Connection
      </h2>
      {#if readyUsbDevice}
        <span class="text-[11px] text-zinc-500">
          USB ready:
          <span class="font-mono text-zinc-400">
            {readyUsbDevice.model ?? readyUsbDevice.serial}
          </span>
        </span>
      {/if}
    </div>

    <div class="p-4">
      <div class="flex flex-wrap items-center gap-2">
        <input
          type="text"
          value={wifiHost}
          oninput={(e) => onChangeWifiHost((e.currentTarget as HTMLInputElement).value)}
          placeholder="Auto-filled via USB (e.g. 10.0.0.25)"
          autocomplete="off"
          spellcheck="false"
          aria-label="Wi-Fi host"
          class="min-w-[180px] flex-1 rounded-md border border-white/[0.1] bg-surface-base px-3 py-1.5 font-mono text-xs text-zinc-100 placeholder:text-zinc-500 focus:border-emerald-400/60 focus:outline-none focus:ring-1 focus:ring-emerald-400/40"
        />

        {#if readyUsbDevice}
          <button
            type="button"
            onclick={onDetectWifiIp}
            disabled={wifiBusy !== null || !adbAvailable}
            title={`Detect Wi-Fi IP from ${readyUsbDevice.model ?? readyUsbDevice.serial}`}
            class="rounded-md border border-white/[0.1] bg-surface-card px-2.5 py-1.5 text-xs font-medium text-zinc-200 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {wifiBusy === 'detect' ? 'Detecting...' : 'Detect IP'}
          </button>
        {/if}

        <input
          type="text"
          inputmode="numeric"
          maxlength={5}
          value={wifiPort}
          oninput={(e) => onChangeWifiPort((e.currentTarget as HTMLInputElement).value)}
          placeholder="5555"
          aria-label="Wi-Fi port"
          class="w-20 rounded-md border border-white/[0.1] bg-surface-base px-2.5 py-1.5 font-mono text-xs text-zinc-100 tabular-nums placeholder:text-zinc-500 focus:border-emerald-400/60 focus:outline-none focus:ring-1 focus:ring-emerald-400/40"
        />

        <button
          type="button"
          onclick={onProbeTcp}
          disabled={wifiBusy !== null || !wifiHost.trim() || parsedWifiPort === null}
          class="rounded-md border border-white/[0.1] bg-surface-card px-2.5 py-1.5 text-xs font-medium text-zinc-200 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
        >
          {wifiBusy === 'probe' ? 'Probing...' : 'Probe'}
        </button>

        <button
          type="button"
          onclick={onConnectWifi}
          disabled={wifiBusy !== null ||
            !adbAvailable ||
            !wifiHost.trim() ||
            parsedWifiPort === null}
          class="rounded-md border border-emerald-500/30 bg-emerald-500/15 px-3 py-1.5 text-xs font-medium text-emerald-200 transition-colors hover:bg-emerald-500/25 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
        >
          {wifiBusy === 'connect' ? 'Connecting...' : 'Connect Wi-Fi'}
        </button>

        <button
          type="button"
          onclick={onEnableTcpip}
          disabled={wifiBusy !== null ||
            !adbAvailable ||
            !readyUsbDevice ||
            parsedWifiPort === null}
          title={readyUsbDevice
            ? `Enable ADB over TCP/IP on ${readyUsbDevice.serial}`
            : 'Connect an authorized USB device first'}
          class="rounded-md border border-white/[0.1] bg-surface-card px-3 py-1.5 text-xs font-medium text-zinc-200 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
        >
          {wifiBusy === 'tcpip' ? 'Enabling...' : 'Enable TCP/IP'}
        </button>
      </div>

      <p class="mt-2 text-[11px] text-zinc-500">
        Connect via USB and click <span class="text-zinc-300">Enable TCP/IP</span> to fill this
        IP automatically, then unplug USB and click <span class="text-zinc-300">Connect Wi-Fi</span>.
      </p>

      {#if wifiNotice}
        <div
          class="mt-3 flex flex-wrap items-center justify-between gap-2 rounded-md border px-3 py-2 text-xs {wifiNotice.tone ===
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

  <!-- Recording Output Settings -->
  <section
    class="rounded-lg border border-white/[0.08] bg-surface-elevated"
    aria-labelledby="recording-heading"
  >
    <div class="flex items-center justify-between gap-2 border-b border-white/[0.08] px-4 py-2.5">
      <h2 id="recording-heading" class="text-sm font-medium text-zinc-100">Recording Output</h2>
      <span class="font-mono text-[11px] text-zinc-500">mirandro-YYYYMMDD-HHMMSS.mkv</span>
    </div>

    <div class="space-y-2.5 p-4">
      <div class="flex flex-wrap items-center gap-2">
        <input
          type="text"
          value={customRecordDir}
          disabled={isSessionActive}
          oninput={(e) => onChangeCustomRecordDir((e.currentTarget as HTMLInputElement).value)}
          placeholder={defaultRecordDir ?? 'Default Videos/Mirandro directory'}
          autocomplete="off"
          spellcheck="false"
          aria-label="Recordings directory override"
          class="min-w-[220px] flex-1 rounded-md border border-white/[0.1] bg-surface-base px-3 py-1.5 font-mono text-xs text-zinc-100 placeholder:text-zinc-500 focus:border-emerald-400/60 focus:outline-none focus:ring-1 focus:ring-emerald-400/40 disabled:cursor-not-allowed disabled:opacity-60"
        />

        {#if customRecordDir.trim().length > 0}
          <button
            type="button"
            disabled={isSessionActive}
            onclick={onResetRecordDir}
            class="rounded-md border border-white/[0.1] bg-surface-card px-2.5 py-1.5 text-xs font-medium text-zinc-300 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
          >
            Use Default
          </button>
        {/if}

        <button
          type="button"
          onclick={() => {
            if (activeRecordDir) {
              onOpenRecordFolder(activeRecordDir);
            }
          }}
          disabled={!activeRecordDir || openingFolder}
          class="inline-flex shrink-0 items-center gap-1.5 rounded-md border border-white/[0.1] bg-surface-card px-2.5 py-1.5 text-xs font-medium text-zinc-200 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
        >
          <svg
            class="h-3.5 w-3.5"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            stroke-width="2"
            aria-hidden="true"
          >
            <path
              stroke-linecap="round"
              stroke-linejoin="round"
              d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7Z"
            />
          </svg>
          <span>Open Folder</span>
        </button>
      </div>

      {#if recordOpenError}
        <div
          class="rounded-md border border-rose-500/25 bg-rose-500/10 px-3 py-2 text-xs text-rose-200"
          role="alert"
        >
          {recordOpenError}
        </div>
      {/if}

      <p class="text-[11px] text-zinc-500">
        {#if defaultRecordDir}
          Default folder: <code class="font-mono text-zinc-400">{defaultRecordDir}</code>.
        {/if}
        Recordings use <code class="font-mono text-zinc-400">.mkv</code> and finalize cleanly via
        graceful shutdown.
      </p>
    </div>
  </section>

  <!-- Engine Source -->
  <section
    class="rounded-lg border border-white/[0.08] bg-surface-elevated"
    aria-labelledby="engine-source-heading"
  >
    <div class="flex flex-wrap items-center justify-between gap-3 border-b border-white/[0.08] px-4 py-2.5">
      <div class="flex flex-wrap items-center gap-2">
        <h2 id="engine-source-heading" class="text-sm font-medium text-zinc-100">Engine Source</h2>
        <span
          class="inline-flex items-center gap-1.5 rounded-md border px-2 py-0.5 text-[11px] font-medium {activeSourceBadge.pill}"
          role="status"
          aria-live="polite"
          aria-label="Active engine source: {activeSourceBadge.label}"
        >
          <span class="h-1.5 w-1.5 shrink-0 rounded-full {activeSourceBadge.dot}" aria-hidden="true"></span>
          <span>{activeSourceBadge.label}</span>
        </span>
        <span
          class="rounded-md border border-white/[0.08] bg-surface-card px-2 py-0.5 text-[11px] text-zinc-400"
        >
          {osName}
        </span>
      </div>

      <button
        type="button"
        onclick={onRecheckEngine}
        disabled={recheckingEngine}
        aria-label="Recheck Engine"
        class="inline-flex items-center gap-1.5 rounded-md border border-white/[0.08] bg-surface-card px-2.5 py-1 text-xs font-medium text-zinc-200 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
      >
        {recheckingEngine ? 'Rechecking...' : 'Recheck Engine'}
      </button>
    </div>

    <div class="space-y-3 p-4">
      <!-- Preference Segmented Control -->
      <div class="flex flex-wrap items-center justify-between gap-3">
        <span id="engine-preference-label" class="text-xs text-zinc-400">
          Binary resolution mode
        </span>
        <div
          role="radiogroup"
          aria-labelledby="engine-preference-label"
          class="inline-flex rounded-md border border-white/[0.08] bg-surface-base p-0.5"
        >
          <button
            type="button"
            role="radio"
            aria-checked={activePreference === 'auto'}
            disabled={recheckingEngine}
            onclick={() => onSetEnginePreference('auto')}
            class="rounded px-2.5 py-1 text-xs font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50 {activePreference ===
            'auto'
              ? 'bg-emerald-500/20 text-emerald-200'
              : 'text-zinc-400 hover:text-zinc-200'}"
          >
            Auto (Bundled)
          </button>
          <button
            type="button"
            role="radio"
            aria-checked={activePreference === 'system_path'}
            disabled={recheckingEngine}
            onclick={() => onSetEnginePreference('system_path')}
            class="rounded px-2.5 py-1 text-xs font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50 {activePreference ===
            'system_path'
              ? 'bg-emerald-500/20 text-emerald-200'
              : 'text-zinc-400 hover:text-zinc-200'}"
          >
            System PATH
          </button>
        </div>
      </div>

      <!-- Detected Binaries -->
      <div class="divide-y divide-white/[0.06] border-t border-white/[0.06] pt-2 text-xs">
        <div class="flex flex-wrap items-center justify-between gap-2 py-1.5">
          <div class="flex items-center gap-2">
            <span
              class="h-1.5 w-1.5 shrink-0 rounded-full {depsLoading && !engineStatus && !deps
                ? 'bg-zinc-500'
                : scrcpyAvailable
                  ? 'bg-emerald-400'
                  : 'bg-rose-400'}"
              aria-hidden="true"
            ></span>
            <span class="font-mono font-medium text-zinc-200">scrcpy</span>
            <span class="font-mono text-zinc-300 tabular-nums">
              {#if (recheckingEngine || depsLoading) && !engineStatus && !deps}
                checking...
              {:else if scrcpyAvailable}
                {scrcpyVersion ?? 'available'}
              {:else}
                unavailable
              {/if}
            </span>
          </div>
          {#if engineStatus?.scrcpyPath}
            <span
              class="max-w-[320px] truncate font-mono text-[11px] text-zinc-500"
              title={engineStatus.scrcpyPath}
            >
              {engineStatus.scrcpyPath}
            </span>
          {/if}
        </div>

        <div class="flex flex-wrap items-center justify-between gap-2 py-1.5">
          <div class="flex items-center gap-2">
            <span
              class="h-1.5 w-1.5 shrink-0 rounded-full {depsLoading && !engineStatus && !deps
                ? 'bg-zinc-500'
                : adbAvailable
                  ? 'bg-emerald-400'
                  : 'bg-rose-400'}"
              aria-hidden="true"
            ></span>
            <span class="font-mono font-medium text-zinc-200">adb</span>
            <span class="font-mono text-zinc-300 tabular-nums">
              {#if (recheckingEngine || depsLoading) && !engineStatus && !deps}
                checking...
              {:else if adbAvailable}
                {adbVersion ?? 'available'}
              {:else}
                unavailable
              {/if}
            </span>
          </div>
          {#if engineStatus?.adbPath}
            <span
              class="max-w-[320px] truncate font-mono text-[11px] text-zinc-500"
              title={engineStatus.adbPath}
            >
              {engineStatus.adbPath}
            </span>
          {/if}
        </div>
      </div>

      <!-- Fallback Notice -->
      {#if engineStatus?.fallbackReason}
        <div
          class="rounded-md border border-amber-500/25 bg-amber-500/10 px-3 py-2 text-xs text-amber-200"
          role="status"
        >
          Bundled fallback: {engineStatus.fallbackReason}
        </div>
      {/if}

      <!-- Unavailable / IPC Error Banner -->
      {#if engineStatus?.activeSource === 'unavailable' && engineStatus.errorMessage}
        <div
          class="space-y-1.5 rounded-md border border-rose-500/30 bg-rose-500/10 px-3 py-2 text-xs text-rose-200"
          role="alert"
        >
          <p>{engineStatus.errorMessage}</p>
          <p class="text-[11px] text-rose-200/90">
            Install on PATH and click Recheck Engine:
            <code class="ml-1 rounded bg-surface-base px-1.5 py-0.5 font-mono text-[11px] text-rose-100">
              {installHint}
            </code>
          </p>
        </div>
      {:else if combinedEngineError}
        <div
          class="rounded-md border border-rose-500/30 bg-rose-500/10 px-3 py-2 text-xs text-rose-200"
          role="alert"
        >
          {combinedEngineError}
        </div>
      {:else if missingDeps}
        <div
          class="rounded-md border border-amber-500/25 bg-amber-500/10 px-3 py-2 text-xs text-amber-200"
          role="status"
        >
          Install missing tools and click Recheck Engine:
          <code class="ml-1.5 rounded bg-surface-base px-1.5 py-0.5 font-mono text-[11px] text-amber-100">
            {installHint}
          </code>
        </div>
      {/if}
    </div>
  </section>
</div>
