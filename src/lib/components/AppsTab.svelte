<script lang="ts">
  import { invoke } from '@tauri-apps/api/core';
  import Icon from './Icon.svelte';
  import type { AdbDevice, MirrorConfig } from '../types';

  interface Props {
    refreshVersion: number;
    selectedDevice: AdbDevice | null;
    adbFound: boolean;
    scrcpyFound: boolean;
    buildLaunchConfig: () => MirrorConfig;
  }

  let { refreshVersion, selectedDevice, adbFound, scrcpyFound, buildLaunchConfig }: Props = $props();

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
      await invoke('launch_app_virtual_display', {
        config,
        packageName: pkg,
      });
      launchNotice = {
        tone: 'success',
        text: `Opened ${shortLabel(pkg)}`,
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
    // The phone bar also reloads packages when the selected phone stays the same.
    void refreshVersion;
    const serial = readySerial;
    launchNotice = null;
    packages = [];
    loadError = null;
    loading = false;
    if (!adbFound || !serial) return;

    let stale = false;
    loading = true;
    invoke<string[]>('list_installed_apps', { serial })
      .then((list) => {
        if (!stale) packages = list;
      })
      .catch((error) => {
        if (!stale) loadError = formatError(error);
      })
      .finally(() => {
        if (!stale) loading = false;
      });
    return () => { stale = true; };
  });
</script>

<div id="panel-apps" role="tabpanel" aria-labelledby="tab-apps">
  {#if !readySerial}
    <div class="ui-card empty-state" role="status"><Icon name="apps" />Connect a phone to view apps</div>
  {:else}
    <section class="ui-card bento">
      <div class="flex items-center gap-3">
        <label class="relative flex flex-1 items-center">
          <span class="absolute left-3 text-ink-muted"><Icon name="search" /></span>
          <input class="ui-input h-10 w-full rounded-pill pl-10 pr-4" type="search"
            aria-label="Search apps" placeholder="Search apps" bind:value={searchQuery}
            autocomplete="off" spellcheck="false" />
        </label>
        <span class="text-ink-muted tabular-nums" role="status">
          {loading ? 'Loading…' : filteredPackages.length === 1 ? '1 app' : filteredPackages.length + ' apps'}
        </span>
      </div>
      {#if launchNotice}
        <div class="flex items-center justify-between gap-2" role="status">
          <span class:text-danger={launchNotice.tone === 'error'}>{launchNotice.text}</span>
          <button class="pill" onclick={() => launchNotice = null}>Dismiss</button>
        </div>
      {/if}
      {#if loadError}
        <p role="alert">{loadError}</p>
      {:else if !loading && !filteredPackages.length}
        <p class="py-6 text-center text-ink-muted">{packages.length ? 'No matching apps' : 'No installed apps found'}</p>
      {:else}
        <ul class="grid grid-cols-1 gap-2 sm:grid-cols-2" aria-label="Installed apps">
          {#each filteredPackages as pkg (pkg)}
            {@const blocked = isLaunchBlocked(pkg)}
            <li class="min-w-0">
              <button class="flex w-full items-center justify-between gap-2 rounded-md bg-tray p-3 text-left enabled:hover:bg-card-hover"
                disabled={!scrcpyFound || launchingPackage !== null || blocked}
                title={blocked ? 'Protected while connected over Wi-Fi' : pkg}
                onclick={() => handleLaunchApp(pkg)}>
                <span class="min-w-0">
                  <strong class="block truncate">{shortLabel(pkg)}</strong>
                  <span class="block truncate text-xs text-ink-muted">{pkg}</span>
                  {#if isNetworkCaution(pkg)}
                    <span class="text-xs">{isProtectedVpn(pkg) ? 'Protected VPN' : 'VPN / Network'}</span>
                  {/if}
                </span>
                <span class="text-xs font-semibold">
                  {blocked ? 'Locked' : launchingPackage === pkg ? 'Opening…' : 'Launch'}
                </span>
              </button>
            </li>
          {/each}
        </ul>
      {/if}
    </section>
  {/if}
</div>
