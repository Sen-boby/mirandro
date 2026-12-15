<script lang="ts">
  import { invoke } from '@tauri-apps/api/core';
  import type { AdbDevice, LaunchAppResult, MirrorConfig } from '../types';

  interface Props {
    selectedDevice: AdbDevice | null;
    adbFound: boolean;
    scrcpyFound: boolean;
    buildLaunchConfig: () => MirrorConfig;
  }

  let { selectedDevice, adbFound, scrcpyFound, buildLaunchConfig }: Props = $props();

  const PROTECTED_VPN_PACKAGE = 'com.tailscale.ipn';
  const VPN_CAUTION_PACKAGES = new Set([
    PROTECTED_VPN_PACKAGE,
    'com.wireguard.android',
    'org.openvpn.openvpn',
    'net.openvpn.openvpn',
    'net.mullvad.mullvadvpn',
    'com.protonvpn.android',
    'com.cloudflare.onedotonedotonedotone',
    'com.nordvpn.android',
    'com.expressvpn.vpn',
  ]);

  let packages = $state<string[]>([]);
  let loading = $state(false);
  let loadError = $state<string | null>(null);
  let searchQuery = $state('');
  let launchingPackage = $state<string | null>(null);
  let launchNotice = $state<{ tone: 'success' | 'warning' | 'error'; text: string } | null>(null);
  let lastLoadedSerial = $state<string | null>(null);

  let readySerial = $derived(
    selectedDevice && selectedDevice.state === 'device' ? selectedDevice.serial : null
  );
  let isRemoteSession = $derived(selectedDevice?.transport === 'wifi');

  let filteredPackages = $derived.by(() => {
    const q = searchQuery.trim().toLowerCase();
    if (!q) {
      return packages;
    }
    return packages.filter((pkg) => pkg.toLowerCase().includes(q));
  });

  function isProtectedVpn(pkg: string): boolean {
    return pkg.toLowerCase() === PROTECTED_VPN_PACKAGE;
  }

  function isNetworkCaution(pkg: string): boolean {
    const lower = pkg.toLowerCase();
    return VPN_CAUTION_PACKAGES.has(lower) || lower.includes('vpn') || lower.includes('tailscale');
  }

  function isLaunchBlocked(pkg: string): boolean {
    return isProtectedVpn(pkg) && isRemoteSession;
  }

  function shortLabel(pkg: string): string {
    const parts = pkg.split('.');
    const tail = parts[parts.length - 1] || pkg;
    return tail
      .replace(/[_-]+/g, ' ')
      .replace(/\b\w/g, (ch) => ch.toUpperCase());
  }

  function formatError(err: unknown): string {
    if (err instanceof Error && err.message) {
      return err.message;
    }
    return String(err);
  }

  async function refreshPackages(serialOverride?: string | null) {
    const targetSerial = serialOverride ?? readySerial;
    if (!targetSerial || !adbFound) {
      packages = [];
      loadError = null;
      lastLoadedSerial = null;
      return;
    }

    loading = true;
    loadError = null;
    try {
      const list = await invoke<string[]>('list_installed_apps', { serial: targetSerial });
      if (readySerial === targetSerial) {
        packages = list;
        lastLoadedSerial = targetSerial;
      }
    } catch (err) {
      if (readySerial === targetSerial) {
        loadError = formatError(err);
      }
    } finally {
      if (readySerial === targetSerial) {
        loading = false;
      }
    }
  }

  async function handleLaunchApp(pkg: string) {
    if (!readySerial || !scrcpyFound || launchingPackage !== null) {
      return;
    }

    if (isLaunchBlocked(pkg)) {
      launchNotice = {
        tone: 'warning',
        text: `Launching ${PROTECTED_VPN_PACKAGE} over a remote Wi-Fi session is blocked to protect your active VPN tunnel.`,
      };
      return;
    }

    launchingPackage = pkg;
    launchNotice = null;
    try {
      const config = buildLaunchConfig();
      const result = await invoke<LaunchAppResult>('launch_app_virtual_display', {
        config,
        packageName: pkg,
      });
      launchNotice = {
        tone: 'success',
        text: `${result.message} (PID ${result.pid})`,
      };
    } catch (err) {
      launchNotice = {
        tone: 'error',
        text: formatError(err),
      };
    } finally {
      launchingPackage = null;
    }
  }

  $effect(() => {
    const serial = readySerial;
    if (!adbFound || !serial) {
      packages = [];
      loadError = null;
      lastLoadedSerial = null;
      return;
    }
    if (serial !== lastLoadedSerial) {
      void refreshPackages(serial);
    }
  });
</script>

<div
  id="panel-apps"
  role="tabpanel"
  aria-labelledby="tab-apps"
  class="flex flex-col gap-3"
>
  <!-- Safety Notice for VPN / Network-Critical Packages -->
  <div
    class="flex items-start gap-2.5 rounded-md border border-warn-border bg-warn-bg px-3.5 py-2.5 text-[12px] text-warn"
    role="note"
  >
    <svg
      class="mt-0.5 h-4 w-4 shrink-0"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="2"
      aria-hidden="true"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M12 9v4m0 4h.01M10.29 3.86 1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0Z"
      />
    </svg>
    <p class="leading-relaxed">
      <span class="font-semibold">Remote VPN safety:</span>
      Avoid launching or toggling VPN/network-critical apps (such as
      <code
        class="rounded-xs border border-line-subtle bg-card px-1 py-0.5 font-mono text-[11px] text-ink-primary"
      >
        {PROTECTED_VPN_PACKAGE}
      </code>)
      over an active remote session.
      {#if isRemoteSession}
        <span class="font-semibold">
          Protected VPN packages are locked while connected over Wi-Fi.
        </span>
      {:else}
        Mirandro never force-stops, clears, or uninstalls protected VPN packages.
      {/if}
    </p>
  </div>

  <!-- Virtual Display App Launcher Card -->
  <section class="ui-card flex flex-col gap-3 p-4" aria-labelledby="apps-heading">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <div class="flex items-center gap-2">
        <h2 id="apps-heading" class="text-[14px] font-semibold text-ink-primary">
          Virtual Display Apps
        </h2>
        <span
          class="inline-flex items-center rounded-xs border border-line-subtle bg-tray px-1.5 py-0.5 text-[11px] font-medium text-ink-secondary tabular-nums"
        >
          {filteredPackages.length}{searchQuery.trim() ? ` / ${packages.length}` : ''}
        </span>
      </div>

      <button
        type="button"
        onclick={() => refreshPackages()}
        disabled={loading || !readySerial || !adbFound}
        aria-label="Refresh installed apps"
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
        <span>{loading ? 'Loading...' : 'Refresh'}</span>
      </button>
    </div>

    <!-- Search / Filter Bar -->
    <div class="flex flex-col gap-1">
      <label for="apps-filter-input" class="text-[11.5px] font-medium text-ink-secondary">
        Filter packages
      </label>
      <div class="relative flex items-center">
        <svg
          class="pointer-events-none absolute left-2.5 h-3.5 w-3.5 text-ink-muted"
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          stroke-width="2"
          aria-hidden="true"
        >
          <circle cx="11" cy="11" r="7" />
          <path stroke-linecap="round" d="m20 20-3.5-3.5" />
        </svg>
        <input
          id="apps-filter-input"
          type="text"
          value={searchQuery}
          oninput={(e) => {
            searchQuery = (e.currentTarget as HTMLInputElement).value;
          }}
          disabled={!readySerial || packages.length === 0}
          placeholder="Search third-party packages (e.g. firefox, music, chat)..."
          autocomplete="off"
          spellcheck="false"
          class="ui-input h-[32px] w-full pl-8 pr-16 font-mono placeholder:font-sans"
        />
        {#if searchQuery.trim().length > 0}
          <button
            type="button"
            onclick={() => {
              searchQuery = '';
            }}
            aria-label="Clear search filter"
            class="absolute right-1.5 rounded-xs px-2 py-0.5 text-[11px] font-medium text-ink-secondary transition-colors duration-[150ms] hover:bg-tray hover:text-ink-primary"
          >
            Clear
          </button>
        {/if}
      </div>
    </div>

    <!-- Launch Status Feedback -->
    {#if launchNotice}
      <div
        class="flex items-center justify-between gap-2 rounded-md border px-3 py-2 text-[12px] {launchNotice.tone ===
        'success'
          ? 'border-live-border bg-live-bg text-live'
          : launchNotice.tone === 'warning'
            ? 'border-warn-border bg-warn-bg text-warn'
            : 'border-danger-border bg-danger-bg text-danger'}"
        role={launchNotice.tone === 'error' ? 'alert' : 'status'}
      >
        <span class="min-w-0 break-words">{launchNotice.text}</span>
        <button
          type="button"
          onclick={() => {
            launchNotice = null;
          }}
          aria-label="Dismiss notification"
          class="shrink-0 text-[11.5px] font-semibold underline-offset-2 hover:underline"
        >
          Dismiss
        </button>
      </div>
    {/if}

    <!-- Package List States -->
    {#if !readySerial}
      <div
        class="rounded-md border border-dashed border-line-strong bg-window px-4 py-6 text-center text-[12.5px] text-ink-secondary"
      >
        Select an authorized ADB device to browse installed third-party apps and launch them in
        independent virtual displays.
      </div>
    {:else if loadError}
      <div
        class="rounded-md border border-danger-border bg-danger-bg px-3 py-2.5 text-[12px] text-danger"
        role="alert"
      >
        {loadError}
      </div>
    {:else if loading && packages.length === 0}
      <div
        class="rounded-md border border-line-subtle bg-window px-4 py-6 text-center text-[12.5px] text-ink-secondary"
      >
        Querying installed apps from {selectedDevice?.model ?? readySerial}...
      </div>
    {:else if packages.length === 0}
      <div
        class="rounded-md border border-dashed border-line-strong bg-window px-4 py-6 text-center text-[12.5px] text-ink-secondary"
      >
        No third-party packages found on this device. Click Refresh to query again.
      </div>
    {:else if filteredPackages.length === 0}
      <div
        class="rounded-md border border-dashed border-line-strong bg-window px-4 py-5 text-center text-[12.5px] text-ink-secondary"
      >
        No apps match
        <code class="font-mono font-medium text-ink-primary">{searchQuery.trim()}</code>.
        Clear the filter to see all {packages.length} installed packages.
      </div>
    {:else}
      <ul
        class="flex max-h-[320px] flex-col gap-1.5 overflow-y-auto pr-1"
        aria-label="Installed third-party Android packages"
      >
        {#each filteredPackages as pkg (pkg)}
          {@const protectedPkg = isProtectedVpn(pkg)}
          {@const cautionPkg = isNetworkCaution(pkg)}
          {@const blocked = isLaunchBlocked(pkg)}
          {@const isLaunching = launchingPackage === pkg}
          <li>
            <button
              type="button"
              onclick={() => handleLaunchApp(pkg)}
              disabled={!scrcpyFound || launchingPackage !== null || blocked}
              title={blocked
                ? 'Blocked while connected over a remote Wi-Fi session'
                : `Launch ${pkg} in a scrcpy virtual display`}
              class="flex w-full items-center justify-between gap-3 rounded-md border px-3 py-2 text-left transition-colors duration-[150ms] disabled:opacity-60 {blocked
                ? 'border-warn-border bg-warn-bg'
                : cautionPkg
                  ? 'border-warn-border bg-window hover:bg-card-hover'
                  : 'border-line-subtle bg-window hover:border-line-strong hover:bg-card-hover'}"
            >
              <div class="min-w-0 flex-1">
                <div class="flex flex-wrap items-center gap-2">
                  <span class="truncate text-[13px] font-medium text-ink-primary">
                    {shortLabel(pkg)}
                  </span>
                  {#if protectedPkg}
                    <span
                      class="rounded-xs border border-warn-border bg-warn-bg px-1.5 py-0.5 text-[11px] font-medium text-warn"
                    >
                      Protected VPN
                    </span>
                  {:else if cautionPkg}
                    <span
                      class="rounded-xs border border-warn-border bg-warn-bg px-1.5 py-0.5 text-[11px] font-medium text-warn"
                    >
                      VPN / Network
                    </span>
                  {/if}
                </div>
                <p class="mt-0.5 truncate font-mono text-[11.5px] text-ink-secondary">
                  {pkg}
                </p>
              </div>

              <span
                class="shrink-0 rounded-sm border px-2.5 py-1 text-[11.5px] font-medium {blocked
                  ? 'border-warn-border bg-card text-warn'
                  : isLaunching
                    ? 'border-line-selected bg-selected text-accent-text'
                    : 'border-line-strong bg-card text-ink-primary'}"
              >
                {#if blocked}
                  Protected
                {:else if isLaunching}
                  Launching...
                {:else}
                  Launch
                {/if}
              </span>
            </button>
          </li>
        {/each}
      </ul>
    {/if}

    <div
      class="flex flex-wrap items-center justify-between gap-2 border-t border-line-subtle pt-2.5 text-[11.5px] text-ink-muted"
    >
      <span>
        Opens each app in its own
        <code class="font-mono text-ink-secondary">scrcpy --new-display</code> window.
      </span>
      <span class="tabular-nums">Uses active quality &amp; audio settings</span>
    </div>
  </section>
</div>
