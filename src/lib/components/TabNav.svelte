<script lang="ts">
  import type { TabId } from '../types';

  interface Props {
    activeTab: TabId;
    missingDeps: boolean;
    onSelectTab: (tab: TabId) => void;
  }

  let { activeTab, missingDeps, onSelectTab }: Props = $props();

  const TABS: { id: TabId; label: string }[] = [
    { id: 'control', label: 'Mirror' },
    { id: 'apps', label: 'Apps' },
    { id: 'files', label: 'Files' },
    { id: 'advanced', label: 'Settings' },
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

<nav aria-label="Workspace sections">
  <div
    class="ui-segment-track workspace-tabs mx-auto flex h-10 w-full max-w-[380px]"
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
        class="ui-segment-btn h-full flex-1 px-3 py-0 text-[12.5px]"
      >
        <span>{tab.label}</span>
        {#if tab.id === 'advanced' && missingDeps}
          <span
            class="h-1.5 w-1.5 shrink-0 rounded-full bg-warn"
            title="Missing external dependencies"
            aria-hidden="true"
          ></span>
          <span class="sr-only">(missing dependencies)</span>
        {/if}
      </button>
    {/each}
  </div>
</nav>
