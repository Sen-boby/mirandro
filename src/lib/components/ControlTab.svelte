<script lang="ts">
  import type {
    AdbDevice,
    CameraRotation,
    DeviceBrightness,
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
    cameraRotation: CameraRotation;
    cameraFlip: boolean;
    orientationBusy: boolean;
    hasReadyDevice: boolean;
    deviceBrightness: DeviceBrightness | null;
    brightnessPercent: number;
    brightnessLoading: boolean;
    brightnessUpdating: boolean;
    brightnessError: string | null;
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
    onSelectCameraRotation: (rotation: CameraRotation) => void;
    onToggleCameraFlip: () => void;
    onChangeBrightness: (percent: number) => void;
    onSetBrightnessAuto: () => void;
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
    cameraRotation,
    cameraFlip,
    orientationBusy,
    hasReadyDevice,
    deviceBrightness,
    brightnessPercent,
    brightnessLoading,
    brightnessUpdating,
    brightnessError,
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
    onSelectCameraRotation,
    onToggleCameraFlip,
    onChangeBrightness,
    onSetBrightnessAuto,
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

  const CAMERA_ROTATIONS: CameraRotation[] = [0, 90, 180, 270];

  let isSessionActive = $derived(
    session.status === 'connecting' || session.status === 'live'
  );
  let isCameraMode = $derived(mirrorMode !== 'display');
  let orientationControlsDisabled = $derived(
    orientationBusy || (isSessionActive && sessionBusy)
  );
  let brightnessDisabled = $derived(turnScreenOff || !hasReadyDevice || brightnessLoading);
  let brightnessAutoActive = $derived(Boolean(deviceBrightness?.autoMode));
  let brightnessInputDraft = $state<string | null>(null);

  let brightnessNumericValue = $derived(
    brightnessInputDraft !== null ? brightnessInputDraft : String(brightnessPercent)
  );

  function handleCameraRotationKeydown(event: KeyboardEvent, current: CameraRotation) {
    if (orientationControlsDisabled) {
      return;
    }
    const idx = CAMERA_ROTATIONS.indexOf(current);
    if (idx < 0) {
      return;
    }
    if (event.key === 'ArrowRight' || event.key === 'ArrowDown') {
      event.preventDefault();
      const next = CAMERA_ROTATIONS[(idx + 1) % CAMERA_ROTATIONS.length];
      onSelectCameraRotation(next);
    } else if (event.key === 'ArrowLeft' || event.key === 'ArrowUp') {
      event.preventDefault();
      const prev =
        CAMERA_ROTATIONS[(idx - 1 + CAMERA_ROTATIONS.length) % CAMERA_ROTATIONS.length];
      onSelectCameraRotation(prev);
    }
  }

  function handleBrightnessRangeInput(event: Event) {
    const raw = (event.currentTarget as HTMLInputElement).value;
    const parsed = Number.parseInt(raw, 10);
    if (Number.isFinite(parsed)) {
      brightnessInputDraft = null;
      onChangeBrightness(parsed);
    }
  }

  function handleBrightnessNumberInput(event: Event) {
    const raw = (event.currentTarget as HTMLInputElement).value;
    brightnessInputDraft = raw;
    if (raw.trim() === '') {
      return;
    }
    const parsed = Number.parseInt(raw, 10);
    if (Number.isFinite(parsed)) {
      const clamped = Math.max(0, Math.min(100, parsed));
      onChangeBrightness(clamped);
    }
  }

  function handleBrightnessNumberBlur() {
    brightnessInputDraft = null;
  }

  function deviceStateBadge(state: string): { label: string; classes: string; dot: string } {
    switch (state) {
      case 'device':
        return {
          label: 'Ready',
          classes: 'border-live-border bg-card text-live',
          dot: 'bg-live',
        };
      case 'unauthorized':
      case 'authorizing':
        return {
          label: 'Authorize on phone',
          classes: 'border-warn-border bg-warn-bg text-warn',
          dot: 'bg-warn',
        };
      case 'offline':
        return {
          label: 'Offline',
          classes: 'border-danger-border bg-danger-bg text-danger',
          dot: 'bg-danger',
        };
      default:
        return {
          label: state,
          classes: 'border-warn-border bg-warn-bg text-warn',
          dot: 'bg-warn',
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
  class="flex flex-col gap-3"
>
  <!-- Devices Section Card -->
  <section class="ui-card flex flex-col gap-3 p-4" aria-labelledby="devices-heading">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <div class="flex items-center gap-2">
        <h2 id="devices-heading" class="text-[14px] font-semibold text-ink-primary">Devices</h2>
        <span
          class="inline-flex items-center rounded-xs border border-line-subtle bg-tray px-1.5 py-0.5 text-[11px] font-medium text-ink-secondary tabular-nums"
        >
          {devices.length}
        </span>
      </div>

      <div class="flex items-center gap-2">
        <button type="button" onclick={onOpenAdvanced} class="ui-btn-secondary">
          Wi-Fi Setup
        </button>

        <button
          type="button"
          onclick={onRefreshDevices}
          disabled={devicesLoading || !adbFound}
          aria-label="Refresh ADB devices"
          class="ui-btn-secondary"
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
              d="M4 4v5h5M20 20v-5h-5M5.64 18.36A9 9 0 0 0 19.5 14.5M18.36 5.64A9 9 0 0 0 4.5 9.5"
            />
          </svg>
          <span>{devicesLoading ? 'Scanning...' : 'Refresh'}</span>
        </button>
      </div>
    </div>

    {#if devicesError}
      <div
        class="rounded-md border border-danger-border bg-danger-bg px-3 py-2 text-[12px] text-danger"
        role="alert"
      >
        {devicesError}
      </div>
    {:else if devices.length === 0}
      <div
        class="rounded-md border border-dashed border-line-strong bg-window px-4 py-4 text-center text-[12.5px] text-ink-secondary"
      >
        {#if devicesLoading}
          Scanning connected ADB devices...
        {:else}
          No ADB devices detected. Connect an Android phone over USB or set up Wi-Fi in the
          Advanced tab.
        {/if}
      </div>
    {:else}
      <div class="flex flex-col gap-2" role="radiogroup" aria-label="Detected ADB devices">
        {#each devices as device (device.serial)}
          {@const isSelected = selectedSerial === device.serial}
          {@const isReadySelected = isSelected && device.state === 'device'}
          {@const badge = deviceStateBadge(device.state)}
          <button
            type="button"
            role="radio"
            aria-checked={isSelected}
            disabled={isSessionActive}
            onclick={() => onSelectSerial(isSelected ? null : device.serial)}
            class="flex w-full items-center justify-between gap-3 rounded-md border px-3 py-2.5 text-left transition-colors duration-[150ms] disabled:opacity-55 {isReadySelected
              ? 'border-live-border bg-live-bg'
              : isSelected
                ? 'border-line-selected bg-selected'
                : 'border-line-subtle bg-window hover:border-line-strong hover:bg-card-hover'}"
          >
            <div class="flex min-w-0 items-center gap-2.5">
              <span
                class="h-2 w-2 shrink-0 rounded-full {isReadySelected
                  ? 'bg-live'
                  : isSelected
                    ? 'bg-accent'
                    : badge.dot}"
                aria-hidden="true"
              ></span>

              <div class="min-w-0">
                <div class="flex flex-wrap items-center gap-2">
                  <span class="truncate text-[13px] font-medium text-ink-primary">
                    {device.model ?? device.serial}
                  </span>
                  <span
                    class="rounded-xs border border-line-subtle bg-card px-1.5 py-0.5 text-[11px] font-medium text-ink-secondary"
                  >
                    {device.transport === 'usb' ? 'USB' : 'WI-FI'}
                  </span>
                </div>
                <p class="mt-0.5 truncate font-mono text-[12px] font-medium text-ink-secondary tabular-nums">
                  {device.serial}
                </p>
              </div>
            </div>

            <span
              class="inline-flex shrink-0 items-center gap-1.5 rounded-xs border px-2 py-0.5 text-[11px] font-medium {badge.classes}"
            >
              <span class="h-1.5 w-1.5 shrink-0 rounded-full {badge.dot}" aria-hidden="true"></span>
              <span>{badge.label}</span>
            </span>
          </button>
        {/each}
      </div>
    {/if}
  </section>

  <!-- Mirror & Recording Section Card -->
  <section class="ui-card flex flex-col gap-4 p-4" aria-labelledby="mirror-heading">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <h2 id="mirror-heading" class="text-[14px] font-semibold text-ink-primary">
        Mirror &amp; Recording
      </h2>

      <div class="flex items-center gap-2">
        <button
          type="button"
          onclick={onTakeScreenshot}
          disabled={!canTakeScreenshot || screenshotBusy}
          title={canTakeScreenshot
            ? 'Capture full-resolution PNG screenshot'
            : 'Select an authorized ADB device first'}
          class="ui-btn-secondary"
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

        <button
          type="button"
          role="switch"
          aria-checked={recordEnabled}
          disabled={isSessionActive}
          onclick={onToggleRecord}
          title={effectiveRecordDir
            ? `Save timestamped .mkv recording to ${effectiveRecordDir}`
            : 'Record mirror session to timestamped .mkv file'}
          class="inline-flex h-[30px] items-center gap-1.5 rounded-sm border px-2.5 text-[12px] font-medium transition-colors duration-[150ms] disabled:opacity-50 {recordEnabled ||
          session.is_recording
            ? 'border-danger-border bg-danger-bg text-danger'
            : 'border-line-strong bg-card text-ink-primary hover:border-line-selected hover:bg-card-hover'}"
        >
          <span
            class="h-2 w-2 shrink-0 rounded-full {session.is_recording || recordEnabled
              ? 'bg-danger'
              : 'bg-ink-muted'}"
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

    <!-- Video Source (3 equal columns) -->
    <div class="flex flex-col gap-2">
      <div class="flex flex-wrap items-center justify-between gap-2">
        <span id="video-source-label" class="text-[12.5px] font-medium text-ink-secondary">
          Video Source
        </span>
        {#if isCameraMode}
          <span class="text-[11.5px] text-ink-muted">
            Uses <code class="font-mono text-ink-secondary">--video-source=camera</code>
          </span>
        {/if}
      </div>

      <div
        class="grid grid-cols-3 gap-2"
        role="radiogroup"
        aria-labelledby="video-source-label"
      >
        {#each MIRROR_MODES as option (option.id)}
          {@const active = mirrorMode === option.id}
          <button
            type="button"
            role="radio"
            aria-checked={active}
            disabled={isSessionActive}
            onclick={() => onSelectMirrorMode(option.id)}
            class="ui-option-card"
          >
            <span class="text-[13px] font-medium text-ink-primary">{option.label}</span>
            <span class="mt-0.5 text-[11.5px] text-ink-secondary">{option.detail}</span>
          </button>
        {/each}
      </div>
    </div>

    <!-- Quality Preset (4 equal columns) -->
    <div class="flex flex-col gap-2">
      <span id="quality-preset-label" class="text-[12.5px] font-medium text-ink-secondary">
        Quality Preset
      </span>

      <div
        class="grid grid-cols-2 gap-2 sm:grid-cols-4"
        role="radiogroup"
        aria-labelledby="quality-preset-label"
      >
        {#each QUALITY_PRESETS as option (option.id)}
          {@const active = quality === option.id}
          <button
            type="button"
            role="radio"
            aria-checked={active}
            disabled={isSessionActive}
            onclick={() => onSelectQuality(option.id)}
            class="ui-option-card"
          >
            <span class="text-[13px] font-medium text-ink-primary">{option.label}</span>
            <span class="mt-0.5 font-mono text-[11.5px] text-ink-secondary tabular-nums">
              {option.detail}
            </span>
          </button>
        {/each}
      </div>

      {#if quality === 'custom'}
        <div class="mt-1 border-t border-line-subtle pt-3">
          <div class="grid grid-cols-1 gap-3 sm:grid-cols-3">
            <div class="flex flex-col gap-1">
              <label for="custom-max-size" class="text-[11.5px] font-medium text-ink-secondary">
                Max Resolution <span class="text-ink-muted">(0 = native)</span>
              </label>
              <input
                id="custom-max-size"
                type="text"
                inputmode="numeric"
                value={customMaxSize}
                disabled={isSessionActive}
                oninput={(e) =>
                  onChangeCustomMaxSize((e.currentTarget as HTMLInputElement).value)}
                placeholder="1280"
                class="ui-input h-[32px] px-2.5 font-mono tabular-nums"
              />
            </div>

            <div class="flex flex-col gap-1">
              <label for="custom-bit-rate" class="text-[11.5px] font-medium text-ink-secondary">
                Video Bitrate <span class="text-ink-muted">(e.g. 4M)</span>
              </label>
              <input
                id="custom-bit-rate"
                type="text"
                value={customBitRate}
                disabled={isSessionActive}
                oninput={(e) =>
                  onChangeCustomBitRate((e.currentTarget as HTMLInputElement).value)}
                placeholder="4M"
                autocomplete="off"
                spellcheck="false"
                class="ui-input h-[32px] px-2.5 font-mono tabular-nums"
              />
            </div>

            <div class="flex flex-col gap-1">
              <label for="custom-max-fps" class="text-[11.5px] font-medium text-ink-secondary">
                Max FPS <span class="text-ink-muted">(1 to 240)</span>
              </label>
              <input
                id="custom-max-fps"
                type="text"
                inputmode="numeric"
                value={customMaxFps}
                disabled={isSessionActive}
                oninput={(e) =>
                  onChangeCustomMaxFps((e.currentTarget as HTMLInputElement).value)}
                placeholder="60"
                class="ui-input h-[32px] px-2.5 font-mono tabular-nums"
              />
            </div>
          </div>

          {#if customValidationError}
            <p
              class="mt-2.5 rounded-sm border border-warn-border bg-warn-bg px-2.5 py-1.5 text-[11.5px] font-medium text-warn"
              role="alert"
            >
              {customValidationError}
            </p>
          {/if}
        </div>
      {/if}
    </div>

    <!-- Session Toggles -->
    <div class="grid grid-cols-1 gap-2 sm:grid-cols-3">
      <button
        type="button"
        role="switch"
        aria-checked={!isCameraMode && turnScreenOff}
        disabled={isSessionActive || isCameraMode}
        onclick={onToggleTurnScreenOff}
        class="flex items-center justify-between gap-3 rounded-md border border-line-subtle bg-window px-3 py-2 text-left transition-colors duration-[150ms] hover:border-line-strong hover:bg-card-hover disabled:opacity-50"
      >
        <div class="min-w-0">
          <span class="block text-[13px] font-medium text-ink-primary">Turn screen off</span>
          <span class="block text-[11.5px] text-ink-secondary">
            {isCameraMode ? 'Display mode only' : 'Dim device display'}
          </span>
        </div>
        <span
          class="ui-switch-track"
          data-checked={!isCameraMode && turnScreenOff}
          aria-hidden="true"
        >
          <span class="ui-switch-thumb"></span>
        </span>
      </button>

      <button
        type="button"
        role="switch"
        aria-checked={!isCameraMode && stayAwake}
        disabled={isSessionActive || isCameraMode}
        onclick={onToggleStayAwake}
        class="flex items-center justify-between gap-3 rounded-md border border-line-subtle bg-window px-3 py-2 text-left transition-colors duration-[150ms] hover:border-line-strong hover:bg-card-hover disabled:opacity-50"
      >
        <div class="min-w-0">
          <span class="block text-[13px] font-medium text-ink-primary">Stay awake</span>
          <span class="block text-[11.5px] text-ink-secondary">
            {isCameraMode ? 'Display mode only' : 'Keep awake plugged in'}
          </span>
        </div>
        <span
          class="ui-switch-track"
          data-checked={!isCameraMode && stayAwake}
          aria-hidden="true"
        >
          <span class="ui-switch-thumb"></span>
        </span>
      </button>

      <button
        type="button"
        role="switch"
        aria-checked={!isCameraMode && audioEnabled}
        disabled={isSessionActive || isCameraMode}
        onclick={onToggleAudio}
        class="flex items-center justify-between gap-3 rounded-md border border-line-subtle bg-window px-3 py-2 text-left transition-colors duration-[150ms] hover:border-line-strong hover:bg-card-hover disabled:opacity-50"
      >
        <div class="min-w-0">
          <span class="block text-[13px] font-medium text-ink-primary">Audio</span>
          <span class="block text-[11.5px] text-ink-secondary">
            {isCameraMode ? 'Display mode only' : 'Forward phone audio'}
          </span>
        </div>
        <span
          class="ui-switch-track"
          data-checked={!isCameraMode && audioEnabled}
          aria-hidden="true"
        >
          <span class="ui-switch-thumb"></span>
        </span>
      </button>
    </div>

    {#if isCameraMode}
      <div
        class="flex flex-wrap items-center justify-between gap-3 rounded-md border border-line-subtle bg-window px-3 py-2.5"
      >
        <div class="min-w-0">
          <span
            id="camera-orientation-label"
            class="block text-[13px] font-medium text-ink-primary"
          >
            Camera Orientation
          </span>
          <span class="block text-[11.5px] text-ink-secondary">
            {orientationBusy
              ? 'Applying orientation to active camera stream...'
              : 'Adjust if vertical phone holding looks sideways.'}
          </span>
        </div>

        <div class="flex flex-wrap items-center gap-2">
          <div
            class="ui-segment-track"
            role="radiogroup"
            aria-labelledby="camera-orientation-label"
          >
            {#each CAMERA_ROTATIONS as deg (deg)}
              {@const active = cameraRotation === deg}
              <button
                type="button"
                role="radio"
                aria-checked={active}
                aria-label={`Rotate camera ${deg} degrees`}
                disabled={orientationControlsDisabled}
                onclick={() => onSelectCameraRotation(deg)}
                onkeydown={(e) => handleCameraRotationKeydown(e, deg)}
                class="ui-segment-btn min-w-[42px] px-2 py-1 font-mono text-[12px] tabular-nums"
              >
                {deg}&deg;
              </button>
            {/each}
          </div>

          <button
            type="button"
            aria-pressed={cameraFlip}
            aria-label="Flip camera horizontally"
            disabled={orientationControlsDisabled}
            onclick={onToggleCameraFlip}
            class="ui-toggle-chip"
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
                d="M12 4v16M8 7l-4 5 4 5M16 7l4 5-4 5"
              />
            </svg>
            <span>Flip</span>
          </button>
        </div>
      </div>

      <button
        type="button"
        role="switch"
        aria-checked={cameraAudio}
        disabled={isSessionActive}
        onclick={onToggleCameraAudio}
        class="flex items-center justify-between gap-3 rounded-md border border-line-subtle bg-window px-3 py-2.5 text-left transition-colors duration-[150ms] hover:border-line-strong hover:bg-card-hover disabled:opacity-55"
      >
        <div class="min-w-0">
          <span class="block text-[13px] font-medium text-ink-primary">Camera Mic Audio</span>
          <span class="block text-[11.5px] text-ink-secondary">
            Muted by default to prevent speaker feedback. Use headphones if enabled.
          </span>
        </div>
        <span class="ui-switch-track" data-checked={cameraAudio} aria-hidden="true">
          <span class="ui-switch-thumb"></span>
        </span>
      </button>
    {:else}
      <div
        class="flex flex-col gap-2 rounded-md border border-line-subtle bg-window px-3 py-2.5 sm:flex-row sm:items-center sm:justify-between sm:gap-4"
      >
        <div class="min-w-0 shrink-0">
          <label
            for="device-brightness-range"
            class="block text-[13px] font-medium text-ink-primary"
          >
            Device Brightness
          </label>
          <span
            class="block text-[11.5px] {brightnessError && !turnScreenOff && hasReadyDevice
              ? 'text-warn'
              : 'text-ink-secondary'}"
          >
            {#if turnScreenOff}
              Disabled while Turn screen off is enabled.
            {:else if !hasReadyDevice}
              Select a ready device to adjust brightness.
            {:else if brightnessLoading}
              Reading device brightness...
            {:else if brightnessError}
              {brightnessError}
            {:else if brightnessUpdating}
              Updating brightness...
            {:else if brightnessAutoActive}
              Adaptive brightness active
            {:else}
              Manual brightness
            {/if}
          </span>
        </div>

        <div class="flex min-w-0 flex-1 items-center gap-2.5 sm:max-w-[360px]">
          <input
            id="device-brightness-range"
            type="range"
            min="0"
            max="100"
            step="1"
            value={brightnessPercent}
            aria-valuetext={`${brightnessPercent}%`}
            disabled={brightnessDisabled}
            oninput={handleBrightnessRangeInput}
            style={`--range-pct: ${brightnessPercent}%`}
            class="ui-range min-w-0 flex-1"
          />

          <div class="flex shrink-0 items-center gap-1">
            <input
              id="device-brightness-number"
              type="number"
              min="0"
              max="100"
              step="1"
              inputmode="numeric"
              aria-label="Device brightness percentage"
              value={brightnessNumericValue}
              disabled={brightnessDisabled}
              oninput={handleBrightnessNumberInput}
              onblur={handleBrightnessNumberBlur}
              class="ui-input h-[30px] w-[58px] px-2 text-right font-mono text-[12px] tabular-nums"
            />
            <label
              for="device-brightness-number"
              class="select-none font-mono text-[12px] font-medium text-ink-secondary tabular-nums"
            >
              %
            </label>
          </div>

          <button
            type="button"
            aria-pressed={brightnessAutoActive}
            aria-label="Enable adaptive brightness"
            disabled={brightnessDisabled || brightnessUpdating}
            onclick={onSetBrightnessAuto}
            class="ui-toggle-chip shrink-0"
          >
            Auto
          </button>
        </div>
      </div>
    {/if}

    <!-- Recording Status Line -->
    {#if session.is_recording && session.recording_path}
      <div
        class="flex flex-wrap items-center justify-between gap-2 rounded-md border border-danger-border bg-danger-bg px-3 py-2 text-[12px] text-danger"
        role="status"
      >
        <span class="flex min-w-0 items-center gap-2">
          <span class="h-2 w-2 shrink-0 rounded-full bg-danger" aria-hidden="true"></span>
          <span class="truncate">
            Recording to
            <code class="ml-1 font-mono text-[11.5px] font-medium" title={session.recording_path}>
              {basename(session.recording_path)}
            </code>
          </span>
        </span>
        <span class="text-[11.5px] font-medium">Stop cleanly to finalize file</span>
      </div>
    {:else if !isSessionActive && session.recording_path && session.status === 'idle'}
      <div
        class="flex flex-wrap items-center justify-between gap-2 rounded-md border border-live-border bg-live-bg px-3 py-2 text-[12px] text-live"
        role="status"
      >
        <span class="min-w-0 truncate" title={session.recording_path}>
          Saved recording:
          <code class="ml-1 font-mono text-[11.5px] font-medium">
            {basename(session.recording_path)}
          </code>
        </span>
        <button
          type="button"
          onclick={onOpenAdvanced}
          class="shrink-0 text-[11.5px] font-semibold text-live underline-offset-2 hover:underline"
        >
          Output folder
        </button>
      </div>
    {:else if recordEnabled && effectiveRecordDir}
      <div
        class="flex flex-wrap items-center justify-between gap-2 rounded-md border border-line-subtle bg-tray px-3 py-1.5 text-[11.5px] text-ink-secondary"
      >
        <span class="min-w-0 truncate" title={effectiveRecordDir}>
          Recording folder:
          <code class="ml-1 font-mono font-medium text-ink-primary">{effectiveRecordDir}</code>
        </span>
        <button
          type="button"
          onclick={onOpenAdvanced}
          class="shrink-0 font-medium text-accent-text underline-offset-2 hover:underline"
        >
          Change
        </button>
      </div>
    {/if}

    {#if screenshotNotice}
      {@const revealTarget = screenshotNotice.path ?? lastScreenshotPath}
      <div
        class="flex flex-wrap items-center justify-between gap-2 rounded-md border px-3 py-2 text-[12px] {screenshotNotice.tone ===
        'success'
          ? 'border-live-border bg-live-bg text-live'
          : 'border-danger-border bg-danger-bg text-danger'}"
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
            class="ui-btn-secondary h-[28px] px-2.5 text-[11.5px]"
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
        class="rounded-md border border-danger-border bg-danger-bg px-3 py-2 text-[12px] text-danger"
        role="alert"
      >
        {screenshotOpenError}
      </div>
    {/if}

    <!-- Primary Action Footer -->
    <div
      class="flex flex-wrap items-center justify-between gap-3 border-t border-line-subtle pt-3.5"
    >
      <div class="min-w-0 flex-1">
        {#if sessionActionError}
          <p class="text-[12px] font-medium text-danger" role="alert">{sessionActionError}</p>
        {:else if session.status === 'error'}
          <p class="text-[12px] font-medium text-danger" role="alert">
            {session.message ?? 'Mirror session failed.'}
          </p>
        {:else if isSessionActive}
          <p class="truncate text-[12.5px] text-ink-primary">
            {session.message ?? 'Mirroring active.'}
            {#if session.target}
              <span class="ml-1.5 font-mono text-[12px] text-ink-secondary tabular-nums">
                {session.target}
              </span>
            {/if}
            {#if session.pid}
              <span class="ml-1.5 font-mono text-[11.5px] text-ink-muted tabular-nums">
                PID {session.pid}
              </span>
            {/if}
          </p>
        {:else if effectiveTargetLabel}
          <p class="truncate text-[12.5px] text-ink-secondary">
            Target:
            <span class="ml-1 font-mono text-[12px] font-medium text-ink-primary tabular-nums">
              {effectiveTargetLabel}
            </span>
          </p>
        {:else}
          <p class="text-[12.5px] text-ink-muted">
            Select a ready device or configure a Wi-Fi host in Advanced to start mirroring.
          </p>
        {/if}
      </div>

      {#if isSessionActive}
        <button
          type="button"
          onclick={onStopMirror}
          disabled={sessionBusy}
          class="ui-btn-danger shrink-0"
        >
          <span class="h-2 w-2 rounded-[2px] bg-danger" aria-hidden="true"></span>
          <span>
            {sessionBusy ? 'Stopping...' : session.is_recording ? 'Stop & Save' : 'Stop'}
          </span>
        </button>
      {:else}
        <button
          type="button"
          onclick={onStartMirror}
          disabled={!canStartMirror}
          class="shrink-0 {recordEnabled ? 'ui-btn-danger' : 'ui-btn-primary'}"
        >
          {#if recordEnabled}
            <span class="h-2 w-2 rounded-full bg-danger" aria-hidden="true"></span>
          {/if}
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
