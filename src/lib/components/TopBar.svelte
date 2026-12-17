<script lang="ts">
  import type { AdbDevice, ResolvedTheme, TelemetrySnapshot } from '../types';
  import Icon from './Icon.svelte';

  let { devices, selectedDevice, devicesLoading, locked, liveTarget, telemetry, resolvedTheme,
    onSelectSerial, onRefreshDevices, onConnect, onCycleTheme }: {
    devices: AdbDevice[];
    selectedDevice: AdbDevice | null;
    devicesLoading: boolean;
    locked: boolean;
    liveTarget: string | null;
    telemetry: TelemetrySnapshot;
    resolvedTheme: ResolvedTheme;
    onSelectSerial: (serial: string) => void;
    onRefreshDevices: () => void;
    onConnect: () => void;
    onCycleTheme: () => void;
  } = $props();

  // A direct wireless session can go live before the phone list updates.
  let target = $derived(liveTarget ?? (selectedDevice?.state === 'device' ? selectedDevice.serial : null));
  let live = $derived(target && telemetry.active && telemetry.target === target ? telemetry : null);
  let connected = $derived(!!target);
  let wireless = $derived(target === selectedDevice?.serial
    ? selectedDevice.transport === 'wifi' : live?.is_wifi ?? true);
  let night = $derived(resolvedTheme === 'night');
</script>

<header class="ui-card phone-bar">
  <span class="connection" class:connected role="status">
    {connected ? (wireless ? 'Connected · Wi-Fi' : 'Connected · USB') : 'No Phone Connected'}
  </span>
  {#if !connected}
    <button class="pill" onclick={onConnect}>Connect Wi-Fi</button>
  {/if}
  {#if devices.length && (!liveTarget || liveTarget === selectedDevice?.serial)}
    <select class="pill min-w-0 max-w-[180px] truncate" aria-label="Phone"
      disabled={locked || devicesLoading} value={selectedDevice?.serial}
      onchange={(e) => onSelectSerial(e.currentTarget.value)}>
      {#each devices as device, i (device.serial)}
        <option value={device.serial}>
          {device.model?.replaceAll('_', ' ') || 'Phone ' + (i + 1)}
          {device.state !== 'device' ? ' · ' + device.state : devices.length > 1 ? ' · ' + (device.transport === 'wifi' ? 'Wi-Fi' : 'USB') : ''}
        </option>
      {/each}
    </select>
  {/if}
  <button class="pill refresh" aria-label="Refresh phones" title="Refresh phones"
    disabled={devicesLoading} onclick={onRefreshDevices}>
    <Icon name="refresh" />
  </button>
  <div class="metrics tabular-nums">
    <span title="Battery">{live?.battery?.level != null ? live.battery.level + '%' : '--'}</span>
    · <span title="Temperature">{live?.battery?.temperature_c != null ? live.battery.temperature_c + '°C' : '--'}</span>
    · <span title="Latency">{live?.ping_ms != null ? live.ping_ms + ' ms' : '--'}</span>
  </div>
  <button class="pill" onclick={onCycleTheme} title={night ? 'Switch to Day' : 'Switch to Night'}>
    <Icon name={night ? 'moon' : 'sun'} />{night ? 'Night' : 'Day'}
  </button>
</header>
