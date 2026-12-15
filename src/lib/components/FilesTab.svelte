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
        message:
          action === 'install_apk'
            ? 'Queued for APK install...'
            : `Queued for push to ${targetDir}`,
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
  class="flex flex-col gap-3"
>
  <!-- Drag-and-Drop APK Install & File Push Card -->
  <section class="ui-card flex flex-col gap-3.5 p-4" aria-labelledby="files-drop-heading">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <div class="flex items-center gap-2">
        <h2 id="files-drop-heading" class="text-[14px] font-semibold text-ink-primary">
          APK Sideload &amp; File Push
        </h2>
        {#if transferBusy}
          <span
            class="inline-flex items-center gap-1.5 rounded-xs border border-live-border bg-live-bg px-2 py-0.5 text-[11px] font-medium text-live"
            role="status"
          >
            <span class="h-1.5 w-1.5 rounded-full bg-live" aria-hidden="true"></span>
            Transferring...
          </span>
        {/if}
      </div>

      {#if readySerial}
        <span class="font-mono text-[12px] font-medium text-ink-muted tabular-nums">
          {selectedDevice?.model ?? readySerial}
        </span>
      {/if}
    </div>

    <!-- Native Drag-and-Drop Zone -->
    <div
      class="flex flex-col items-center justify-center gap-2 rounded-md border-[1.5px] border-dashed px-5 py-7 text-center transition-colors duration-[150ms] {isDragOver
        ? 'border-line-selected bg-selected text-ink-primary'
        : canTransfer
          ? 'border-line-strong bg-window text-ink-primary'
          : 'border-line-subtle bg-window text-ink-secondary'}"
      aria-label="Drag and drop files here to install APKs or push files to Android"
    >
      <svg
        class="h-6 w-6 {isDragOver ? 'text-accent-text' : 'text-ink-secondary'}"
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
        <p class="text-[13px] font-medium text-ink-primary">
          Release to route files to {selectedDevice?.model ?? readySerial ?? 'device'}
        </p>
      {:else if canTransfer}
        <p class="text-[13px] font-medium text-ink-primary">
          Drag and drop files anywhere onto this window
        </p>
        <p class="text-[11.5px] text-ink-secondary">
          <code
            class="rounded-xs border border-line-subtle bg-card px-1.5 py-0.5 font-mono text-[11px] font-medium text-live"
          >
            .apk
          </code>
          files install automatically via
          <code class="font-mono text-ink-primary">adb install -r</code>; other files push to
          <code class="font-mono text-ink-primary">{destDir.trim() || DEFAULT_DEST_DIR}</code>.
        </p>
      {:else}
        <p class="text-[13px] font-medium text-ink-secondary">
          Select a ready ADB device to enable drag-and-drop transfers
        </p>
        <p class="text-[11.5px] text-ink-secondary">
          Supports automatic APK installation and file push over USB or Wi-Fi ADB.
        </p>
      {/if}
    </div>

    <!-- Remote Destination Directory Input -->
    <div class="flex flex-wrap items-end gap-2">
      <div class="flex min-w-[220px] flex-1 flex-col gap-1">
        <label for="push-dest-input" class="text-[11.5px] font-medium text-ink-secondary">
          Push destination
        </label>
        <input
          id="push-dest-input"
          type="text"
          value={destDir}
          oninput={(e) => {
            destDir = (e.currentTarget as HTMLInputElement).value;
          }}
          disabled={transferBusy}
          placeholder={DEFAULT_DEST_DIR}
          autocomplete="off"
          spellcheck="false"
          class="ui-input h-[32px] w-full px-2.5 font-mono"
        />
      </div>

      {#if destDir.trim() !== DEFAULT_DEST_DIR}
        <button
          type="button"
          onclick={() => {
            destDir = DEFAULT_DEST_DIR;
          }}
          disabled={transferBusy}
          class="ui-btn-secondary h-[32px]"
        >
          Reset
        </button>
      {/if}
    </div>

    {#if dropError}
      <div
        class="rounded-md border border-danger-border bg-danger-bg px-3 py-2 text-[12px] text-danger"
        role="alert"
      >
        {dropError}
      </div>
    {/if}

    <!-- Transfer Activity Log -->
    {#if transfers.length > 0}
      <div class="flex flex-col gap-2 border-t border-line-subtle pt-3">
        <div class="flex items-center justify-between gap-2">
          <span class="text-[12px] font-semibold text-ink-secondary">Recent Transfers</span>
          <button
            type="button"
            onclick={() => {
              transfers = [];
            }}
            disabled={transferBusy}
            class="text-[11.5px] font-medium text-ink-secondary transition-colors duration-[150ms] hover:text-ink-primary disabled:opacity-45"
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
              class="flex items-center justify-between gap-3 rounded-md border px-3 py-2 text-[12px] {entry.status ===
              'success'
                ? 'border-live-border bg-live-bg'
                : entry.status === 'error'
                  ? 'border-danger-border bg-danger-bg'
                  : 'border-line-subtle bg-window'}"
            >
              <div class="min-w-0 flex-1">
                <div class="flex items-center gap-2">
                  <span
                    class="rounded-xs border px-1.5 py-0.5 font-mono text-[10.5px] font-medium {entry.action ===
                    'install_apk'
                      ? 'border-live-border bg-card text-live'
                      : 'border-line-subtle bg-card text-ink-secondary'}"
                  >
                    {entry.action === 'install_apk' ? 'APK' : 'PUSH'}
                  </span>
                  <span class="truncate font-mono text-[12px] font-medium text-ink-primary">
                    {entry.name}
                  </span>
                </div>
                <p
                  class="mt-0.5 break-words text-[11.5px] {entry.status === 'error'
                    ? 'text-danger'
                    : entry.status === 'success'
                      ? 'text-live'
                      : 'text-ink-secondary'}"
                >
                  {entry.message}
                </p>
              </div>

              <span
                class="shrink-0 text-[11.5px] font-semibold {entry.status === 'success'
                  ? 'text-live'
                  : entry.status === 'error'
                    ? 'text-danger'
                    : 'text-warn'}"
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
  </section>

  <!-- One-Click Screenshot Card -->
  <section class="ui-card flex flex-col gap-3 p-4" aria-labelledby="screenshot-heading">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div class="min-w-0 flex-1">
        <h2 id="screenshot-heading" class="text-[14px] font-semibold text-ink-primary">
          One-Click Screenshot
        </h2>
        <p class="mt-0.5 text-[12.5px] text-ink-secondary">
          Capture a full-resolution PNG directly to your Pictures/Mirandro folder.
        </p>
      </div>

      <button
        type="button"
        onclick={onTakeScreenshot}
        disabled={!canTransfer || screenshotBusy}
        class="ui-btn-primary h-[32px] px-3 text-[12px]"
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
      class="flex flex-wrap items-center justify-between gap-2.5 border-t border-line-subtle pt-3"
    >
      <div class="flex min-w-0 flex-1 items-center gap-2 text-[12px]">
        <span class="shrink-0 text-[11.5px] font-medium text-ink-secondary">
          Screenshots folder
        </span>
        <code
          class="truncate rounded-xs border border-line-subtle bg-tray px-2 py-0.5 font-mono text-[11.5px] text-ink-primary"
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
        class="ui-btn-secondary shrink-0"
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
        class="flex flex-wrap items-center justify-between gap-2.5 rounded-md border px-3 py-2 text-[12px] {screenshotNotice.tone ===
        'success'
          ? 'border-live-border bg-live-bg text-live'
          : 'border-danger-border bg-danger-bg text-danger'}"
        role={screenshotNotice.tone === 'error' ? 'alert' : 'status'}
      >
        <div class="min-w-0 flex-1">
          <p class="font-medium">{screenshotNotice.text}</p>
          {#if revealTarget && screenshotNotice.tone === 'success'}
            <p class="mt-0.5 truncate font-mono text-[11px]" title={revealTarget}>
              {revealTarget}
            </p>
          {/if}
        </div>

        {#if screenshotNotice.tone === 'success' && revealTarget}
          <button
            type="button"
            onclick={() => onOpenFolder(revealTarget)}
            disabled={openingFolder}
            class="ui-btn-secondary h-[28px] shrink-0 px-2.5 text-[11.5px]"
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
        class="rounded-md border border-danger-border bg-danger-bg px-3 py-2 text-[12px] text-danger"
        role="alert"
      >
        {screenshotOpenError}
      </div>
    {/if}
  </section>
</div>
