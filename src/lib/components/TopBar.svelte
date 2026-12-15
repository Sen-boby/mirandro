<script lang="ts">
  import type { AdbDevice, SessionSnapshot } from '../types';

  interface Props {
    devices: AdbDevice[];
    selectedSerial: string | null;
    devicesLoading: boolean;
    adbFound: boolean;
    session: SessionSnapshot;
    osName: string;
    onSelectSerial: (serial: string | null) => void;
    onRefreshDevices: () => void;
  }

  let {
    devices,
    selectedSerial,
    devicesLoading,
    adbFound,
    session,
    osName,
    onSelectSerial,
    onRefreshDevices,
  }: Props = $props();

  let isSessionActive = $derived(
    session.status === 'connecting' || session.status === 'live'
  );

  let statusBadge = $derived.by(() => {
    switch (session.status) {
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
  });

  function formatDeviceOption(device: AdbDevice): string {
    const name = device.model ? `${device.model} (${device.serial})` : device.serial;
    const transport = device.transport === 'usb' ? 'USB' : 'Wi-Fi';
    return device.state === 'device'
      ? `${name} · ${transport}`
      : `${name} · ${transport} [${device.state}]`;
  }
</script>

<header
  class="flex flex-wrap items-center justify-between gap-3 border-b border-white/[0.08] pb-3.5"
>
  <div class="flex items-center gap-2.5">
    <h1 class="text-base font-semibold tracking-tight text-zinc-50">Mirandro</h1>
    <span
      class="rounded-md border border-white/[0.08] bg-surface-card px-1.5 py-0.5 text-[11px] font-medium text-zinc-400 tabular-nums"
    >
      v2.0
    </span>
    <span
      class="hidden rounded-md border border-white/[0.08] bg-surface-elevated px-2 py-0.5 text-[11px] text-zinc-400 sm:inline-flex"
      aria-label="Detected operating system"
    >
      {osName}
    </span>
  </div>

  <div class="flex flex-wrap items-center gap-2">
    <!-- Compact Device Switcher -->
    <div class="flex items-center gap-1.5">
      <select
        aria-label="Active ADB device"
        value={selectedSerial ?? ''}
        disabled={isSessionActive || devices.length === 0}
        onchange={(e) => {
          const val = (e.currentTarget as HTMLSelectElement).value;
          onSelectSerial(val ? val : null);
        }}
        class="max-w-[230px] truncate rounded-md border border-white/[0.1] bg-surface-elevated px-2.5 py-1 text-xs text-zinc-200 focus:border-emerald-400/60 focus:outline-none focus:ring-1 focus:ring-emerald-400/40 disabled:cursor-not-allowed disabled:opacity-60"
      >
        {#if devices.length === 0}
          <option value="">No ADB devices</option>
        {:else}
          <option value="">No device selected</option>
          {#each devices as device (device.serial)}
            <option value={device.serial}>{formatDeviceOption(device)}</option>
          {/each}
        {/if}
      </select>

      <button
        type="button"
        onclick={onRefreshDevices}
        disabled={devicesLoading || !adbFound}
        aria-label="Refresh ADB devices"
        title="Refresh ADB devices"
        class="inline-flex h-7 w-7 items-center justify-center rounded-md border border-white/[0.1] bg-surface-card text-zinc-300 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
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
      </button>
    </div>

    <!-- Recording Badge -->
    {#if session.is_recording}
      <span
        class="inline-flex items-center gap-1.5 rounded-md border border-rose-500/35 bg-rose-500/15 px-2 py-1 text-[11px] font-semibold tracking-wide text-rose-200"
        role="status"
        aria-live="polite"
      >
        <span class="h-1.5 w-1.5 rounded-full bg-rose-400 animate-pulse motion-reduce:animate-none"></span>
        REC
      </span>
    {/if}

    <!-- Session Status Pill -->
    <span
      class="inline-flex items-center gap-1.5 rounded-md border px-2.5 py-1 text-xs font-medium {statusBadge.pill}"
      role="status"
      aria-live="polite"
    >
      <span class="h-1.5 w-1.5 rounded-full {statusBadge.dot}"></span>
      {statusBadge.label}
    </span>
  </div>
</header>
