<script lang="ts">
  import type {
    AdbDevice,
    MirrorMode,
    QualityPreset,
    ScreenshotNotice,
    SessionSnapshot,
  } from '../types';

  interface Props {
    devices: AdbDevice[];
    devicesLoading: boolean;
    devicesError: string | null;
    selectedSerial: string | null;
    adbFound: boolean;
    quality: QualityPreset;
    customMaxSize: string;
    customBitRate: string;
    customMaxFps: string;
    customValidationError: string | null;
    mirrorMode: MirrorMode;
    turnScreenOff: boolean;
    stayAwake: boolean;
    audioEnabled: boolean;
    cameraAudio: boolean;
    recordEnabled: boolean;
    effectiveRecordDir: string | null;
    session: SessionSnapshot;
    sessionBusy: boolean;
    sessionActionError: string | null;
    effectiveTargetLabel: string | null;
    canStartMirror: boolean;
    canTakeScreenshot: boolean;
    screenshotBusy: boolean;
    screenshotNotice: ScreenshotNotice | null;
    lastScreenshotPath: string | null;
    openingFolder: boolean;
    screenshotOpenError: string | null;
    onRefreshDevices: () => void;
    onSelectSerial: (serial: string | null) => void;
    onSelectQuality: (preset: QualityPreset) => void;
    onSelectMirrorMode: (mode: MirrorMode) => void;
    onChangeCustomMaxSize: (value: string) => void;
    onChangeCustomBitRate: (value: string) => void;
    onChangeCustomMaxFps: (value: string) => void;
    onToggleTurnScreenOff: () => void;
    onToggleStayAwake: () => void;
    onToggleAudio: () => void;
    onToggleCameraAudio: () => void;
    onToggleRecord: () => void;
    onStartMirror: () => void;
    onStopMirror: () => void;
    onTakeScreenshot: () => void;
    onOpenFolder: (path: string) => void;
    onOpenAdvanced: () => void;
  }

  let {
    devices,
    devicesLoading,
    devicesError,
    selectedSerial,
    adbFound,
    quality,
    customMaxSize,
    customBitRate,
    customMaxFps,
    customValidationError,
    mirrorMode,
    turnScreenOff,
    stayAwake,
    audioEnabled,
    cameraAudio,
    recordEnabled,
    effectiveRecordDir,
    session,
    sessionBusy,
    sessionActionError,
    effectiveTargetLabel,
    canStartMirror,
    canTakeScreenshot,
    screenshotBusy,
    screenshotNotice,
    lastScreenshotPath,
    openingFolder,
    screenshotOpenError,
    onRefreshDevices,
    onSelectSerial,
    onSelectQuality,
    onSelectMirrorMode,
    onChangeCustomMaxSize,
    onChangeCustomBitRate,
    onChangeCustomMaxFps,
    onToggleTurnScreenOff,
    onToggleStayAwake,
    onToggleAudio,
    onToggleCameraAudio,
    onToggleRecord,
    onStartMirror,
    onStopMirror,
    onTakeScreenshot,
    onOpenFolder,
    onOpenAdvanced,
  }: Props = $props();

  interface PresetOption {
    id: QualityPreset;
    label: string;
    detail: string;
  }

  interface ModeOption {
    id: MirrorMode;
    label: string;
    detail: string;
  }

  const QUALITY_PRESETS: PresetOption[] = [
    { id: 'saver', label: 'Saver', detail: '960p · 2M · 30fps' },
    { id: 'balanced', label: 'Balanced', detail: '1080p · 3M · 60fps' },
    { id: 'sharp', label: 'Sharp', detail: '1600p · 6M · 60fps' },
    { id: 'custom', label: 'Custom', detail: 'Manual limits' },
  ];

  const MIRROR_MODES: ModeOption[] = [
    { id: 'display', label: 'Display', detail: 'Device screen' },
    { id: 'camera_front', label: 'Front Camera', detail: 'Android 12+' },
    { id: 'camera_back', label: 'Back Camera', detail: 'Android 12+' },
  ];

  let isSessionActive = $derived(
    session.status === 'connecting' || session.status === 'live'
  );
  let isCameraMode = $derived(mirrorMode !== 'display');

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

  function basename(path: string): string {
    const normalized = path.replace(/\\/g, '/');
    const idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.slice(idx + 1) : path;
  }
</script>

<div
  id="panel-control"
  role="tabpanel"
  aria-labelledby="tab-control"
  class="flex flex-col gap-4"
>
  <!-- Devices Card -->
  <section
    class="rounded-lg border border-white/[0.08] bg-surface-elevated"
    aria-labelledby="devices-heading"
  >
    <div class="flex items-center justify-between gap-4 border-b border-white/[0.08] px-4 py-2.5">
      <div class="flex items-center gap-2">
        <h2 id="devices-heading" class="text-sm font-medium text-zinc-100">Devices</h2>
        <span
          class="rounded-md border border-white/[0.08] bg-surface-card px-2 py-0.5 text-[11px] font-medium text-zinc-400 tabular-nums"
        >
          {devices.length}
        </span>
      </div>

      <div class="flex items-center gap-2">
        <button
          type="button"
          onclick={onOpenAdvanced}
          class="rounded-md border border-white/[0.08] bg-surface-card px-2.5 py-1 text-xs font-medium text-zinc-300 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60"
        >
          Wi-Fi Setup
        </button>

        <button
          type="button"
          onclick={onRefreshDevices}
          disabled={devicesLoading || !adbFound}
          aria-label="Refresh ADB devices"
          class="inline-flex items-center gap-1.5 rounded-md border border-white/[0.1] bg-surface-card px-2.5 py-1 text-xs font-medium text-zinc-200 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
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
    </div>

    <div class="p-3.5">
      {#if devicesError}
        <div
          class="rounded-md border border-rose-500/25 bg-rose-500/10 px-3 py-2 text-xs text-rose-200"
          role="alert"
        >
          {devicesError}
        </div>
      {:else if devices.length === 0}
        <div
          class="rounded-md border border-dashed border-white/[0.1] bg-surface-card/40 px-4 py-3.5 text-center text-xs text-zinc-400"
        >
          {#if devicesLoading}
            Scanning ADB devices...
          {:else}
            No ADB devices found. Plug in an Android phone over USB or configure Wi-Fi in the
            Advanced tab.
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
              onclick={() => onSelectSerial(isSelected ? null : device.serial)}
              class="flex w-full items-center justify-between gap-3 rounded-md border px-3 py-2 text-left transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-60 {isSelected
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
  </section>

  <!-- Mirror Settings & Recording Card -->
  <section
    class="rounded-lg border border-white/[0.08] bg-surface-elevated"
    aria-labelledby="mirror-heading"
  >
    <div class="flex flex-wrap items-center justify-between gap-2 border-b border-white/[0.08] px-4 py-2.5">
      <h2 id="mirror-heading" class="text-sm font-medium text-zinc-100">Mirror &amp; Recording</h2>

      <div class="flex items-center gap-2">
        <!-- Quick Screenshot Button -->
        <button
          type="button"
          onclick={onTakeScreenshot}
          disabled={!canTakeScreenshot || screenshotBusy}
          title={canTakeScreenshot
            ? 'Capture full-resolution PNG screenshot'
            : 'Select an authorized ADB device first'}
          class="inline-flex items-center gap-1.5 rounded-md border border-white/[0.1] bg-surface-card px-2.5 py-1 text-xs font-medium text-zinc-200 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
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
              d="M4 7h3l2-2h6l2 2h3a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V8a1 1 0 0 1 1-1Z"
            />
            <circle cx="12" cy="13" r="3.5" />
          </svg>
          <span>{screenshotBusy ? 'Saving...' : 'Screenshot'}</span>
        </button>

        <!-- Prominent Record Toggle -->
        <button
          type="button"
          role="switch"
          aria-checked={recordEnabled}
          disabled={isSessionActive}
          onclick={onToggleRecord}
          title={effectiveRecordDir
            ? `Save timestamped .mkv recording to ${effectiveRecordDir}`
            : 'Record mirror session to timestamped .mkv file'}
          class="inline-flex items-center gap-2 rounded-md border px-3 py-1 text-xs font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-rose-400/60 disabled:cursor-not-allowed disabled:opacity-60 {recordEnabled ||
          session.is_recording
            ? 'border-rose-500/45 bg-rose-500/20 text-rose-100 hover:bg-rose-500/25'
            : 'border-white/[0.1] bg-surface-card text-zinc-300 hover:bg-surface-hover'}"
        >
          <span
            class="h-2 w-2 rounded-full {session.is_recording
              ? 'bg-rose-400 animate-pulse motion-reduce:animate-none'
              : recordEnabled
                ? 'bg-rose-400'
                : 'bg-zinc-500'}"
            aria-hidden="true"
          ></span>
          <span>
            {session.is_recording
              ? 'Recording (.mkv)'
              : recordEnabled
                ? 'Record Armed (.mkv)'
                : 'Record'}
          </span>
        </button>
      </div>
    </div>

    <div class="flex flex-col gap-4 p-4">
      <!-- Video Source (Display / Camera Mirroring) -->
      <div class="space-y-2">
        <div class="flex items-center justify-between gap-2">
          <span class="block text-xs font-medium text-zinc-300">Video Source</span>
          {#if isCameraMode}
            <span class="text-[11px] text-zinc-500">
              Uses <code class="font-mono text-zinc-400">--video-source=camera</code>
            </span>
          {/if}
        </div>
        <div
          class="grid grid-cols-3 gap-2"
          role="radiogroup"
          aria-label="Mirror video source"
        >
          {#each MIRROR_MODES as option (option.id)}
            {@const active = mirrorMode === option.id}
            <button
              type="button"
              role="radio"
              aria-checked={active}
              disabled={isSessionActive}
              onclick={() => onSelectMirrorMode(option.id)}
              class="flex flex-col items-start rounded-md border px-3 py-2 text-left transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-60 {active
                ? 'border-emerald-500/45 bg-emerald-500/[0.1] text-zinc-50'
                : 'border-white/[0.08] bg-surface-card text-zinc-300 hover:bg-surface-hover'}"
            >
              <span class="text-xs font-medium">{option.label}</span>
              <span class="mt-0.5 text-[11px] text-zinc-400">{option.detail}</span>
            </button>
          {/each}
        </div>
      </div>

      <!-- Quality Presets -->
      <div class="space-y-2">
        <span class="block text-xs font-medium text-zinc-300">Quality Preset</span>
        <div
          class="grid grid-cols-2 gap-2 sm:grid-cols-4"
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
              onclick={() => onSelectQuality(option.id)}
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

        {#if quality === 'custom'}
          <div class="rounded-md border border-white/[0.08] bg-surface-card/60 p-3">
            <div class="grid grid-cols-1 gap-3 sm:grid-cols-3">
              <label class="flex flex-col gap-1">
                <span class="text-[11px] font-medium text-zinc-300">
                  Max Resolution <span class="text-zinc-500">(px, 0 = native)</span>
                </span>
                <input
                  type="text"
                  inputmode="numeric"
                  value={customMaxSize}
                  disabled={isSessionActive}
                  oninput={(e) =>
                    onChangeCustomMaxSize((e.currentTarget as HTMLInputElement).value)}
                  placeholder="1280"
                  aria-label="Custom max resolution"
                  class="rounded-md border border-white/[0.1] bg-surface-base px-2.5 py-1.5 font-mono text-xs text-zinc-100 tabular-nums placeholder:text-zinc-500 focus:border-emerald-400/60 focus:outline-none focus:ring-1 focus:ring-emerald-400/40 disabled:cursor-not-allowed disabled:opacity-60"
                />
              </label>

              <label class="flex flex-col gap-1">
                <span class="text-[11px] font-medium text-zinc-300">
                  Video Bitrate <span class="text-zinc-500">(e.g. 4M, 8000K)</span>
                </span>
                <input
                  type="text"
                  value={customBitRate}
                  disabled={isSessionActive}
                  oninput={(e) =>
                    onChangeCustomBitRate((e.currentTarget as HTMLInputElement).value)}
                  placeholder="4M"
                  autocomplete="off"
                  spellcheck="false"
                  aria-label="Custom video bitrate"
                  class="rounded-md border border-white/[0.1] bg-surface-base px-2.5 py-1.5 font-mono text-xs text-zinc-100 tabular-nums placeholder:text-zinc-500 focus:border-emerald-400/60 focus:outline-none focus:ring-1 focus:ring-emerald-400/40 disabled:cursor-not-allowed disabled:opacity-60"
                />
              </label>

              <label class="flex flex-col gap-1">
                <span class="text-[11px] font-medium text-zinc-300">
                  Max FPS <span class="text-zinc-500">(1–240)</span>
                </span>
                <input
                  type="text"
                  inputmode="numeric"
                  value={customMaxFps}
                  disabled={isSessionActive}
                  oninput={(e) =>
                    onChangeCustomMaxFps((e.currentTarget as HTMLInputElement).value)}
                  placeholder="60"
                  aria-label="Custom max FPS"
                  class="rounded-md border border-white/[0.1] bg-surface-base px-2.5 py-1.5 font-mono text-xs text-zinc-100 tabular-nums placeholder:text-zinc-500 focus:border-emerald-400/60 focus:outline-none focus:ring-1 focus:ring-emerald-400/40 disabled:cursor-not-allowed disabled:opacity-60"
                />
              </label>
            </div>

            {#if customValidationError}
              <p class="mt-2 text-[11px] text-amber-300" role="alert">
                {customValidationError}
              </p>
            {/if}
          </div>
        {/if}
      </div>

      <!-- Core Toggles -->
      <div class="grid grid-cols-1 gap-2 sm:grid-cols-3">
        <button
          type="button"
          role="switch"
          aria-checked={!isCameraMode && turnScreenOff}
          disabled={isSessionActive || isCameraMode}
          onclick={onToggleTurnScreenOff}
          class="flex items-center justify-between gap-3 rounded-md border border-white/[0.08] bg-surface-card px-3 py-2 text-left transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
        >
          <div>
            <span class="block text-xs font-medium text-zinc-100">Turn screen off</span>
            <span class="block text-[11px] text-zinc-500">
              {isCameraMode ? 'Display mode only' : 'Dim device display'}
            </span>
          </div>
          <span
            class="relative inline-flex h-5 w-9 shrink-0 items-center rounded-full border transition-colors motion-reduce:transition-none {!isCameraMode &&
            turnScreenOff
              ? 'border-emerald-400/50 bg-emerald-500/30'
              : 'border-white/[0.12] bg-surface-base'}"
            aria-hidden="true"
          >
            <span
              class="inline-block h-3.5 w-3.5 transform rounded-full transition-transform motion-reduce:transition-none {!isCameraMode &&
              turnScreenOff
                ? 'translate-x-4 bg-emerald-300'
                : 'translate-x-0.5 bg-zinc-400'}"
            ></span>
          </span>
        </button>

        <button
          type="button"
          role="switch"
          aria-checked={!isCameraMode && stayAwake}
          disabled={isSessionActive || isCameraMode}
          onclick={onToggleStayAwake}
          class="flex items-center justify-between gap-3 rounded-md border border-white/[0.08] bg-surface-card px-3 py-2 text-left transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
        >
          <div>
            <span class="block text-xs font-medium text-zinc-100">Stay awake</span>
            <span class="block text-[11px] text-zinc-500">
              {isCameraMode ? 'Display mode only' : 'Keep awake plugged in'}
            </span>
          </div>
          <span
            class="relative inline-flex h-5 w-9 shrink-0 items-center rounded-full border transition-colors motion-reduce:transition-none {!isCameraMode &&
            stayAwake
              ? 'border-emerald-400/50 bg-emerald-500/30'
              : 'border-white/[0.12] bg-surface-base'}"
            aria-hidden="true"
          >
            <span
              class="inline-block h-3.5 w-3.5 transform rounded-full transition-transform motion-reduce:transition-none {!isCameraMode &&
              stayAwake
                ? 'translate-x-4 bg-emerald-300'
                : 'translate-x-0.5 bg-zinc-400'}"
            ></span>
          </span>
        </button>

        <button
          type="button"
          role="switch"
          aria-checked={!isCameraMode && audioEnabled}
          disabled={isSessionActive || isCameraMode}
          onclick={onToggleAudio}
          class="flex items-center justify-between gap-3 rounded-md border border-white/[0.08] bg-surface-card px-3 py-2 text-left transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
        >
          <div>
            <span class="block text-xs font-medium text-zinc-100">Audio</span>
            <span class="block text-[11px] text-zinc-500">
              {isCameraMode ? 'Display mode only' : 'Forward phone audio'}
            </span>
          </div>
          <span
            class="relative inline-flex h-5 w-9 shrink-0 items-center rounded-full border transition-colors motion-reduce:transition-none {!isCameraMode &&
            audioEnabled
              ? 'border-emerald-400/50 bg-emerald-500/30'
              : 'border-white/[0.12] bg-surface-base'}"
            aria-hidden="true"
          >
            <span
              class="inline-block h-3.5 w-3.5 transform rounded-full transition-transform motion-reduce:transition-none {!isCameraMode &&
              audioEnabled
                ? 'translate-x-4 bg-emerald-300'
                : 'translate-x-0.5 bg-zinc-400'}"
            ></span>
          </span>
        </button>
      </div>

      {#if isCameraMode}
        <button
          type="button"
          role="switch"
          aria-checked={cameraAudio}
          disabled={isSessionActive}
          onclick={onToggleCameraAudio}
          class="flex items-center justify-between gap-3 rounded-md border border-white/[0.08] bg-surface-card px-3 py-2.5 text-left transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-60"
        >
          <div>
            <span class="block text-xs font-medium text-zinc-100">Camera Mic Audio</span>
            <span class="block text-[11px] text-zinc-500">
              Muted by default to prevent speaker feedback. Use headphones if enabled.
            </span>
          </div>
          <span
            class="relative inline-flex h-5 w-9 shrink-0 items-center rounded-full border transition-colors motion-reduce:transition-none {cameraAudio
              ? 'border-emerald-400/50 bg-emerald-500/30'
              : 'border-white/[0.12] bg-surface-base'}"
            aria-hidden="true"
          >
            <span
              class="inline-block h-3.5 w-3.5 transform rounded-full transition-transform motion-reduce:transition-none {cameraAudio
                ? 'translate-x-4 bg-emerald-300'
                : 'translate-x-0.5 bg-zinc-400'}"
            ></span>
          </span>
        </button>
      {/if}

      <!-- Recording Status Line -->
      {#if session.is_recording && session.recording_path}
        <div
          class="flex flex-wrap items-center justify-between gap-2 rounded-md border border-rose-500/30 bg-rose-500/10 px-3 py-2 text-xs text-rose-200"
          role="status"
        >
          <span class="flex items-center gap-2">
            <span
              class="h-2 w-2 rounded-full bg-rose-400 animate-pulse motion-reduce:animate-none"
            ></span>
            Recording to
            <code class="font-mono text-[11px] text-rose-100" title={session.recording_path}>
              {basename(session.recording_path)}
            </code>
          </span>
          <span class="text-[11px] text-rose-300/80">Stop cleanly to finalize file</span>
        </div>
      {:else if !isSessionActive && session.recording_path && session.status === 'idle'}
        <div
          class="flex flex-wrap items-center justify-between gap-2 rounded-md border border-emerald-500/25 bg-emerald-500/10 px-3 py-2 text-xs text-emerald-200"
          role="status"
        >
          <span class="truncate" title={session.recording_path}>
            Saved recording:
            <code class="ml-1 font-mono text-[11px] text-emerald-100">
              {basename(session.recording_path)}
            </code>
          </span>
          <button
            type="button"
            onclick={onOpenAdvanced}
            class="shrink-0 text-[11px] font-medium text-emerald-300 underline-offset-2 hover:underline"
          >
            Output folder
          </button>
        </div>
      {:else if recordEnabled && effectiveRecordDir}
        <div
          class="flex items-center justify-between gap-2 rounded-md border border-white/[0.06] bg-surface-card/50 px-3 py-1.5 text-[11px] text-zinc-400"
        >
          <span class="truncate" title={effectiveRecordDir}>
            Recording folder:
            <code class="ml-1 font-mono text-zinc-300">{effectiveRecordDir}</code>
          </span>
          <button
            type="button"
            onclick={onOpenAdvanced}
            class="shrink-0 text-zinc-300 underline-offset-2 hover:text-zinc-100 hover:underline"
          >
            Change
          </button>
        </div>
      {/if}

      {#if screenshotNotice}
        {@const revealTarget = screenshotNotice.path ?? lastScreenshotPath}
        <div
          class="flex flex-wrap items-center justify-between gap-2 rounded-md border px-3 py-2 text-xs {screenshotNotice.tone ===
          'success'
            ? 'border-emerald-500/25 bg-emerald-500/10 text-emerald-200'
            : 'border-rose-500/25 bg-rose-500/10 text-rose-200'}"
          role={screenshotNotice.tone === 'error' ? 'alert' : 'status'}
        >
          <span class="min-w-0 flex-1 truncate" title={revealTarget ?? screenshotNotice.text}>
            {screenshotNotice.text}
          </span>
          {#if screenshotNotice.tone === 'success' && revealTarget}
            <button
              type="button"
              onclick={() => onOpenFolder(revealTarget)}
              disabled={openingFolder}
              class="inline-flex shrink-0 items-center gap-1.5 rounded-md border border-emerald-400/35 bg-surface-base/60 px-2.5 py-1 text-[11px] font-medium text-emerald-100 transition-colors hover:bg-surface-base focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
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
          {/if}
        </div>
      {/if}

      {#if screenshotOpenError}
        <div
          class="rounded-md border border-rose-500/25 bg-rose-500/10 px-3 py-2 text-xs text-rose-200"
          role="alert"
        >
          {screenshotOpenError}
        </div>
      {/if}
    </div>

    <!-- Primary Action Bar -->
    <div
      class="flex flex-wrap items-center justify-between gap-4 border-t border-white/[0.08] bg-surface-card/50 px-4 py-3"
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
            Select a ready device or enter a Wi-Fi host in Advanced to start mirroring.
          </p>
        {/if}
      </div>

      {#if isSessionActive}
        <button
          type="button"
          onclick={onStopMirror}
          disabled={sessionBusy}
          class="inline-flex items-center gap-2 rounded-md border border-rose-500/40 bg-rose-500/20 px-4 py-2 text-xs font-semibold text-rose-100 transition-colors hover:bg-rose-500/30 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-rose-400/60 disabled:cursor-not-allowed disabled:opacity-50"
        >
          <span class="h-2 w-2 rounded-sm bg-rose-300"></span>
          <span>{sessionBusy ? 'Stopping...' : session.is_recording ? 'Stop & Save' : 'Stop'}</span>
        </button>
      {:else}
        <button
          type="button"
          onclick={onStartMirror}
          disabled={!canStartMirror}
          class="inline-flex items-center gap-2 rounded-md border px-4 py-2 text-xs font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 disabled:cursor-not-allowed disabled:opacity-45 {recordEnabled
            ? 'border-rose-400/45 bg-rose-500/20 text-rose-100 hover:bg-rose-500/30 focus-visible:ring-rose-400/60'
            : 'border-emerald-400/40 bg-emerald-500/20 text-emerald-100 hover:bg-emerald-500/30 focus-visible:ring-emerald-400/60'}"
        >
          <span
            class="h-2 w-2 rounded-full {recordEnabled ? 'bg-rose-300' : 'bg-emerald-300'}"
          ></span>
          <span>
            {sessionBusy
              ? 'Starting...'
              : recordEnabled
                ? 'Start & Record'
                : isCameraMode
                  ? 'Start Camera'
                  : 'Start Mirror'}
          </span>
        </button>
      {/if}
    </div>
  </section>
</div>
