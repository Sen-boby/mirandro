<script lang="ts">
  import { nextThemePreference, themeLabel } from '../theme';
  import type {
    AdbDevice,
    EngineStatus,
    ResolvedTheme,
    SessionSnapshot,
    ThemePreference,
  } from '../types';

  interface Props {
    devices: AdbDevice[];
    selectedSerial: string | null;
    devicesLoading: boolean;
    adbFound: boolean;
    canTakeScreenshot: boolean;
    screenshotBusy: boolean;
    session: SessionSnapshot;
    engineStatus: EngineStatus | null;
    themePreference: ThemePreference;
    resolvedTheme: ResolvedTheme;
    onSelectSerial: (serial: string | null) => void;
    onRefreshDevices: () => void;
    onTakeScreenshot: () => void;
    onCycleTheme: () => void;
  }

  let {
    devices,
    selectedSerial,
    devicesLoading,
    adbFound,
    canTakeScreenshot,
    screenshotBusy,
    session,
    engineStatus,
    themePreference,
    resolvedTheme,
    onSelectSerial,
    onRefreshDevices,
    onTakeScreenshot,
    onCycleTheme,
  }: Props = $props();

  let isSessionActive = $derived(
    session.status === 'connecting' || session.status === 'live'
  );

  let statusBadge = $derived.by(() => {
    switch (session.status) {
      case 'live':
        return {
          label: 'Live',
          dot: 'bg-live',
          pill: 'border-live-border bg-live-bg text-live',
        };
      case 'connecting':
        return {
          label: 'Connecting',
          dot: 'bg-warn',
          pill: 'border-warn-border bg-warn-bg text-warn',
        };
      case 'error':
        return {
          label: 'Error',
          dot: 'bg-danger',
          pill: 'border-danger-border bg-danger-bg text-danger',
        };
      default:
        return {
          label: 'Idle',
          dot: 'bg-ink-secondary',
          pill: 'border-line-subtle bg-tray text-ink-secondary',
        };
    }
  });

  let engineBadge = $derived.by(() => {
    if (!engineStatus) {
      return {
        label: 'Checking',
        dot: 'bg-ink-secondary',
        pill: 'border-line-subtle bg-tray text-ink-secondary',
        title: 'Checking engine binaries',
      };
    }

    switch (engineStatus.activeSource) {
      case 'bundled':
        return {
          label: 'Bundled',
          dot: 'bg-live',
          pill: 'border-live-border bg-live-bg text-live',
          title: 'Using bundled scrcpy and adb binaries',
        };
      case 'system_path':
        return engineStatus.fallbackReason
          ? {
              label: 'System PATH',
              dot: 'bg-warn',
              pill: 'border-warn-border bg-warn-bg text-warn',
              title: `Bundled fallback: ${engineStatus.fallbackReason}`,
            }
          : {
              label: 'System PATH',
              dot: 'bg-live',
              pill: 'border-line-subtle bg-card text-ink-primary',
              title: 'Using scrcpy and adb from system PATH',
            };
      case 'unavailable':
        return {
          label: 'Unavailable',
          dot: 'bg-danger',
          pill: 'border-danger-border bg-danger-bg text-danger',
          title: engineStatus.errorMessage ?? 'No working scrcpy/adb engine available',
        };
    }
  });

  let themeButtonText = $derived.by(() => {
    const current = themeLabel(themePreference);
    const next = themeLabel(nextThemePreference(themePreference));
    if (themePreference === 'system') {
      const effective = resolvedTheme === 'dark' ? 'Night' : 'Daylight';
      return `Theme: ${current} (${effective}). Switch to ${next}`;
    }
    return `Theme: ${current}. Switch to ${next}`;
  });

  function formatDeviceOption(device: AdbDevice): string {
    const name = device.model ? `${device.model} (${device.serial})` : device.serial;
    const transport = device.transport === 'usb' ? 'USB' : 'Wi-Fi';
    return device.state === 'device'
      ? `${name} · ${transport}`
      : `${name} · ${transport} [${device.state}]`;
  }
</script>

<header class="flex flex-wrap items-center justify-between gap-2.5 border-b border-line-subtle pb-3">
  <!-- Brand, Version & Active Engine Source -->
  <div class="flex min-w-0 items-center gap-2">
    <h1 class="text-[18px] font-semibold leading-tight tracking-tight text-ink-primary">
      Mirandro
    </h1>
    <span
      class="inline-flex shrink-0 items-center rounded-xs border border-line-subtle bg-tray px-1.5 py-0.5 text-[11px] font-medium text-ink-secondary tabular-nums"
    >
      v2.0
    </span>
    <span
      class="inline-flex shrink-0 items-center gap-1.5 rounded-xs border px-2 py-0.5 text-[11px] font-medium {engineBadge.pill}"
      role="status"
      aria-live="polite"
      aria-label="Active engine source: {engineBadge.label}"
      title={engineBadge.title}
    >
      <span class="h-1.5 w-1.5 shrink-0 rounded-full {engineBadge.dot}" aria-hidden="true"></span>
      <span>{engineBadge.label}</span>
    </span>
  </div>

  <!-- Compact Device Picker, Utility Actions, Theme Switcher & Session Pill -->
  <div class="flex flex-wrap items-center gap-1.5">
    <select
      aria-label="Active ADB device"
      value={selectedSerial ?? ''}
      disabled={isSessionActive || devices.length === 0}
      onchange={(e) => {
        const val = (e.currentTarget as HTMLSelectElement).value;
        onSelectSerial(val ? val : null);
      }}
      class="ui-input h-[30px] max-w-[175px] truncate px-2.5 sm:max-w-[205px]"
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
      title={devicesLoading ? 'Scanning ADB devices' : 'Refresh ADB devices'}
      class="ui-btn-secondary h-[30px] w-[30px] p-0"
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
    </button>

    <button
      type="button"
      onclick={onTakeScreenshot}
      disabled={!canTakeScreenshot || screenshotBusy}
      aria-label={screenshotBusy ? 'Saving screenshot' : 'Take screenshot'}
      title={canTakeScreenshot
        ? 'Capture full-resolution PNG screenshot'
        : 'Select an authorized ADB device to take a screenshot'}
      class="ui-btn-secondary h-[30px] w-[30px] p-0"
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
    </button>

    <button
      type="button"
      onclick={onCycleTheme}
      aria-label={themeButtonText}
      title={themeButtonText}
      class="ui-btn-secondary h-[30px] w-[30px] p-0"
    >
      {#if themePreference === 'light'}
        <svg
          class="h-3.5 w-3.5"
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          stroke-width="2"
          aria-hidden="true"
        >
          <circle cx="12" cy="12" r="4" />
          <path
            stroke-linecap="round"
            d="M12 2v2m0 16v2M4.93 4.93l1.41 1.41m11.32 11.32 1.41 1.41M2 12h2m16 0h2M4.93 19.07l1.41-1.41m11.32-11.32 1.41-1.41"
          />
        </svg>
      {:else if themePreference === 'dark'}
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
            d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79Z"
          />
        </svg>
      {:else}
        <svg
          class="h-3.5 w-3.5"
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          stroke-width="2"
          aria-hidden="true"
        >
          <rect x="3" y="4" width="18" height="12" rx="2" />
          <path stroke-linecap="round" d="M8 20h8M12 16v4" />
        </svg>
      {/if}
    </button>

    {#if session.is_recording}
      <span
        class="inline-flex h-[30px] items-center gap-1.5 rounded-sm border border-danger-border bg-danger-bg px-2 text-[11px] font-semibold tracking-wide text-danger"
        role="status"
        aria-live="polite"
      >
        <span class="h-1.5 w-1.5 rounded-full bg-danger" aria-hidden="true"></span>
        REC
      </span>
    {/if}

    <span
      class="inline-flex h-[30px] items-center gap-1.5 rounded-sm border px-2.5 text-[11.5px] font-medium {statusBadge.pill}"
      role="status"
      aria-live="polite"
    >
      <span class="h-1.5 w-1.5 shrink-0 rounded-full {statusBadge.dot}" aria-hidden="true"></span>
      <span>{statusBadge.label}</span>
    </span>
  </div>
</header>
