<script lang="ts">
  interface Props {
    tabId: 'apps' | 'files';
    title: string;
    description: string;
    highlights: string[];
    footnote?: string;
  }

  let { tabId, title, description, highlights, footnote }: Props = $props();
</script>

<div
  id={`panel-${tabId}`}
  role="tabpanel"
  aria-labelledby={`tab-${tabId}`}
  class="rounded-lg border border-white/[0.08] bg-surface-elevated p-6"
>
  <div class="flex flex-wrap items-center justify-between gap-2">
    <h2 class="text-sm font-semibold text-zinc-100">{title}</h2>
    <span
      class="rounded-md border border-white/[0.1] bg-surface-card px-2 py-0.5 text-[11px] font-medium text-zinc-400"
    >
      Planned for Phase 3
    </span>
  </div>

  <p class="mt-2 max-w-xl text-xs leading-relaxed text-zinc-400">
    {description}
  </p>

  <ul class="mt-4 grid grid-cols-1 gap-2 sm:grid-cols-2">
    {#each highlights as item (item)}
      <li
        class="flex items-center gap-2 rounded-md border border-white/[0.06] bg-surface-card/60 px-3 py-2 text-xs text-zinc-300"
      >
        <span class="h-1.5 w-1.5 shrink-0 rounded-full bg-zinc-500" aria-hidden="true"></span>
        <span>{item}</span>
      </li>
    {/each}
  </ul>

  {#if footnote}
    <p class="mt-4 border-t border-white/[0.06] pt-3 text-[11px] text-zinc-500">
      {footnote}
    </p>
  {/if}
</div>
