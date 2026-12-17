import { svelte } from '@sveltejs/vite-plugin-svelte';
import assert from 'node:assert/strict';
import test from 'node:test';
import { createServer } from 'vite';

test('Bento tabs, connection states and recovery', async (t) => {
  // Seed the root component before SSR without starting Tauri or a browser.
  const server = await createServer({
    configFile: false,
    server: { middlewareMode: true, ws: false, hmr: false, watch: null },
    plugins: [{
      name: 'ui-fixtures',
      enforce: 'pre',
      transform(source, id) {
        if (!id.endsWith('/src/App.svelte')) return;
        return source.replace('</script>', `
          const fixture = $props();
          function seed() {
            activeTab = fixture.tab;
            devices = fixture.devices ?? [];
            applySession({ ...session, friendly_error: fixture.error ?? null });
            help = fixture.help ?? null;
            notice = fixture.notice ?? null;
          }
          seed();
        </script>`);
      },
    }, svelte()],
  });
  t.after(() => server.close());
  const { render } = await server.ssrLoadModule('svelte/server');
  const storage = Object.getOwnPropertyDescriptor(globalThis, 'localStorage');
  if (storage?.configurable) {
    delete globalThis.localStorage;
    t.after(() => Object.defineProperty(globalThis, 'localStorage', storage));
  }
  const { default: App } = await server.ssrLoadModule('/src/App.svelte');
  const view = (props) => render(App, { props }).body.replace(/<!--.*?-->/gs, '');

  for (const tab of ['control', 'apps', 'files', 'settings']) {
    const html = view({ tab });
    const buttons = html.match(/<button\b[^>]*>.*?<\/button>/gs);
    for (const label of [/aria-label="Refresh phones"/, />\s*Screenshot\s*</, />\s*Record\s*</]) {
      assert.equal(buttons.filter(b => label.test(b)).length, 1, tab + ' ' + label);
    }
    assert.equal(html.includes('1. Plug USB data cable'), tab === 'control');
    assert.equal(html.includes('Reset Connection'), tab === 'settings');
    assert.doesNotMatch(html, /Copy Error Details|<dialog/);
  }
  for (const transport of ['usb', 'wifi']) {
    assert.doesNotMatch(view({ tab: 'control', devices: [{ transport, state: 'device' }] }), /Plug USB/);
  }
  const error = { message: 'Check phone', primary_action: 'setup_guide', secondary_action: 'retry', can_copy_report: true };
  const setup = view({ tab: 'control', error, help: 'setup_guide' });
  assert.doesNotMatch(setup, /1\. Plug USB data cable/);
  for (const label of ['Check phone', 'Setup Guide', 'Retry', 'Copy Error Details', 'Windows &amp; Phone Setup Guide']) {
    assert.ok(setup.includes(label), label);
  }
  const stuck = view({
    tab: 'control',
    devices: [{ transport: 'wifi', state: 'offline' }],
    error: { ...error, code: 'connection_stuck', primary_action: 'reset_connection', secondary_action: null },
  });
  assert.match(stuck, /Reset Connection/);
  assert.doesNotMatch(stuck, /1\. Plug USB data cable/);
  assert.match(stuck, /Quality.*Brightness/s);
  const blocked = view({ tab: 'apps', help: 'how_to_fix', error: {
    ...error, primary_action: 'how_to_fix', secondary_action: null, can_copy_report: false,
  } });
  assert.match(blocked, /How to Fix/);
  assert.match(blocked, /Fix Windows Security Block/);
  assert.doesNotMatch(blocked, /Copy Error Details|Retry/);
  assert.match(view({ tab: 'files', notice: 'Audio off' }), /Audio off.*Dismiss/s);
});
