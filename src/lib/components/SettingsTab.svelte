<script lang="ts">
  import { invoke } from '@tauri-apps/api/core';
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
    defaultScreenshotsDir: string | null;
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
    resetting: boolean;
    onResetConnection: () => void;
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
    defaultScreenshotsDir,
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
    resetting,
    onResetConnection,
    onRecheckEngine,
  }: Props = $props();

  const THEME_OPTIONS: { id: ThemePreference; label: string }[] = [
    { id: 'system', label: 'System' },
    { id: 'day', label: 'Day' },
    { id: 'night', label: 'Night' },
  ];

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

  const engines = [['auto', 'Built-in Engine'], ['system_path', 'System PATH']] as const;
  let choosing = $state(false);
  let pickerError = $state(false);
  let busy = $derived(wifiBusy !== null);
  let validTarget = $derived(wifiHost.trim() && parsedWifiPort !== null);

  async function chooseFolder() {
    choosing = true;
    pickerError = false;
    try {
      const folder = await invoke<string | null>('pick_save_folder');
      if (folder && !isSessionActive) onChangeCustomRecordDir(folder);
    } catch {
      pickerError = true;
    } finally {
      choosing = false;
    }
  }
</script>

<div class="secondary-grid" id="panel-settings" role="tabpanel" aria-labelledby="tab-settings">
  <section class="ui-card bento">
    <div class="flex items-center justify-between">
      <h2>Wireless Setup</h2>
      <span class="text-xs text-ink-muted">{readyUsbDevice ? 'USB ready' : 'USB disconnected'}</span>
    </div>
    <div class="flex items-end gap-2 text-xs text-ink-muted">
      <label class="min-w-0 flex-1">Phone IP
        <input id="wifi-host-input" class="ui-input mt-1 block h-8 w-full px-3" value={wifiHost}
          oninput={(e) => onChangeWifiHost(e.currentTarget.value)} disabled={busy}
          placeholder="Detect or enter IP" autocomplete="off" spellcheck="false" />
      </label>
      <label class="w-20">Port
        <input class="ui-input mt-1 block h-8 w-full px-3" value={wifiPort} inputmode="numeric"
          maxlength={5} oninput={(e) => onChangeWifiPort(e.currentTarget.value)} disabled={busy}
          aria-invalid={parsedWifiPort === null} />
      </label>
    </div>
    <div class="flex flex-wrap gap-2">
      <button class="pill" onclick={onDetectWifiIp} disabled={busy || !adbAvailable || !readyUsbDevice}>
        {wifiBusy === 'detect' ? 'Detecting…' : 'Detect IP'}
      </button>
      <button class="pill" onclick={onEnableTcpip} disabled={busy || !adbAvailable || !readyUsbDevice || parsedWifiPort === null}>
        {wifiBusy === 'tcpip' ? 'Enabling…' : 'Enable Wi-Fi'}
      </button>
      <button class="ui-btn-primary" onclick={onConnectWifi} disabled={busy || !adbAvailable || !validTarget}>
        {wifiBusy === 'connect' ? 'Connecting…' : 'Connect Wi-Fi'}
      </button>
    </div>
    {#if parsedWifiPort === null}
      <p role="alert">Enter a port from 1 to 65535.</p>
    {:else if wifiNotice}
      <p role="status" class:text-danger={wifiNotice.tone === 'error'} class:text-live={wifiNotice.tone === 'success'}>
        {wifiNotice.text} {wifiNotice.meta ?? ''}
      </p>
    {/if}
  </section>

  <section class="ui-card bento">
    <h2>Save Folder</h2>
    <div class="grid gap-1 text-xs">
      {#if customRecordDir}
        <span class="text-ink-muted">Screenshots and recordings</span>
        <span class="truncate" title={customRecordDir}>{customRecordDir}</span>
      {:else}
        {#each [['Screenshots', defaultScreenshotsDir], ['Recordings', defaultRecordDir]] as [label, path]}
          <div class="flex items-center justify-between gap-3">
            <span class="text-ink-muted">{label}</span>
            <button class="truncate underline" title={path ?? undefined} disabled={openingFolder || !path}
              onclick={() => path && onOpenRecordFolder(path)}>{path ?? 'Unavailable'}</button>
          </div>
        {/each}
      {/if}
    </div>
    <div class="flex flex-wrap gap-2">
      <button class="pill" onclick={chooseFolder} disabled={choosing || isSessionActive}>Choose Folder</button>
      {#if customRecordDir}
        <button class="pill" disabled={openingFolder} onclick={() => onOpenRecordFolder(customRecordDir)}>Open</button>
        <button class="pill" disabled={choosing || isSessionActive} onclick={onResetRecordDir}>Use Defaults</button>
      {/if}
    </div>
    {#if pickerError || recordOpenError}<p role="alert">{recordOpenError ?? 'Could not open the folder picker.'}</p>{/if}
  </section>

  <section class="ui-card bento">
    <h2>Appearance</h2>
    <div class="choices presets appearance" role="radiogroup" aria-label="Appearance">
      {#each THEME_OPTIONS as option}
        <label>
          <input type="radio" name="theme" checked={themePreference === option.id}
            onchange={() => onSetThemePreference(option.id)} />
          {option.label}
        </label>
      {/each}
    </div>
  </section>

  <details class="ui-card diagnostics">
    <summary>Engine &amp; Diagnostics</summary>
    <div class="mt-3 grid gap-3">
      <div class="choices presets engines" role="radiogroup" aria-label="Engine">
        {#each engines as [id, label]}
          <label>
            <input type="radio" name="engine" checked={activePreference === id} disabled={recheckingEngine}
              onchange={() => onSetEnginePreference(id)} />
            {label}
          </label>
        {/each}
      </div>
      <div class="flex flex-wrap items-center justify-between gap-2">
        <span>{osName} · {engineStatus?.activeSource === 'bundled' ? 'Built-in Engine'
          : engineStatus?.activeSource === 'system_path' ? 'System PATH'
          : depsLoading || recheckingEngine ? 'Checking…' : 'Unavailable'}</span>
        <button class="pill" disabled={recheckingEngine} onclick={onRecheckEngine}>
          {recheckingEngine ? 'Checking…' : 'Recheck Engine'}
        </button>
      </div>
      <dl class="grid grid-cols-[auto_1fr] gap-2 text-xs tabular-nums">
        <dt>scrcpy</dt><dd>{scrcpyAvailable ? scrcpyVersion ?? 'Available' : 'Unavailable'}</dd>
        <dt>adb</dt><dd>{adbAvailable ? adbVersion ?? 'Available' : 'Unavailable'}</dd>
      </dl>
      {#if engineStatus?.fallbackReason}<p role="status">{engineStatus.fallbackReason}</p>{/if}
      {#if combinedEngineError || engineStatus?.errorMessage}
        <p role="alert">{combinedEngineError ?? engineStatus?.errorMessage}</p>
      {/if}
      {#if missingDeps}<code>{installHint}</code>{/if}
      <button class="pill justify-self-start" disabled={resetting} onclick={onResetConnection}>
        {resetting ? 'Resetting...' : 'Reset Connection'}
      </button>
      <button class="pill justify-self-start" disabled={busy || !validTarget} onclick={onProbeTcp}>
        {wifiBusy === 'probe' ? 'Testing…' : 'Test Wi-Fi'}
      </button>
    </div>
  </details>
</div>
