<script lang="ts">
  const paths = {
    cable: 'M9 3v4m6-4v4M6 7h12v3a6 6 0 0 1-12 0zM12 16v5',
    debug: 'M7 7l-5 5 5 5M17 7l5 5-5 5M14 4l-4 16',
    search: 'M17 10a7 7 0 1 1-14 0 7 7 0 1 1 14 0M15 15l6 6',
    upload: 'M12 16V3m-5 5 5-5 5 5M4 15v5h16v-5',
    apps: 'M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z',
    refresh: 'M20 10a8 8 0 1 0-2 7M20 4v6h-6',
    sun: 'M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5M17 12a5 5 0 1 1-10 0 5 5 0 0 1 10 0',
    moon: 'M21 14A9 9 0 0 1 10 3a9 9 0 1 0 11 11Z',
    dim: 'M7 3h10v18H7zM11 18h2M3 3l18 18',
    awake: 'M3 5h14v8a6 6 0 0 1-6 6H9a6 6 0 0 1-6-6zM17 7h2a3 3 0 0 1 0 6h-2M3 22h14',
    sound: 'M3 9h4l5-4v14l-5-4H3zM16 8q4 4 0 8m3-11q7 7 0 14',
    check: 'M5 12l5 5L20 6',
    shot: 'M8 3H4v5m12-5h4v5M4 16v5h4m12-5v5h-4M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0',
    record: 'M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0',
    start: 'M6 4l13 8-13 8z',
    stop: 'M5 5h14v14H5z',
    phone: 'M6 2h12v20H6zM11 19h2',
    camera: 'M2 6h13v12H2zM15 10l7-4v12l-7-4',
  };
  let { name }: { name: keyof typeof paths } = $props();
</script>

<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor"
  stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
  <path d={paths[name]} />
</svg>
