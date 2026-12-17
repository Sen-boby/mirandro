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
          'Inter',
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
        window: 'var(--bg-canvas)',
        tray: 'var(--bg-surface-alt)',
        card: {
          DEFAULT: 'var(--bg-surface)',
          hover: 'var(--bg-surface-hover)',
        },
        selected: 'var(--bg-surface-alt)',
        ink: {
          primary: 'var(--text-primary)',
          secondary: 'var(--text-muted)',
          muted: 'var(--text-muted)',
        },
        accent: {
          DEFAULT: 'var(--accent)',
          hover: 'var(--accent-hover)',
          on: 'var(--accent-fg)',
          text: 'var(--accent-text)',
        },
        line: {
          subtle: 'transparent',
          strong: 'transparent',
          selected: 'transparent',
        },
        live: {
          DEFAULT: 'var(--status-ok)',
          bg: 'var(--status-ok-bg)',
          border: 'transparent',
        },
        warn: {
          DEFAULT: 'var(--status-warn)',
          bg: 'var(--status-warn-bg)',
          border: 'transparent',
        },
        danger: {
          DEFAULT: 'var(--status-danger)',
          bg: 'var(--status-danger-bg)',
          border: 'transparent',
        },
      },
      borderRadius: {
        pill: 'var(--radius-pill)',
        xs: 'var(--radius-sm)',
        sm: 'var(--radius-sm)',
        md: 'var(--radius-tile)',
        lg: 'var(--radius-card)',
      },
    },
  },
  plugins: [],
};
