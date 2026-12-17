<script lang="ts">
  import type {
    AdbDevice,
    DependencyStatus,
    EnginePreference,
    EngineStatus,
    ThemePreference,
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
    themePreference: ThemePreference;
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
    onSetThemePreference: (preference: ThemePreference) => void;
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
    themePreference,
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
    onSetThemePreference,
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

  const THEME_OPTIONS: { id: ThemePreference; label: string }[] = [
    { id: 'system', label: 'System' },
    { id: 'day', label: 'Day' },
    { id: 'night', label: 'Night' },
  ];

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
        dot: 'bg-ink-secondary',
        pill: 'border-line-subtle bg-tray text-ink-secondary',
      };
    }

    switch (engineStatus.activeSource) {
      case 'bundled':
        return {
          label: 'Built-in Engine',
          dot: 'bg-live',
          pill: 'border-live-border bg-live-bg text-live',
        };
      case 'system_path':
        return engineStatus.fallbackReason
          ? {
              label: 'System PATH',
              dot: 'bg-warn',
              pill: 'border-warn-border bg-warn-bg text-warn',
            }
          : {
              label: 'System PATH',
              dot: 'bg-live',
              pill: 'border-line-subtle bg-card text-ink-primary',
            };
      case 'unavailable':
        return {
          label: 'Unavailable',
          dot: 'bg-danger',
          pill: 'border-danger-border bg-danger-bg text-danger',
        };
    }
  });

  function handleThemeKeydown(event: KeyboardEvent, index: number) {
    let nextIndex: number | null = null;
    if (event.key === 'ArrowRight') {
      nextIndex = (index + 1) % THEME_OPTIONS.length;
    } else if (event.key === 'ArrowLeft') {
      nextIndex = (index - 1 + THEME_OPTIONS.length) % THEME_OPTIONS.length;
    } else if (event.key === 'Home') {
      nextIndex = 0;
    } else if (event.key === 'End') {
      nextIndex = THEME_OPTIONS.length - 1;
    }

    if (nextIndex !== null) {
      event.preventDefault();
      const next = THEME_OPTIONS[nextIndex].id;
      onSetThemePreference(next);
      document.getElementById(`theme-opt-${next}`)?.focus();
    }
  }
</script>

<div
  id="panel-advanced"
  role="tabpanel"
  aria-labelledby="tab-advanced"
  class="flex flex-col gap-3"
>
  <!-- Appearance -->
  <section class="ui-card flex flex-wrap items-center justify-between gap-3 p-4" aria-labelledby="appearance-heading">
    <div class="min-w-0">
      <h2 id="appearance-heading" class="text-[14px] font-semibold text-ink-primary">
        Appearance
      </h2>
    </div>

    <div
      role="radiogroup"
      aria-labelledby="appearance-heading"
      class="ui-segment-track h-[34px]"
    >
      {#each THEME_OPTIONS as option, index (option.id)}
        {@const checked = themePreference === option.id}
        <button
          id={`theme-opt-${option.id}`}
          type="button"
          role="radio"
          aria-checked={checked}
          tabindex={checked ? 0 : -1}
          onclick={() => onSetThemePreference(option.id)}
          onkeydown={(e) => handleThemeKeydown(e, index)}
          class="ui-segment-btn h-full px-3 py-0"
        >
          {option.label}
        </button>
      {/each}
    </div>
  </section>

  <!-- Wi-Fi & TCP/IP Connection -->
  <section class="ui-card flex flex-col gap-3 p-4" aria-labelledby="wifi-heading">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <h2 id="wifi-heading" class="text-[14px] font-semibold text-ink-primary">
        Wireless Setup
      </h2>
      {#if readyUsbDevice}
        <span class="text-[11.5px] text-ink-muted">
          USB ready:
          <span class="font-mono font-medium text-ink-secondary">
            {readyUsbDevice.model ?? readyUsbDevice.serial}
          </span>
        </span>
      {/if}
    </div>

    <div class="flex flex-wrap items-end gap-2">
      <div class="flex min-w-[170px] flex-1 flex-col gap-1">
        <label for="wifi-host-input" class="text-[11.5px] font-medium text-ink-secondary">
          Host / IP
        </label>
        <input
          id="wifi-host-input"
          type="text"
          value={wifiHost}
          oninput={(e) => onChangeWifiHost((e.currentTarget as HTMLInputElement).value)}
          placeholder="Auto-filled via USB"
          autocomplete="off"
          spellcheck="false"
          class="ui-input h-[32px] px-2.5 font-mono"
        />
      </div>

      <div class="flex w-[76px] flex-col gap-1">
        <label for="wifi-port-input" class="text-[11.5px] font-medium text-ink-secondary">
          Port
        </label>
        <input
          id="wifi-port-input"
          type="text"
          inputmode="numeric"
          maxlength={5}
          value={wifiPort}
          oninput={(e) => onChangeWifiPort((e.currentTarget as HTMLInputElement).value)}
          placeholder="5555"
          class="ui-input h-[32px] px-2.5 font-mono tabular-nums"
        />
      </div>

      {#if readyUsbDevice}
        <button
          type="button"
          onclick={onDetectWifiIp}
          disabled={wifiBusy !== null || !adbAvailable}
          title={`Detect Wi-Fi IP from ${readyUsbDevice.model ?? readyUsbDevice.serial}`}
          class="ui-btn-secondary h-[32px]"
        >
          {wifiBusy === 'detect' ? 'Detecting...' : 'Detect IP'}
        </button>
      {/if}

      <button
        type="button"
        onclick={onProbeTcp}
        disabled={wifiBusy !== null || !wifiHost.trim() || parsedWifiPort === null}
        class="ui-btn-secondary h-[32px]"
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
        class="ui-btn-primary h-[32px] px-3 text-[12px]"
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
        class="ui-btn-secondary h-[32px]"
      >
        {wifiBusy === 'tcpip' ? 'Enabling...' : 'Enable TCP/IP'}
      </button>
    </div>

    <p class="text-[11.5px] text-ink-muted">
      Connect via USB and click
      <span class="font-medium text-ink-secondary">Enable TCP/IP</span> to fill this IP
      automatically, then unplug USB and click
      <span class="font-medium text-ink-secondary">Connect Wi-Fi</span>.
    </p>

    {#if wifiNotice}
      <div
        class="flex flex-wrap items-center justify-between gap-2 rounded-md border px-3 py-2 text-[12px] {wifiNotice.tone ===
        'success'
          ? 'border-live-border bg-live-bg text-live'
          : wifiNotice.tone === 'warning'
            ? 'border-warn-border bg-warn-bg text-warn'
            : 'border-danger-border bg-danger-bg text-danger'}"
        role={wifiNotice.tone === 'error' ? 'alert' : 'status'}
      >
        <span>{wifiNotice.text}</span>
        {#if wifiNotice.meta}
          <span class="font-mono text-[11.5px] font-medium tabular-nums">{wifiNotice.meta}</span>
        {/if}
      </div>
    {/if}
  </section>

  <!-- Recording Output Settings -->
  <section class="ui-card flex flex-col gap-3 p-4" aria-labelledby="recording-heading">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <h2 id="recording-heading" class="text-[14px] font-semibold text-ink-primary">
        Recording Output
      </h2>
      <span class="font-mono text-[11.5px] text-ink-muted">mirandro-YYYYMMDD-HHMMSS.mkv</span>
    </div>

    <div class="flex flex-wrap items-end gap-2">
      <div class="flex min-w-[220px] flex-1 flex-col gap-1">
        <label for="record-dir-input" class="text-[11.5px] font-medium text-ink-secondary">
          Output directory
        </label>
        <input
          id="record-dir-input"
          type="text"
          value={customRecordDir}
          disabled={isSessionActive}
          oninput={(e) => onChangeCustomRecordDir((e.currentTarget as HTMLInputElement).value)}
          placeholder={defaultRecordDir ?? 'Default Videos/Mirandro directory'}
          autocomplete="off"
          spellcheck="false"
          class="ui-input h-[32px] px-2.5 font-mono"
        />
      </div>

      {#if customRecordDir.trim().length > 0}
        <button
          type="button"
          disabled={isSessionActive}
          onclick={onResetRecordDir}
          class="ui-btn-secondary h-[32px]"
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
        class="ui-btn-secondary h-[32px] shrink-0"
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
        class="rounded-md border border-danger-border bg-danger-bg px-3 py-2 text-[12px] text-danger"
        role="alert"
      >
        {recordOpenError}
      </div>
    {/if}

    <p class="text-[11.5px] text-ink-muted">
      {#if defaultRecordDir}
        Default folder: <code class="font-mono text-ink-secondary">{defaultRecordDir}</code>.
      {/if}
      Recordings use <code class="font-mono text-ink-secondary">.mkv</code> and finalize cleanly
      via graceful shutdown.
    </p>
  </section>
  <details class="ui-card p-4">
    <summary class="text-sm font-semibold">Engine &amp; Diagnostics</summary>
    <!-- Engine Source -->
    <section class="flex flex-col gap-3 pt-3" aria-labelledby="engine-source-heading">
      <div class="flex flex-wrap items-center justify-between gap-2.5">
        <div class="flex flex-wrap items-center gap-2">
          <h2 id="engine-source-heading" class="text-[14px] font-semibold text-ink-primary">
            Engine Source
          </h2>
          <span
            class="inline-flex items-center gap-1.5 rounded-xs border px-2 py-0.5 text-[11px] font-medium {activeSourceBadge.pill}"
            role="status"
            aria-live="polite"
            aria-label="Active engine source: {activeSourceBadge.label}"
          >
            <span
              class="h-1.5 w-1.5 shrink-0 rounded-full {activeSourceBadge.dot}"
              aria-hidden="true"
            ></span>
            <span>{activeSourceBadge.label}</span>
          </span>
          <span
            class="rounded-xs border border-line-subtle bg-tray px-1.5 py-0.5 text-[11px] font-medium text-ink-secondary"
          >
            {osName}
          </span>
        </div>

        <button
          type="button"
          onclick={onRecheckEngine}
          disabled={recheckingEngine}
          aria-label="Recheck Engine"
          class="ui-btn-secondary"
        >
          {recheckingEngine ? 'Rechecking...' : 'Recheck Engine'}
        </button>
      </div>

      <!-- Binary Resolution Mode -->
      <div class="flex flex-wrap items-center justify-between gap-2.5">
        <span id="engine-preference-label" class="text-[12.5px] text-ink-secondary">
          Binary resolution mode
        </span>
        <div
          role="radiogroup"
          aria-labelledby="engine-preference-label"
          class="ui-segment-track h-[34px]"
        >
          <button
            type="button"
            role="radio"
            aria-checked={activePreference === 'auto'}
            disabled={recheckingEngine}
            onclick={() => onSetEnginePreference('auto')}
            class="ui-segment-btn h-full px-3 py-0"
          >
            Built-in Engine
          </button>
          <button
            type="button"
            role="radio"
            aria-checked={activePreference === 'system_path'}
            disabled={recheckingEngine}
            onclick={() => onSetEnginePreference('system_path')}
            class="ui-segment-btn h-full px-3 py-0"
          >
            System PATH
          </button>
        </div>
      </div>

      <!-- Detected Binaries -->
      <div class="divide-y divide-line-subtle border-t border-line-subtle pt-1 text-[12px]">
        <div class="flex flex-wrap items-center justify-between gap-2 py-2">
          <div class="flex items-center gap-2">
            <span
              class="h-1.5 w-1.5 shrink-0 rounded-full {depsLoading && !engineStatus && !deps
                ? 'bg-ink-muted'
                : scrcpyAvailable
                  ? 'bg-live'
                  : 'bg-danger'}"
              aria-hidden="true"
            ></span>
            <span class="font-mono font-medium text-ink-primary">scrcpy</span>
            <span class="font-mono text-ink-secondary tabular-nums">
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
              class="max-w-[320px] truncate font-mono text-[11.5px] text-ink-muted"
              title={engineStatus.scrcpyPath}
            >
              {engineStatus.scrcpyPath}
            </span>
          {/if}
        </div>

        <div class="flex flex-wrap items-center justify-between gap-2 py-2">
          <div class="flex items-center gap-2">
            <span
              class="h-1.5 w-1.5 shrink-0 rounded-full {depsLoading && !engineStatus && !deps
                ? 'bg-ink-muted'
                : adbAvailable
                  ? 'bg-live'
                  : 'bg-danger'}"
              aria-hidden="true"
            ></span>
            <span class="font-mono font-medium text-ink-primary">adb</span>
            <span class="font-mono text-ink-secondary tabular-nums">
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
              class="max-w-[320px] truncate font-mono text-[11.5px] text-ink-muted"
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
          class="rounded-md border border-warn-border bg-warn-bg px-3 py-2 text-[12px] text-warn"
          role="status"
        >
          Bundled fallback: {engineStatus.fallbackReason}
        </div>
      {/if}

      <!-- Unavailable / IPC Error Banner -->
      {#if engineStatus?.activeSource === 'unavailable' && engineStatus.errorMessage}
        <div
          class="space-y-1.5 rounded-md border border-danger-border bg-danger-bg px-3 py-2 text-[12px] text-danger"
          role="alert"
        >
          <p>{engineStatus.errorMessage}</p>
          <p class="text-[11.5px]">
            Install on PATH and click Recheck Engine:
            <code
              class="ml-1 rounded-xs border border-line-subtle bg-card px-1.5 py-0.5 font-mono text-[11px] text-ink-primary"
            >
              {installHint}
            </code>
          </p>
        </div>
      {:else if combinedEngineError}
        <div
          class="rounded-md border border-danger-border bg-danger-bg px-3 py-2 text-[12px] text-danger"
          role="alert"
        >
          {combinedEngineError}
        </div>
      {:else if missingDeps}
        <div
          class="rounded-md border border-warn-border bg-warn-bg px-3 py-2 text-[12px] text-warn"
          role="status"
        >
          Install missing tools and click Recheck Engine:
          <code
            class="ml-1.5 rounded-xs border border-line-subtle bg-card px-1.5 py-0.5 font-mono text-[11px] text-ink-primary"
          >
            {installHint}
          </code>
        </div>
      {/if}
    </section>
  </details>
</div>
