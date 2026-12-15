<script lang="ts">
  import type { SessionSnapshot, TelemetrySnapshot } from '../types';

  interface Props {
    session: SessionSnapshot;
    telemetry: TelemetrySnapshot;
  }

  let { session, telemetry }: Props = $props();

  let statusMetric = $derived.by(() => {
    if (session.status === 'live') {
      return {
        label: telemetry.fps !== null ? `${telemetry.fps} fps` : 'Live',
        dot: 'bg-emerald-400',
        tone: 'text-emerald-300',
      };
    }
    if (session.status === 'connecting') {
      return {
        label: 'Connecting',
        dot: 'bg-amber-400 animate-pulse motion-reduce:animate-none',
        tone: 'text-amber-300',
      };
    }
    if (session.status === 'error') {
      return {
        label: 'Error',
        dot: 'bg-rose-400',
        tone: 'text-rose-300',
      };
    }
    return {
      label: 'Idle',
      dot: 'bg-zinc-500',
      tone: 'text-zinc-300',
    };
  });

  let pingLabel = $derived.by(() => {
    if (telemetry.ping_ms !== null) {
      return `${telemetry.ping_ms} ms`;
    }
    if (telemetry.active && !telemetry.is_wifi) {
      return 'USB';
    }
    return '—';
  });

  let pingTone = $derived.by(() => {
    if (telemetry.ping_ms === null) {
      return 'text-zinc-400';
    }
    if (telemetry.ping_ms <= 25) {
      return 'text-emerald-300';
    }
    if (telemetry.ping_ms <= 80) {
      return 'text-amber-300';
    }
    return 'text-rose-300';
  });

  let batteryLevel = $derived(telemetry.battery?.level ?? null);
  let batteryCharging = $derived(Boolean(telemetry.battery?.charging));
  let batteryFull = $derived(telemetry.battery?.status === 'Full');

  let batteryTone = $derived.by(() => {
    if (batteryLevel === null) {
      return 'text-zinc-400';
    }
    if (batteryCharging || batteryLevel >= 50) {
      return 'text-emerald-300';
    }
    if (batteryLevel >= 20) {
      return 'text-amber-300';
    }
    return 'text-rose-300';
  });

  let tempC = $derived(telemetry.battery?.temperature_c ?? null);

  let tempTone = $derived.by(() => {
    if (tempC === null) {
      return 'text-zinc-400';
    }
    if (tempC >= 42) {
      return 'text-rose-300';
    }
    if (tempC >= 38) {
      return 'text-amber-300';
    }
    return 'text-zinc-200';
  });
</script>

<section
  class="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 rounded-lg border border-white/[0.08] bg-surface-elevated px-3.5 py-2 text-xs"
  aria-label="Live device telemetry"
>
  <div class="flex flex-wrap items-center gap-x-3 gap-y-1.5">
    <!-- FPS / Status -->
    <div class="inline-flex items-center gap-1.5">
      <span class="h-1.5 w-1.5 rounded-full {statusMetric.dot}" aria-hidden="true"></span>
      <span class="text-zinc-500">Status</span>
      <span class="font-mono font-medium tabular-nums {statusMetric.tone}">
        {statusMetric.label}
      </span>
    </div>

    <span class="text-zinc-700" aria-hidden="true">&middot;</span>

    <!-- Ping -->
    <div class="inline-flex items-center gap-1.5">
      <span class="text-zinc-500">Ping</span>
      <span class="font-mono font-medium tabular-nums {pingTone}">{pingLabel}</span>
    </div>

    <span class="text-zinc-700" aria-hidden="true">&middot;</span>

    <!-- Battery -->
    <div class="inline-flex items-center gap-1.5">
      <span class="text-zinc-500">Battery</span>
      <span class="inline-flex items-center gap-1 font-mono font-medium tabular-nums {batteryTone}">
        {#if batteryLevel !== null}
          {batteryLevel}%
          {#if batteryCharging}
            <span class="text-[11px]" title="Charging">⚡</span>
          {:else if batteryFull && telemetry.battery?.plugged}
            <span class="text-[10px] font-sans font-normal text-emerald-400/80">Full</span>
          {/if}
        {:else}
          —
        {/if}
      </span>
    </div>

    <span class="text-zinc-700" aria-hidden="true">&middot;</span>

    <!-- Temperature -->
    <div class="inline-flex items-center gap-1.5">
      <span class="text-zinc-500">Temp</span>
      <span class="font-mono font-medium tabular-nums {tempTone}">
        {tempC !== null ? `${tempC.toFixed(1)}°C` : '—'}
      </span>
    </div>
  </div>

  <div class="flex items-center gap-2 text-[11px] text-zinc-500">
    {#if telemetry.error && telemetry.active}
      <span class="max-w-[200px] truncate text-amber-300/90" title={telemetry.error}>
        Telemetry retrying...
      </span>
    {:else if telemetry.target}
      <span class="max-w-[200px] truncate font-mono text-zinc-400 tabular-nums">
        {telemetry.target}
      </span>
    {:else}
      <span>Select a device for telemetry</span>
    {/if}
  </div>
</section>
