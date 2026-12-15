<script lang="ts">
  import { onMount } from 'svelte';
  import { invoke } from '@tauri-apps/api/core';
  import type { DependencyStatus } from './lib/types';

  let status = $state<DependencyStatus | null>(null);
  let loading = $state(true);
  let errorMessage = $state<string | null>(null);
  let lastCheckedAt = $state<string | null>(null);

  function formatOsName(os: string | undefined): string {
    switch (os) {
      case 'macos':
        return 'macOS';
      case 'windows':
        return 'Windows';
      case 'linux':
        return 'Linux';
      default:
        return os ? os : 'Detecting...';
    }
  }

  function installHint(os: string | undefined): string {
    switch (os) {
      case 'macos':
        return 'brew install scrcpy';
      case 'windows':
        return 'winget install Genymobile.scrcpy';
      case 'linux':
        return 'sudo apt install scrcpy adb';
      default:
        return 'Install scrcpy and Android Platform Tools (adb) and add them to PATH.';
    }
  }

  let allReady = $derived(Boolean(status?.scrcpy_found && status?.adb_found));
  let missingAny = $derived(Boolean(status && (!status.scrcpy_found || !status.adb_found)));

  async function refreshDependencies() {
    loading = true;
    errorMessage = null;
    try {
      const result = await invoke<DependencyStatus>('check_dependencies');
      status = result;
      lastCheckedAt = new Date().toLocaleTimeString([], {
        hour: '2-digit',
        minute: '2-digit',
        second: '2-digit',
      });
    } catch (err) {
      const details = err instanceof Error ? err.message : String(err);
      errorMessage = details || 'Unable to reach Mirandro backend.';
    } finally {
      loading = false;
    }
  }

  onMount(() => {
    void refreshDependencies();
  });
</script>

<main class="min-h-full bg-surface-base text-zinc-100">
  <div class="mx-auto flex max-w-2xl flex-col gap-6 px-6 py-8">
    <header class="flex items-start justify-between gap-4 border-b border-white/[0.08] pb-5">
      <div class="space-y-1">
        <div class="flex items-center gap-2.5">
          <h1 class="text-xl font-semibold tracking-tight text-zinc-50">Mirandro</h1>
          <span
            class="rounded-md border border-white/[0.08] bg-surface-card px-2 py-0.5 text-xs font-medium text-zinc-300 tabular-nums"
          >
            v2.0
          </span>
        </div>
        <p class="text-sm text-zinc-400">
          Cross-platform desktop companion for <code class="font-mono text-zinc-300">scrcpy</code>
          and <code class="font-mono text-zinc-300">adb</code>.
        </p>
      </div>

      <div
        class="inline-flex items-center gap-2 rounded-lg border border-white/[0.08] bg-surface-elevated px-3 py-1.5 text-xs font-medium text-zinc-300"
        aria-label="Detected operating system"
      >
        <span class="h-1.5 w-1.5 rounded-full bg-zinc-400"></span>
        <span>{formatOsName(status?.os)}</span>
      </div>
    </header>

    <section
      class="rounded-lg border border-white/[0.08] bg-surface-elevated"
      aria-labelledby="deps-heading"
    >
      <div class="flex items-center justify-between gap-4 border-b border-white/[0.08] px-4 py-3">
        <div class="flex items-center gap-2.5">
          <h2 id="deps-heading" class="text-sm font-medium text-zinc-100">
            System Dependencies
          </h2>
          {#if status && !loading}
            <span
              class="inline-flex items-center gap-1.5 rounded-md px-2 py-0.5 text-xs font-medium {allReady
                ? 'bg-emerald-500/15 text-emerald-300'
                : 'bg-amber-500/15 text-amber-300'}"
            >
              <span
                class="h-1.5 w-1.5 rounded-full {allReady ? 'bg-emerald-400' : 'bg-amber-400'}"
              ></span>
              {allReady ? 'Ready' : 'Action Needed'}
            </span>
          {/if}
        </div>

        <button
          type="button"
          onclick={refreshDependencies}
          disabled={loading}
          aria-label="Refresh dependency status"
          class="inline-flex items-center gap-2 rounded-md border border-white/[0.1] bg-surface-card px-3 py-1.5 text-xs font-medium text-zinc-200 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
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
          <span>{loading ? 'Checking...' : 'Refresh'}</span>
        </button>
      </div>

      {#if errorMessage}
        <div class="px-4 py-4">
          <div
            class="rounded-md border border-rose-500/25 bg-rose-500/10 px-3.5 py-2.5 text-xs text-rose-200"
            role="alert"
          >
            <p class="font-medium text-rose-100">Dependency check failed</p>
            <p class="mt-0.5 text-rose-200/80">{errorMessage}</p>
          </div>
        </div>
      {:else}
        <div class="divide-y divide-white/[0.06]">
          <div class="flex items-center justify-between gap-4 px-4 py-3.5">
            <div class="min-w-0">
              <div class="flex items-center gap-2">
                <span class="font-mono text-sm font-medium text-zinc-100">scrcpy</span>
                <span class="text-xs text-zinc-500">Screen mirroring engine</span>
              </div>
              <p class="mt-0.5 truncate font-mono text-xs text-zinc-400 tabular-nums">
                {#if loading && !status}
                  Probing PATH...
                {:else if status?.scrcpy_found}
                  {status.scrcpy_version ?? 'Detected'}
                {:else}
                  Not found on PATH
                {/if}
              </p>
            </div>

            {#if loading && !status}
              <span
                class="rounded-md border border-white/[0.08] bg-surface-card px-2.5 py-1 text-xs font-medium text-zinc-400"
              >
                Checking
              </span>
            {:else if status?.scrcpy_found}
              <span
                class="inline-flex items-center gap-1.5 rounded-md border border-emerald-500/25 bg-emerald-500/10 px-2.5 py-1 text-xs font-medium text-emerald-300"
              >
                <span class="h-1.5 w-1.5 rounded-full bg-emerald-400"></span>
                Found
              </span>
            {:else}
              <span
                class="inline-flex items-center gap-1.5 rounded-md border border-rose-500/25 bg-rose-500/10 px-2.5 py-1 text-xs font-medium text-rose-300"
              >
                <span class="h-1.5 w-1.5 rounded-full bg-rose-400"></span>
                Missing
              </span>
            {/if}
          </div>

          <div class="flex items-center justify-between gap-4 px-4 py-3.5">
            <div class="min-w-0">
              <div class="flex items-center gap-2">
                <span class="font-mono text-sm font-medium text-zinc-100">adb</span>
                <span class="text-xs text-zinc-500">Android Debug Bridge</span>
              </div>
              <p class="mt-0.5 truncate font-mono text-xs text-zinc-400 tabular-nums">
                {#if loading && !status}
                  Probing PATH...
                {:else if status?.adb_found}
                  {status.adb_version ?? 'Detected'}
                {:else}
                  Not found on PATH
                {/if}
              </p>
            </div>

            {#if loading && !status}
              <span
                class="rounded-md border border-white/[0.08] bg-surface-card px-2.5 py-1 text-xs font-medium text-zinc-400"
              >
                Checking
              </span>
            {:else if status?.adb_found}
              <span
                class="inline-flex items-center gap-1.5 rounded-md border border-emerald-500/25 bg-emerald-500/10 px-2.5 py-1 text-xs font-medium text-emerald-300"
              >
                <span class="h-1.5 w-1.5 rounded-full bg-emerald-400"></span>
                Found
              </span>
            {:else}
              <span
                class="inline-flex items-center gap-1.5 rounded-md border border-rose-500/25 bg-rose-500/10 px-2.5 py-1 text-xs font-medium text-rose-300"
              >
                <span class="h-1.5 w-1.5 rounded-full bg-rose-400"></span>
                Missing
              </span>
            {/if}
          </div>
        </div>
      {/if}

      {#if missingAny}
        <div class="border-t border-white/[0.08] bg-surface-card/60 px-4 py-3">
          <p class="text-xs text-zinc-400">
            Install missing tools and click <span class="text-zinc-200">Refresh</span>:
            <code
              class="ml-1.5 rounded bg-surface-base px-1.5 py-0.5 font-mono text-[11px] text-amber-200"
            >
              {installHint(status?.os)}
            </code>
          </p>
        </div>
      {/if}
    </section>

    <footer class="flex items-center justify-between text-xs text-zinc-500">
      <span>Phase 0 &middot; Environment Verification</span>
      {#if lastCheckedAt}
        <span class="tabular-nums">Last checked {lastCheckedAt}</span>
      {/if}
    </footer>
  </div>
</main>
