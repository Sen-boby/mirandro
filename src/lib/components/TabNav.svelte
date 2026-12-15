<script lang="ts">
  import type { TabId } from '../types';

  interface Props {
    activeTab: TabId;
    missingDeps: boolean;
    onSelectTab: (tab: TabId) => void;
  }

  let { activeTab, missingDeps, onSelectTab }: Props = $props();

  const TABS: { id: TabId; label: string }[] = [
    { id: 'control', label: 'Control' },
    { id: 'apps', label: 'Apps' },
    { id: 'files', label: 'Files' },
    { id: 'advanced', label: 'Advanced' },
  ];

  function handleKeydown(event: KeyboardEvent, index: number) {
    let nextIndex: number | null = null;
    if (event.key === 'ArrowRight') {
      nextIndex = (index + 1) % TABS.length;
    } else if (event.key === 'ArrowLeft') {
      nextIndex = (index - 1 + TABS.length) % TABS.length;
    } else if (event.key === 'Home') {
      nextIndex = 0;
    } else if (event.key === 'End') {
      nextIndex = TABS.length - 1;
    }

    if (nextIndex !== null) {
      event.preventDefault();
      const nextId = TABS[nextIndex].id;
      onSelectTab(nextId);
      document.getElementById(`tab-${nextId}`)?.focus();
    }
  }
</script>

<div
  class="flex items-center gap-1 rounded-lg border border-white/[0.08] bg-surface-elevated p-1"
  role="tablist"
  aria-label="Mirandro workspace tabs"
>
  {#each TABS as tab, index (tab.id)}
    {@const selected = activeTab === tab.id}
    <button
      type="button"
      role="tab"
      id={`tab-${tab.id}`}
      aria-selected={selected}
      aria-controls={`panel-${tab.id}`}
      tabindex={selected ? 0 : -1}
      onclick={() => onSelectTab(tab.id)}
      onkeydown={(e) => handleKeydown(e, index)}
      class="flex flex-1 items-center justify-center gap-1.5 rounded-md px-3 py-1.5 text-xs font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-emerald-400/60 {selected
        ? 'bg-surface-card text-zinc-50 shadow-sm ring-1 ring-white/[0.08]'
        : 'text-zinc-400 hover:bg-surface-hover/60 hover:text-zinc-200'}"
    >
      <span>{tab.label}</span>
      {#if tab.id === 'advanced' && missingDeps}
        <span
          class="h-1.5 w-1.5 rounded-full bg-amber-400"
          title="Missing external dependencies"
          aria-hidden="true"
        ></span>
      {/if}
    </button>
  {/each}
</div>
