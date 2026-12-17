<script lang="ts">
  import Icon from './Icon.svelte';
  import { onMount } from 'svelte';
  import { invoke } from '@tauri-apps/api/core';
  import { getCurrentWebview } from '@tauri-apps/api/webview';
  import type { UnlistenFn } from '@tauri-apps/api/event';
  import type {
    AdbDevice,
    FileActionResult,
    FileTransferAction,
  } from '../types';

  interface Props {
    selectedDevice: AdbDevice | null;
    adbFound: boolean;
    active: boolean;
  }

  interface TransferEntry {
    id: number;
    bytes: number | null;
    name: string;
    action: FileTransferAction;
    status: 'queued' | 'running' | 'success' | 'error';
    message: string;
  }

  let { selectedDevice, adbFound, active }: Props = $props();
  let picking = $state(false);
  let completed = $state(0);
  let total = $state(0);

  function fileSize(bytes: number) {
    const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB'];
    let index = 0;
    while (bytes >= 1024 && index < units.length - 1) {
      bytes /= 1024;
      index++;
    }
    return bytes.toFixed(index ? 1 : 0) + ' ' + units[index];
  }

  async function chooseFiles() {
    const serial = readySerial;
    picking = true;
    try {
      const paths = await invoke<string[]>('pick_transfer_files');
      if (active && serial === readySerial) await processDroppedPaths(paths);
    } catch {
      dropError = 'Could not open the file picker.';
    } finally {
      picking = false;
    }
  }

  const DEFAULT_DEST_DIR = '/sdcard/Download/';

  let destDir = $state(DEFAULT_DEST_DIR);
  let isDragOver = $state(false);
  let transferBusy = $state(false);
  let transfers = $state<TransferEntry[]>([]);
  let dropError = $state<string | null>(null);
  let nextTransferId = 1;

  let readySerial = $derived(
    selectedDevice && selectedDevice.state === 'device' ? selectedDevice.serial : null
  );
  let canTransfer = $derived(Boolean(readySerial && adbFound));

  function basename(path: string): string {
    const normalized = path.replace(/\\/g, '/').replace(/\/+$/, '');
    const idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.slice(idx + 1) : normalized;
  }

  function classifyFile(path: string): FileTransferAction {
    const name = basename(path);
    const dot = name.lastIndexOf('.');
    if (dot > 0 && name.slice(dot + 1).toLowerCase() === 'apk') {
      return 'install_apk';
    }
    return 'push_file';
  }

  function formatError(err: unknown): string {
    if (err instanceof Error && err.message) {
      return err.message;
    }
    return String(err);
  }

  async function processDroppedPaths(paths: string[]) {
    if (transferBusy || paths.length === 0) {
      return;
    }

    const serial = readySerial;
    if (!serial || !adbFound) {
      dropError = 'Connect a phone to transfer files';
      return;
    }

    dropError = null;
    const targetDir = destDir.trim() || DEFAULT_DEST_DIR;
    const batch: TransferEntry[] = paths.map((path) => ({
      id: nextTransferId++,
      bytes: null,
      name: basename(path),
      action: classifyFile(path),
      status: 'queued',
      message: '',
    }));

    total = batch.length;
    completed = 0;
    // Keep the full active batch visible, even for drops larger than the history limit.
    transfers = [...batch, ...transfers.slice(0, Math.max(0, 20 - batch.length))];
    transferBusy = true;

    try {
      for (const [index, item] of batch.entries()) {
        updateTransfer(item.id, { status: 'running' });

        try {
          const result =
            item.action === 'install_apk'
              ? await invoke<FileActionResult>('install_apk', {
                  serial,
                  path: paths[index],
                })
              : await invoke<FileActionResult>('push_file', {
                  serial,
                  path: paths[index],
                  destDir: targetDir,
                });

          updateTransfer(item.id, {
            status: result.success ? 'success' : 'error',
            bytes: result.bytes,
            message: result.success ? '' : result.message,
          });
        } catch (err) {
          updateTransfer(item.id, {
            status: 'error',
            message: formatError(err),
          });
        }
        completed++;
      }
    } finally {
      transferBusy = false;
    }
  }

  function updateTransfer(id: number, patch: Partial<TransferEntry>) {
    transfers = transfers.map((entry) =>
      entry.id === id ? { ...entry, ...patch } : entry
    );
  }

  onMount(() => {
    let unlisten: UnlistenFn | null = null;
    let disposed = false;

    void (async () => {
      try {
        const stop = await getCurrentWebview().onDragDropEvent((event) => {
          if (disposed || !active || picking || transferBusy || !canTransfer) return;
          if (event.payload.type === 'enter' || event.payload.type === 'over') {
            isDragOver = true;
          } else if (event.payload.type === 'leave') {
            isDragOver = false;
          } else if (event.payload.type === 'drop') {
            isDragOver = false;
            void processDroppedPaths(event.payload.paths);
          }
        });

        if (disposed) {
          stop();
        } else {
          unlisten = stop;
        }
      } catch {
        // Ignore when previewing outside Tauri desktop runtime.
      }
    })();

    return () => {
      disposed = true;
      unlisten?.();
    };
  });
  $effect(() => {
    if (!active || !canTransfer) isDragOver = false;
  });
</script>

<div id="panel-files" role="tabpanel" aria-labelledby="tab-files" hidden={!active}>
  {#if !canTransfer}
    <div class="ui-card empty-state" role="status"><Icon name="upload" />Connect a phone to transfer files</div>
  {:else}
    <div class="secondary-grid">
      <section class="ui-card bento">
        <h2>Send files</h2>
        <button class="dropzone flex flex-col items-center gap-2 rounded-md bg-tray py-7 enabled:hover:bg-card-hover"
          class:dragging={isDragOver} disabled={transferBusy || picking} onclick={chooseFiles}>
          <Icon name="upload" />
          <strong>{transferBusy ? 'Transferring…' : isDragOver ? 'Drop to send' : 'Drop files or choose files'}</strong>
          <span class="text-xs text-ink-muted">APKs install automatically</span>
        </button>
        <label class="text-xs text-ink-muted" for="destination">Phone folder</label>
        <div class="flex gap-2">
          <input id="destination" class="ui-input h-8 min-w-0 flex-1 px-3" bind:value={destDir}
            disabled={transferBusy} placeholder={DEFAULT_DEST_DIR} autocomplete="off" spellcheck="false" />
          {#if destDir !== DEFAULT_DEST_DIR}
            <button class="pill" disabled={transferBusy} onclick={() => destDir = DEFAULT_DEST_DIR}>Reset</button>
          {/if}
        </div>
        {#if dropError}<p role="alert">{dropError}</p>{/if}
      </section>
      <section class="ui-card bento tabular-nums">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h2>Recent transfers</h2>
          {#if transfers.length}
            <span role="status">{completed} / {total} processed</span>
            {#if !transferBusy}
              <button class="pill" onclick={() => transfers = []}>Clear</button>
            {/if}
          {/if}
        </div>
        {#if transferBusy}
          <progress class="w-full" aria-label="Files processed" value={completed} max={total}></progress>
        {/if}
        {#if !transfers.length}
          <p class="text-ink-muted">No transfers yet</p>
        {:else}
          <ul class="flex flex-col gap-3" aria-label="Transfer results">
            {#each transfers as item (item.id)}
              <li>
                <div class="flex items-center justify-between gap-2">
                  <span class="truncate" title={item.name}>{item.name}</span>
                  <span class="shrink-0 text-xs" class:text-live={item.status === 'success'}
                    class:text-danger={item.status === 'error'}>
                    {item.status === 'success' ? (item.action === 'install_apk' ? 'Installed' : 'Sent')
                      : item.status === 'error' ? 'Failed' : item.status === 'queued' ? 'Queued'
                      : item.action === 'install_apk' ? 'Installing…' : 'Sending…'}
                  </span>
                </div>
                {#if item.bytes !== null}<span class="text-xs text-ink-muted">{fileSize(item.bytes)}</span>{/if}
                {#if item.message}<p role="alert">{item.message}</p>{/if}
              </li>
            {/each}
          </ul>
        {/if}
      </section>
    </div>
  {/if}
</div>
