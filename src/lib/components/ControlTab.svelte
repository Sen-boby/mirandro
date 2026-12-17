<script lang="ts">
  import Icon from './Icon.svelte';
  import type {
    CameraRotation,
    DeviceBrightness,
    MirrorMode,
    QualityPreset,
  } from '../types';

  interface Props {
    locked: boolean;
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
    sessionBusy: boolean;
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
  }

  let {
    locked,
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
    sessionBusy,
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
  }: Props = $props();

  const modes = [
    ['display', 'Phone Screen'], ['camera_front', 'Front Cam'], ['camera_back', 'Back Cam'],
  ] as const;
  const presets = ['saver', 'balanced', 'sharp', 'custom'] as const;
  let camera = $derived(mirrorMode !== 'display');
  let tiles = $derived([
    { icon: 'dim', label: 'Dim Screen', active: turnScreenOff, toggle: onToggleTurnScreenOff },
    { icon: 'awake', label: 'Stay Awake', active: stayAwake, toggle: onToggleStayAwake },
    { icon: 'sound', label: 'Sound', active: audioEnabled, toggle: onToggleAudio },
  ] as const);

  let unavailable = $derived(!hasReadyDevice ? 'Connect a phone'
    : turnScreenOff ? 'Screen dimmed'
    : brightnessLoading ? 'Loading…'
    : !deviceBrightness ? 'Unavailable' : '');

  function moveFocus(event: KeyboardEvent) {
    if (!['ArrowRight', 'ArrowDown', 'ArrowLeft', 'ArrowUp'].includes(event.key)) return;
    const button = event.currentTarget as HTMLButtonElement;
    const group = Array.from(button.parentElement!.querySelectorAll<HTMLButtonElement>('button:enabled'));
    const step = ['ArrowRight', 'ArrowDown'].includes(event.key) ? 1 : -1;
    event.preventDefault();
    group[(group.indexOf(button) + step + group.length) % group.length]?.focus();
  }
</script>

<div class="mirror-grid" id="panel-control" role="tabpanel" aria-labelledby="tab-control">
  <section class="ui-card bento">
    <h2 id="view-label">View</h2>
    <div class="choices" role="radiogroup" aria-labelledby="view-label">
      {#each modes as [mode, label]}
        <label class="view-option">
          <input type="radio" name="view" checked={mirrorMode === mode} disabled={locked}
            onchange={() => onSelectMirrorMode(mode)} />
          <Icon name={mode === 'display' ? 'phone' : 'camera'} />
          {label}
        </label>
      {/each}
    </div>
    {#if camera}
      <div class="camera-tools">
        <button class="pill" disabled={orientationBusy || sessionBusy} onkeydown={moveFocus}
          onclick={() => onSelectCameraRotation(((cameraRotation + 90) % 360) as CameraRotation)}>
          Rotate · {cameraRotation}°
        </button>
        <button class="pill" aria-pressed={cameraFlip} disabled={orientationBusy || sessionBusy}
          onkeydown={moveFocus} onclick={onToggleCameraFlip}>Flip</button>
        <button class="pill" aria-pressed={cameraAudio} disabled={locked}
          onkeydown={moveFocus} onclick={onToggleCameraAudio}>Mic {cameraAudio ? 'On' : 'Off'}</button>
      </div>
    {/if}
  </section>

  <section class="ui-card bento quality">
    <h2 id="quality-label">Quality</h2>
    <div class="choices presets" role="radiogroup" aria-labelledby="quality-label">
      {#each presets as preset}
        <label>
          <input type="radio" name="quality" disabled={locked} checked={quality === preset}
            onchange={() => onSelectQuality(preset)} />
          {preset[0].toUpperCase() + preset.slice(1)}
        </label>
      {/each}
    </div>
    {#if quality === 'custom'}
      <div class="custom-fields">
        <label>Resolution<input class="ui-input" inputmode="numeric" disabled={locked}
          value={customMaxSize} oninput={(e) => onChangeCustomMaxSize(e.currentTarget.value)} /></label>
        <label>Bitrate<input class="ui-input" disabled={locked}
          value={customBitRate} oninput={(e) => onChangeCustomBitRate(e.currentTarget.value)} /></label>
        <label>FPS<input class="ui-input" inputmode="numeric" disabled={locked}
          value={customMaxFps} oninput={(e) => onChangeCustomMaxFps(e.currentTarget.value)} /></label>
      </div>
      {#if customValidationError}<p role="alert">{customValidationError}</p>{/if}
    {/if}
  </section>

  <section class="ui-card bento">
    <h2>Quick Toggles</h2>
    <div class="tiles">
      {#each tiles as tile}
        <button aria-pressed={!camera && tile.active} disabled={locked || camera}
          onclick={tile.toggle} onkeydown={moveFocus} title={camera ? 'Phone Screen only' : undefined}>
          <Icon name={tile.icon} />{tile.label}
          {#if !camera && tile.active}<span class="tick"><Icon name="check" /></span>{/if}
        </button>
      {/each}
    </div>
  </section>

  <section class="ui-card bento">
    <h2>Brightness</h2>
    <div class="brightness">
      <div class="meter">
        <div class="fill" style:width={unavailable ? '0%' : brightnessPercent + '%'}></div>
        <span class:readout={!unavailable}>{unavailable || brightnessPercent + '%'}</span>
        <input type="range" min="0" max="100" step="1" aria-label="Brightness"
          aria-valuetext={unavailable || brightnessPercent + '%'} disabled={!!unavailable}
          value={brightnessPercent} oninput={(e) => onChangeBrightness(e.currentTarget.valueAsNumber)} />
      </div>
      <button class="pill" aria-pressed={!unavailable && !!deviceBrightness?.autoMode}
        disabled={!!unavailable || brightnessUpdating} onclick={onSetBrightnessAuto}>Auto</button>
    </div>
    {#if brightnessError && hasReadyDevice && !turnScreenOff}<p role="alert">{brightnessError}</p>{/if}
  </section>
</div>
