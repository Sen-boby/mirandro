<script lang="ts">
  import { onMount } from 'svelte';

  let { mode, onClose }: {
    mode: 'setup_guide' | 'how_to_fix';
    onClose: () => void;
  } = $props();

  let dialog: HTMLDialogElement;
  let setup = $derived(mode === 'setup_guide');
  onMount(() => dialog.showModal());
</script>

<dialog bind:this={dialog} class="ui-card" aria-labelledby="help-title" onclose={onClose}
  onclick={(event) => { if (event.target === dialog) dialog.close(); }}>
  <div class="guide">
    <div class="flex items-center justify-between gap-3">
      <h2 id="help-title" class="text-lg font-semibold">
        {setup ? 'Windows & Phone Setup Guide' : 'Fix Windows Security Block'}
      </h2>
      <button class="pill" onclick={() => dialog.close()}>Close</button>
    </div>
    {#if setup}
      <section>
        <h3>Windows USB Driver</h3>
        Try a data-capable USB cable and another port. Install the Google USB Driver for Google phones
        or your phone brand’s official USB driver.
      </section>
      <section>
        <h3>Xiaomi / Redmi / POCO</h3>
        In Developer Options, enable <strong>USB Debugging</strong> and
        <strong>USB Debugging (Security Settings)</strong>.
      </section>
      <section>
        <h3>Oppo / Realme / Vivo</h3>
        In Developer Options, enable <strong>USB Debugging</strong> and turn on
        <strong>Disable Permission Monitoring</strong>.
      </section>
    {:else}
      <section>
        <h3>1. Check the alert</h3>
        Open Windows Security › Virus &amp; threat protection › Protection history.
        Check the file path and verify the Mirandro download before proceeding.
      </section>
      <section>
        <h3>2. Restore a verified file</h3>
        Only for a confirmed false alarm, choose Restore for the quarantined file,
        then Allow on device if prompted.
      </section>
      <section>
        <h3>3. Review exclusions</h3>
        Under Virus &amp; threat protection › Manage settings › Exclusions, use Add or remove exclusions
        only if needed. Limit any exception to the verified engine file in the Mirandro folder.
      </section>
      <p>In Settings › Engine &amp; Diagnostics, choose Built-in Engine or System PATH, then Recheck Engine.</p>
    {/if}
  </div>
</dialog>

<style>
  dialog {
    margin: auto;
    width: min(480px, 92vw);
    max-height: 90vh;
    color: var(--text-primary);
    padding: 0;
  }
  dialog::backdrop { background: color-mix(in srgb, var(--bg-canvas) 75%, transparent); }
  .guide { display: grid; gap: 10px; padding: 18px; }
  section { background: var(--bg-surface-alt); border-radius: var(--radius-tile); padding: 12px; }
  h3 { font-weight: 650; margin-bottom: 4px; }
</style>
