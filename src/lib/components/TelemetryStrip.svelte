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
        dot: 'bg-live',
        tone: 'text-live',
      };
    }
    if (session.status === 'connecting') {
      return {
        label: 'Connecting',
        dot: 'bg-warn',
        tone: 'text-warn',
      };
    }
    if (session.status === 'error') {
      return {
        label: 'Error',
        dot: 'bg-danger',
        tone: 'text-danger',
      };
    }
    return {
      label: 'Idle',
      dot: 'bg-ink-muted',
      tone: 'text-ink-secondary',
    };
  });

  let pingLabel = $derived.by(() => {
    if (telemetry.ping_ms !== null) {
      return `${telemetry.ping_ms} ms`;
    }
    if (telemetry.active && !telemetry.is_wifi) {
      return 'USB';
    }
    return '--';
  });

  let pingTone = $derived.by(() => {
    if (telemetry.ping_ms === null) {
      return 'text-ink-muted';
    }
    if (telemetry.ping_ms < 30) {
      return 'text-live';
    }
    if (telemetry.ping_ms <= 80) {
      return 'text-warn';
    }
    return 'text-danger';
  });

  let batteryLevel = $derived(telemetry.battery?.level ?? null);
  let batteryCharging = $derived(Boolean(telemetry.battery?.charging));
  let batteryFull = $derived(telemetry.battery?.status === 'Full');

  let batteryTone = $derived.by(() => {
    if (batteryLevel === null) {
      return 'text-ink-muted';
    }
    if (batteryCharging || batteryLevel >= 50) {
      return 'text-live';
    }
    if (batteryLevel <= 20) {
      return 'text-warn';
    }
    return 'text-ink-primary';
  });

  let tempC = $derived(telemetry.battery?.temperature_c ?? null);

  let tempTone = $derived.by(() => {
    if (tempC === null) {
      return 'text-ink-muted';
    }
    if (tempC >= 44) {
      return 'text-danger';
    }
    if (tempC >= 40) {
      return 'text-warn';
    }
    return 'text-ink-primary';
  });
</script>

<section
  class="flex min-h-[38px] flex-wrap items-center justify-between gap-x-4 gap-y-1.5 rounded-md border border-line-subtle bg-card px-3.5 py-1.5 text-[12px]"
  aria-label="Live device telemetry"
>
  <div class="flex flex-wrap items-center gap-x-2.5 gap-y-1">
    <!-- Status / FPS -->
    <div class="inline-flex items-center gap-1.5">
      <span class="h-1.5 w-1.5 shrink-0 rounded-full {statusMetric.dot}" aria-hidden="true"></span>
      <span class="text-ink-muted">Status</span>
      <span class="font-mono text-[12px] font-medium tabular-nums {statusMetric.tone}">
        {statusMetric.label}
      </span>
    </div>

    <span class="text-ink-muted" aria-hidden="true">&middot;</span>

    <!-- Ping -->
    <div class="inline-flex items-center gap-1.5">
      <span class="text-ink-muted">Ping</span>
      <span class="font-mono text-[12px] font-medium tabular-nums {pingTone}">{pingLabel}</span>
    </div>

    <span class="text-ink-muted" aria-hidden="true">&middot;</span>

    <!-- Battery -->
    <div class="inline-flex items-center gap-1.5">
      <span class="text-ink-muted">Battery</span>
      <span
        class="inline-flex items-center gap-1 font-mono text-[12px] font-medium tabular-nums {batteryTone}"
      >
        {#if batteryLevel !== null}
          {batteryLevel}%
          {#if batteryCharging}
            <svg
              class="h-3 w-3 shrink-0"
              viewBox="0 0 24 24"
              fill="currentColor"
              aria-hidden="true"
            >
              <path d="M13 2 4 14h6l-1 8 9-12h-6l1-8Z" />
            </svg>
            <span class="sr-only">Charging</span>
          {:else if batteryFull && telemetry.battery?.plugged}
            <span class="font-sans text-[11px] font-medium text-live">Full</span>
          {/if}
        {:else}
          --
        {/if}
      </span>
    </div>

    <span class="text-ink-muted" aria-hidden="true">&middot;</span>

    <!-- Temperature -->
    <div class="inline-flex items-center gap-1.5">
      <span class="text-ink-muted">Temp</span>
      <span class="font-mono text-[12px] font-medium tabular-nums {tempTone}">
        {tempC !== null ? `${tempC.toFixed(1)}°C` : '--'}
      </span>
    </div>
  </div>

  <div class="flex min-w-0 items-center gap-2">
    {#if telemetry.error && telemetry.active}
      <span class="max-w-[210px] truncate text-[11.5px] font-medium text-warn" title={telemetry.error}>
        Telemetry retrying...
      </span>
    {:else if telemetry.target}
      <span
        class="max-w-[210px] truncate font-mono text-[12px] font-medium text-ink-muted tabular-nums"
        title={telemetry.target}
      >
        {telemetry.target}
      </span>
    {:else}
      <span class="text-[11.5px] text-ink-muted">No device selected</span>
    {/if}
  </div>
</section>
