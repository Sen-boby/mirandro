<script lang="ts">
  import type { AdbDevice, DependencyStatus, WifiNotice } from '../types';

  interface Props {
    deps: DependencyStatus | null;
    depsLoading: boolean;
    depsError: string | null;
    missingDeps: boolean;
    installHint: string;
    osName: string;
    wifiHost: string;
    wifiPort: string;
    parsedWifiPort: number | null;
    wifiBusy: 'probe' | 'connect' | 'tcpip' | null;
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
    onChangeCustomRecordDir: (value: string) => void;
    onResetRecordDir: () => void;
    onOpenRecordFolder: (path: string) => void;
    onRecheckDeps: () => void;
  }

  let {
    deps,
    depsLoading,
    depsError,
    missingDeps,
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
    onChangeCustomRecordDir,
    onResetRecordDir,
    onOpenRecordFolder,
    onRecheckDeps,
  }: Props = $props();

  let activeRecordDir = $derived(customRecordDir.trim() || defaultRecordDir);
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
            !deps?.adb_found ||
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
            !deps?.adb_found ||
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

  <!-- System Dependencies -->
  <section
    class="rounded-lg border border-white/[0.08] bg-surface-elevated"
    aria-labelledby="deps-heading"
  >
    <div class="flex items-center justify-between gap-3 border-b border-white/[0.08] px-4 py-2.5">
      <div class="flex items-center gap-2">
        <h2 id="deps-heading" class="text-sm font-medium text-zinc-100">System Dependencies</h2>
        <span
          class="rounded-md border border-white/[0.08] bg-surface-card px-2 py-0.5 text-[11px] text-zinc-400"
        >
          {osName}
        </span>
      </div>

      <button
        type="button"
        onclick={onRecheckDeps}
        disabled={depsLoading}
        aria-label="Recheck system dependencies"
        class="inline-flex items-center gap-1.5 rounded-md border border-white/[0.08] bg-surface-card px-2.5 py-1 text-xs font-medium text-zinc-300 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
      >
        {depsLoading ? 'Checking...' : 'Recheck'}
      </button>
    </div>

    <div class="flex flex-wrap items-center gap-x-6 gap-y-2 px-4 py-3 text-xs">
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
          {installHint}
        </code>
      </div>
    {/if}
  </section>
</div>
