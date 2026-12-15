<script lang="ts">
  import { onMount } from 'svelte';
  import { invoke } from '@tauri-apps/api/core';
  import { getCurrentWebview } from '@tauri-apps/api/webview';
  import type { UnlistenFn } from '@tauri-apps/api/event';
  import type {
    AdbDevice,
    FileActionResult,
    FileTransferAction,
    ScreenshotNotice,
  } from '../types';

  interface Props {
    selectedDevice: AdbDevice | null;
    adbFound: boolean;
    defaultScreenshotsDir: string | null;
    lastScreenshotPath: string | null;
    screenshotBusy: boolean;
    screenshotNotice: ScreenshotNotice | null;
    openingFolder: boolean;
    screenshotOpenError: string | null;
    onTakeScreenshot: () => void;
    onOpenFolder: (path: string) => void;
  }

  interface TransferEntry {
    id: number;
    path: string;
    name: string;
    action: FileTransferAction;
    status: 'queued' | 'running' | 'success' | 'error';
    message: string;
  }

  let {
    selectedDevice,
    adbFound,
    defaultScreenshotsDir,
    lastScreenshotPath,
    screenshotBusy,
    screenshotNotice,
    openingFolder,
    screenshotOpenError,
    onTakeScreenshot,
    onOpenFolder,
  }: Props = $props();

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
    if (paths.length === 0) {
      return;
    }

    const serial = readySerial;
    if (!serial || !adbFound) {
      dropError = 'Connect and select a ready ADB device before dropping files.';
      return;
    }

    dropError = null;
    const targetDir = destDir.trim() || DEFAULT_DEST_DIR;
    const batch: TransferEntry[] = paths.map((path) => {
      const action = classifyFile(path);
      return {
        id: nextTransferId++,
        path,
        name: basename(path),
        action,
        status: 'queued',
        message: action === 'install_apk' ? 'Queued for APK install...' : `Queued for push to ${targetDir}`,
      };
    });

    transfers = [...batch, ...transfers].slice(0, 20);
    transferBusy = true;

    try {
      for (const item of batch) {
        updateTransfer(item.id, {
          status: 'running',
          message:
            item.action === 'install_apk'
              ? `Installing ${item.name}...`
              : `Pushing ${item.name} to ${targetDir}...`,
        });

        try {
          const result =
            item.action === 'install_apk'
              ? await invoke<FileActionResult>('install_apk', {
                  serial,
                  path: item.path,
                })
              : await invoke<FileActionResult>('push_file', {
                  serial,
                  path: item.path,
                  destDir: targetDir,
                });

          updateTransfer(item.id, {
            status: result.success ? 'success' : 'error',
            message: result.message,
          });
        } catch (err) {
          updateTransfer(item.id, {
            status: 'error',
            message: formatError(err),
          });
        }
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
</script>

<div
  id="panel-files"
  role="tabpanel"
  aria-labelledby="tab-files"
  class="flex flex-col gap-4"
>
  <!-- Drag-and-Drop APK Install & File Push Card -->
  <section
    class="rounded-lg border border-white/[0.08] bg-surface-elevated"
    aria-labelledby="files-drop-heading"
  >
    <div class="flex flex-wrap items-center justify-between gap-2 border-b border-white/[0.08] px-4 py-2.5">
      <div class="flex items-center gap-2">
        <h2 id="files-drop-heading" class="text-sm font-medium text-zinc-100">
          APK Sideload &amp; File Push
        </h2>
        {#if transferBusy}
          <span
            class="rounded-md border border-emerald-500/30 bg-emerald-500/15 px-2 py-0.5 text-[11px] font-medium text-emerald-300"
            role="status"
          >
            Transferring...
          </span>
        {/if}
      </div>

      {#if readySerial}
        <span class="font-mono text-[11px] text-zinc-400">
          {selectedDevice?.model ?? readySerial}
        </span>
      {/if}
    </div>

    <div class="flex flex-col gap-3.5 p-4">
      <!-- Native Drag-and-Drop Zone -->
      <div
        class="flex flex-col items-center justify-center gap-2 rounded-lg border-2 border-dashed px-5 py-7 text-center transition-colors motion-reduce:transition-none {isDragOver
          ? 'border-emerald-400 bg-emerald-500/15 text-emerald-100'
          : canTransfer
            ? 'border-white/[0.14] bg-surface-card/50 text-zinc-300'
            : 'border-white/[0.08] bg-surface-card/30 text-zinc-500'}"
        aria-label="Drag and drop files here to install APKs or push files to Android"
      >
        <svg
          class="h-7 w-7 {isDragOver ? 'text-emerald-300' : 'text-zinc-400'}"
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          stroke-width="1.75"
          aria-hidden="true"
        >
          <path
            stroke-linecap="round"
            stroke-linejoin="round"
            d="M12 16V4m0 0-4 4m4-4 4 4M4 17v1a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-1"
          />
        </svg>

        {#if isDragOver}
          <p class="text-xs font-semibold text-emerald-200">
            Release to route files to {selectedDevice?.model ?? readySerial ?? 'device'}
          </p>
        {:else if canTransfer}
          <p class="text-xs font-medium text-zinc-200">
            Drag and drop files anywhere onto this window
          </p>
          <p class="text-[11px] text-zinc-400">
            <code class="rounded bg-surface-base px-1.5 py-0.5 font-mono text-emerald-300">.apk</code>
            files install automatically via <code class="font-mono text-zinc-300">adb install -r</code>;
            other files push to <code class="font-mono text-zinc-300">{destDir.trim() || DEFAULT_DEST_DIR}</code>.
          </p>
        {:else}
          <p class="text-xs font-medium text-zinc-400">
            Select a ready ADB device to enable drag-and-drop transfers
          </p>
          <p class="text-[11px] text-zinc-500">
            Supports automatic APK installation and file push over USB or Wi-Fi ADB.
          </p>
        {/if}
      </div>

      <!-- Remote Destination Directory Input -->
      <div class="flex flex-wrap items-center gap-2">
        <label class="flex min-w-[220px] flex-1 items-center gap-2">
          <span class="shrink-0 text-[11px] font-medium text-zinc-400">Push destination</span>
          <input
            type="text"
            value={destDir}
            oninput={(e) => {
              destDir = (e.currentTarget as HTMLInputElement).value;
            }}
            disabled={transferBusy}
            placeholder={DEFAULT_DEST_DIR}
            autocomplete="off"
            spellcheck="false"
            aria-label="Android destination folder for pushed files"
            class="w-full rounded-md border border-white/[0.1] bg-surface-base px-2.5 py-1.5 font-mono text-xs text-zinc-100 placeholder:text-zinc-500 focus:border-emerald-400/60 focus:outline-none focus:ring-1 focus:ring-emerald-400/40 disabled:cursor-not-allowed disabled:opacity-60"
          />
        </label>

        {#if destDir.trim() !== DEFAULT_DEST_DIR}
          <button
            type="button"
            onclick={() => {
              destDir = DEFAULT_DEST_DIR;
            }}
            disabled={transferBusy}
            class="rounded-md border border-white/[0.1] bg-surface-card px-2.5 py-1.5 text-xs font-medium text-zinc-300 transition-colors hover:bg-surface-hover disabled:opacity-50"
          >
            Reset
          </button>
        {/if}
      </div>

      {#if dropError}
        <div
          class="rounded-md border border-rose-500/25 bg-rose-500/10 px-3 py-2 text-xs text-rose-200"
          role="alert"
        >
          {dropError}
        </div>
      {/if}

      <!-- Transfer Activity Log -->
      {#if transfers.length > 0}
        <div class="space-y-2">
          <div class="flex items-center justify-between">
            <span class="text-[11px] font-medium uppercase tracking-wide text-zinc-400">
              Recent Transfers
            </span>
            <button
              type="button"
              onclick={() => {
                transfers = [];
              }}
              disabled={transferBusy}
              class="text-[11px] text-zinc-400 transition-colors hover:text-zinc-200 disabled:opacity-50"
            >
              Clear log
            </button>
          </div>

          <div
            class="flex max-h-[190px] flex-col gap-1.5 overflow-y-auto pr-1"
            role="log"
            aria-live="polite"
            aria-label="File transfer results"
          >
            {#each transfers as entry (entry.id)}
              <div
                class="flex items-center justify-between gap-3 rounded-md border px-3 py-2 text-xs {entry.status ===
                'success'
                  ? 'border-emerald-500/25 bg-emerald-500/[0.07]'
                  : entry.status === 'error'
                    ? 'border-rose-500/25 bg-rose-500/[0.08]'
                    : 'border-white/[0.08] bg-surface-card'}"
              >
                <div class="min-w-0 flex-1">
                  <div class="flex items-center gap-2">
                    <span
                      class="rounded border px-1.5 py-0.5 font-mono text-[10px] uppercase {entry.action ===
                      'install_apk'
                        ? 'border-emerald-500/30 bg-emerald-500/15 text-emerald-200'
                        : 'border-white/[0.1] bg-surface-base text-zinc-300'}"
                    >
                      {entry.action === 'install_apk' ? 'APK' : 'PUSH'}
                    </span>
                    <span class="truncate font-mono text-xs text-zinc-100">{entry.name}</span>
                  </div>
                  <p
                    class="mt-0.5 break-words text-[11px] {entry.status === 'error'
                      ? 'text-rose-200'
                      : entry.status === 'success'
                        ? 'text-emerald-200/90'
                        : 'text-zinc-400'}"
                  >
                    {entry.message}
                  </p>
                </div>

                <span
                  class="shrink-0 text-[11px] font-medium {entry.status === 'success'
                    ? 'text-emerald-300'
                    : entry.status === 'error'
                      ? 'text-rose-300'
                      : 'text-amber-300'}"
                >
                  {#if entry.status === 'running'}
                    Working...
                  {:else if entry.status === 'queued'}
                    Queued
                  {:else if entry.status === 'success'}
                    Done
                  {:else}
                    Failed
                  {/if}
                </span>
              </div>
            {/each}
          </div>
        </div>
      {/if}
    </div>
  </section>

  <!-- One-Click Screenshot Card -->
  <section
    class="rounded-lg border border-white/[0.08] bg-surface-elevated"
    aria-labelledby="screenshot-heading"
  >
    <div class="flex flex-wrap items-center justify-between gap-3 px-4 py-3">
      <div class="min-w-0 flex-1">
        <h2 id="screenshot-heading" class="text-sm font-medium text-zinc-100">
          One-Click Screenshot
        </h2>
        <p class="mt-0.5 text-xs text-zinc-400">
          Capture a full-resolution PNG directly to your Pictures/Mirandro folder.
        </p>
      </div>

      <button
        type="button"
        onclick={onTakeScreenshot}
        disabled={!canTransfer || screenshotBusy}
        class="inline-flex items-center gap-2 rounded-md border border-emerald-500/35 bg-emerald-500/15 px-3.5 py-1.5 text-xs font-medium text-emerald-200 transition-colors hover:bg-emerald-500/25 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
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
        <span>{screenshotBusy ? 'Capturing...' : 'Take Screenshot'}</span>
      </button>
    </div>

    <div
      class="flex flex-wrap items-center justify-between gap-3 border-t border-white/[0.08] bg-surface-card/40 px-4 py-2.5"
    >
      <div class="flex min-w-0 flex-1 items-center gap-2 text-xs">
        <span class="shrink-0 text-[11px] font-medium text-zinc-400">Screenshots folder</span>
        <code
          class="truncate rounded bg-surface-base px-2 py-0.5 font-mono text-[11px] text-zinc-300"
          title={defaultScreenshotsDir ?? undefined}
        >
          {defaultScreenshotsDir ?? 'Pictures/Mirandro'}
        </code>
      </div>

      <button
        type="button"
        onclick={() => {
          if (defaultScreenshotsDir) {
            onOpenFolder(defaultScreenshotsDir);
          }
        }}
        disabled={!defaultScreenshotsDir || openingFolder}
        class="inline-flex shrink-0 items-center gap-1.5 rounded-md border border-white/[0.1] bg-surface-card px-2.5 py-1 text-xs font-medium text-zinc-200 transition-colors hover:bg-surface-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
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
            d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7Z"
          />
        </svg>
        <span>Open Folder</span>
      </button>
    </div>

    {#if screenshotNotice}
      {@const revealTarget = screenshotNotice.path ?? lastScreenshotPath}
      <div
        class="flex flex-wrap items-center justify-between gap-3 border-t border-white/[0.08] px-4 py-2.5 text-xs {screenshotNotice.tone ===
        'success'
          ? 'bg-emerald-500/10 text-emerald-200'
          : 'bg-rose-500/10 text-rose-200'}"
        role={screenshotNotice.tone === 'error' ? 'alert' : 'status'}
      >
        <div class="min-w-0 flex-1">
          <p>{screenshotNotice.text}</p>
          {#if revealTarget && screenshotNotice.tone === 'success'}
            <p class="mt-0.5 truncate font-mono text-[11px] opacity-85" title={revealTarget}>
              {revealTarget}
            </p>
          {/if}
        </div>

        {#if screenshotNotice.tone === 'success' && revealTarget}
          <button
            type="button"
            onclick={() => onOpenFolder(revealTarget)}
            disabled={openingFolder}
            class="inline-flex shrink-0 items-center gap-1.5 rounded-md border border-emerald-400/35 bg-surface-base/60 px-2.5 py-1 text-[11px] font-medium text-emerald-100 transition-colors hover:bg-surface-base focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 disabled:cursor-not-allowed disabled:opacity-50"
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
                d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7Z"
              />
            </svg>
            <span>Open Folder</span>
          </button>
        {/if}
      </div>
    {/if}

    {#if screenshotOpenError}
      <div
        class="border-t border-white/[0.08] bg-rose-500/10 px-4 py-2 text-xs text-rose-200"
        role="alert"
      >
        {screenshotOpenError}
      </div>
    {/if}
  </section>
</div>
