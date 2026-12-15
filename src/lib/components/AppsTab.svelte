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
      // Guard against stale async responses if user switched device mid-request.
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
  class="flex flex-col gap-3.5"
>
  <!-- Safety Notice for VPN / Network-Critical Packages -->
  <div
    class="flex items-start gap-2.5 rounded-lg border border-amber-500/30 bg-amber-500/10 px-3.5 py-2.5 text-xs text-amber-200"
    role="note"
  >
    <svg
      class="mt-0.5 h-4 w-4 shrink-0 text-amber-300"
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
      <span class="font-semibold text-amber-100">Remote VPN safety:</span>
      Avoid launching or toggling VPN/network-critical apps (such as
      <code class="rounded bg-surface-base/70 px-1 py-0.5 font-mono text-[11px] text-amber-100">
        {PROTECTED_VPN_PACKAGE}
      </code>)
      over an active remote session.
      {#if isRemoteSession}
        <span class="font-medium text-amber-100">
          Protected VPN packages are locked while connected over Wi-Fi.
        </span>
      {:else}
        Mirandro never force-stops, clears, or uninstalls protected VPN packages.
      {/if}
    </p>
  </div>

  <!-- Virtual Display App Launcher Card -->
  <section
    class="rounded-lg border border-white/[0.08] bg-surface-elevated"
    aria-labelledby="apps-heading"
  >
    <div class="flex flex-wrap items-center justify-between gap-3 border-b border-white/[0.08] px-4 py-2.5">
      <div class="flex items-center gap-2">
        <h2 id="apps-heading" class="text-sm font-medium text-zinc-100">Virtual Display Apps</h2>
        <span
          class="rounded-md border border-white/[0.08] bg-surface-card px-2 py-0.5 text-[11px] font-medium text-zinc-400 tabular-nums"
        >
          {filteredPackages.length}{searchQuery.trim() ? ` / ${packages.length}` : ''}
        </span>
      </div>

      <button
        type="button"
        onclick={() => refreshPackages()}
        disabled={loading || !readySerial || !adbFound}
        aria-label="Refresh installed apps"
        class="inline-flex items-center gap-1.5 rounded-md border border-white/[0.1] bg-surface-card px-2.5 py-1 text-xs font-medium text-zinc-200 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
      >
        <svg
          class="h-3.5 w-3.5 {loading ? 'animate-spin motion-reduce:animate-none' : ''}"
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

    <div class="flex flex-col gap-3 p-3.5">
      <!-- Search / Filter Bar -->
      <div class="relative flex items-center">
        <svg
          class="pointer-events-none absolute left-2.5 h-3.5 w-3.5 text-zinc-500"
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
          type="text"
          value={searchQuery}
          oninput={(e) => {
            searchQuery = (e.currentTarget as HTMLInputElement).value;
          }}
          disabled={!readySerial || packages.length === 0}
          placeholder="Filter third-party packages (e.g. firefox, music, chat)..."
          autocomplete="off"
          spellcheck="false"
          aria-label="Filter installed apps"
          class="w-full rounded-md border border-white/[0.1] bg-surface-base py-1.5 pl-8 pr-16 font-mono text-xs text-zinc-100 placeholder:font-sans placeholder:text-zinc-500 focus:border-emerald-400/60 focus:outline-none focus:ring-1 focus:ring-emerald-400/40 disabled:cursor-not-allowed disabled:opacity-50"
        />
        {#if searchQuery.trim().length > 0}
          <button
            type="button"
            onclick={() => {
              searchQuery = '';
            }}
            aria-label="Clear search filter"
            class="absolute right-2 rounded px-1.5 py-0.5 text-[11px] text-zinc-400 transition-colors hover:bg-surface-hover hover:text-zinc-200"
          >
            Clear
          </button>
        {/if}
      </div>

      <!-- Launch Status Feedback -->
      {#if launchNotice}
        <div
          class="flex items-center justify-between gap-2 rounded-md border px-3 py-2 text-xs {launchNotice.tone ===
          'success'
            ? 'border-emerald-500/25 bg-emerald-500/10 text-emerald-200'
            : launchNotice.tone === 'warning'
              ? 'border-amber-500/30 bg-amber-500/10 text-amber-200'
              : 'border-rose-500/25 bg-rose-500/10 text-rose-200'}"
          role={launchNotice.tone === 'error' ? 'alert' : 'status'}
        >
          <span class="min-w-0 break-words">{launchNotice.text}</span>
          <button
            type="button"
            onclick={() => {
              launchNotice = null;
            }}
            aria-label="Dismiss notification"
            class="shrink-0 text-[11px] opacity-70 hover:opacity-100"
          >
            Dismiss
          </button>
        </div>
      {/if}

      <!-- Package List States -->
      {#if !readySerial}
        <div
          class="rounded-md border border-dashed border-white/[0.1] bg-surface-card/40 px-4 py-6 text-center text-xs text-zinc-400"
        >
          Select an authorized ADB device to browse installed third-party apps and launch them in
          independent virtual displays.
        </div>
      {:else if loadError}
        <div
          class="rounded-md border border-rose-500/25 bg-rose-500/10 px-3 py-2.5 text-xs text-rose-200"
          role="alert"
        >
          {loadError}
        </div>
      {:else if loading && packages.length === 0}
        <div
          class="rounded-md border border-white/[0.06] bg-surface-card/40 px-4 py-6 text-center text-xs text-zinc-400"
        >
          Querying installed apps from {selectedDevice?.model ?? readySerial}...
        </div>
      {:else if packages.length === 0}
        <div
          class="rounded-md border border-dashed border-white/[0.1] bg-surface-card/40 px-4 py-6 text-center text-xs text-zinc-400"
        >
          No third-party packages found on this device.
        </div>
      {:else if filteredPackages.length === 0}
        <div
          class="rounded-md border border-dashed border-white/[0.1] bg-surface-card/40 px-4 py-5 text-center text-xs text-zinc-400"
        >
          No apps match <code class="font-mono text-zinc-200">{searchQuery.trim()}</code>.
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
                class="flex w-full items-center justify-between gap-3 rounded-md border px-3 py-2 text-left transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed {blocked
                  ? 'border-amber-500/25 bg-amber-500/[0.06] opacity-75'
                  : cautionPkg
                    ? 'border-amber-500/25 bg-surface-card hover:bg-amber-500/[0.08]'
                    : 'border-white/[0.08] bg-surface-card hover:border-emerald-500/35 hover:bg-surface-hover'}"
              >
                <div class="min-w-0 flex-1">
                  <div class="flex flex-wrap items-center gap-2">
                    <span class="truncate text-xs font-medium text-zinc-100">
                      {shortLabel(pkg)}
                    </span>
                    {#if protectedPkg}
                      <span
                        class="rounded border border-amber-500/35 bg-amber-500/15 px-1.5 py-0.5 text-[10px] font-medium text-amber-200"
                      >
                        Protected VPN
                      </span>
                    {:else if cautionPkg}
                      <span
                        class="rounded border border-amber-500/30 bg-amber-500/10 px-1.5 py-0.5 text-[10px] font-medium text-amber-300"
                      >
                        VPN / Network
                      </span>
                    {/if}
                  </div>
                  <p class="truncate font-mono text-[11px] text-zinc-400">
                    {pkg}
                  </p>
                </div>

                <span
                  class="shrink-0 rounded-md border px-2.5 py-1 text-[11px] font-medium {blocked
                    ? 'border-amber-500/30 bg-surface-base/70 text-amber-300'
                    : isLaunching
                      ? 'border-emerald-400/40 bg-emerald-500/20 text-emerald-200'
                      : 'border-white/[0.1] bg-surface-base/80 text-zinc-200'}"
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
    </div>

    <div
      class="flex flex-wrap items-center justify-between gap-2 border-t border-white/[0.08] bg-surface-card/40 px-4 py-2 text-[11px] text-zinc-500"
    >
      <span>Opens each app in its own <code class="font-mono text-zinc-400">scrcpy --new-display</code> window.</span>
      <span class="tabular-nums">Uses active quality &amp; audio settings</span>
    </div>
  </section>
</div>
