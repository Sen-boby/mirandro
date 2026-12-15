/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{svelte,ts}'],
  theme: {
    extend: {
      fontFamily: {
        sans: [
          '-apple-system',
          'BlinkMacSystemFont',
          '"Segoe UI"',
          'Roboto',
          '"Ubuntu"',
          'sans-serif',
        ],
        mono: [
          'ui-monospace',
          '"SF Mono"',
          '"JetBrains Mono"',
          'Consolas',
          'monospace',
        ],
      },
      colors: {
        window: 'var(--bg-window)',
        tray: 'var(--bg-tray)',
        card: {
          DEFAULT: 'var(--bg-card)',
          hover: 'var(--bg-card-hover)',
        },
        selected: 'var(--bg-selected)',
        ink: {
          primary: 'var(--text-primary)',
          secondary: 'var(--text-secondary)',
          muted: 'var(--text-muted)',
        },
        accent: {
          DEFAULT: 'var(--accent-primary)',
          hover: 'var(--accent-primary-hover)',
          on: 'var(--accent-on-primary)',
          text: 'var(--accent-text)',
        },
        line: {
          subtle: 'var(--border-subtle)',
          strong: 'var(--border-strong)',
          selected: 'var(--border-selected)',
        },
        live: {
          DEFAULT: 'var(--status-live)',
          bg: 'var(--status-live-bg)',
          border: 'var(--status-live-border)',
        },
        warn: {
          DEFAULT: 'var(--status-warn)',
          bg: 'var(--status-warn-bg)',
          border: 'var(--status-warn-border)',
        },
        danger: {
          DEFAULT: 'var(--status-danger)',
          bg: 'var(--status-danger-bg)',
          border: 'var(--status-danger-border)',
        },
      },
      borderRadius: {
        xs: 'var(--radius-xs)',
        sm: 'var(--radius-sm)',
        md: 'var(--radius-md)',
        lg: 'var(--radius-lg)',
      },
    },
  },
  plugins: [],
};
