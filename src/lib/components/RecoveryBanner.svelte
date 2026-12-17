<script lang="ts">
  import { invoke } from '@tauri-apps/api/core';
  import { onDestroy } from 'svelte';
  import type { FriendlyError, MirrorConfig, RecoveryAction } from '../types';

  let { error, resetting, scanning, onAction, buildConfig }: {
    error: FriendlyError;
    resetting: boolean;
    scanning: boolean;
    onAction: (action: RecoveryAction) => void;
    buildConfig: () => MirrorConfig;
  } = $props();

  const labels = {
    retry: 'Retry',
    reset_connection: 'Reset Connection',
    setup_guide: 'Setup Guide',
    how_to_fix: 'How to Fix',
  };

  let copying = $state(false);
  let copied = $state(false);
  let failed = $state(false);
  let manualReport = $state('');
  let timer: ReturnType<typeof setTimeout> | undefined;
  onDestroy(() => clearTimeout(timer));

  async function copyReport() {
    copying = true;
    failed = false;
    manualReport = '';
    try {
      const report = await invoke<string>('build_error_report', { options: buildConfig() });
      try {
        await navigator.clipboard.writeText(report);
        copied = true;
        timer = setTimeout(() => copied = false, 2000);
      } catch {
        manualReport = report;
      }
    } catch {
      failed = true;
    } finally {
      copying = false;
    }
  }
</script>

<div class="ui-card flex flex-wrap items-center gap-2 mb-3 p-3">
  <p class="flex-auto basis-56" role="alert">{error.message}</p>
  {#each [error.primary_action, error.secondary_action] as action}
    {#if action}
      <button class="pill" disabled={action === 'reset_connection' ? resetting : action === 'retry' && (scanning || resetting)}
        onclick={() => onAction(action)}>
        {action === 'reset_connection' && resetting ? 'Resetting...' : labels[action]}
      </button>
    {/if}
  {/each}
  {#if error.can_copy_report}
    <button class="pill" disabled={copying || copied} aria-live="polite" onclick={copyReport}>
      {copied ? 'Copied' : 'Copy Error Details'}
    </button>
    {#if failed}
      <p role="alert">Could not prepare error details.</p>
    {:else if manualReport}
      <label class="w-full">Clipboard unavailable. Copy these details manually.
        <textarea class="ui-input w-full p-2" readonly value={manualReport} onfocus={(e) => e.currentTarget.select()}></textarea>
      </label>
    {/if}
  {/if}
</div>
