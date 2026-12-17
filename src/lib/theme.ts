import type { ResolvedTheme, ThemePreference } from './types';

export const THEME_STORAGE_KEY = 'mirandro-theme';

export function isThemePreference(value: unknown): value is ThemePreference {
  return value === 'system' || value === 'day' || value === 'night';
}

export function loadThemePreference(): ThemePreference {
  try {
    if (typeof localStorage !== 'undefined') {
      const saved = localStorage.getItem(THEME_STORAGE_KEY);
      if (saved === 'daylight' || saved === 'light') return 'day';
      if (saved === 'dark') return 'night';
      if (isThemePreference(saved)) {
        return saved;
      }
    }
  } catch {
    // Ignore storage access errors.
  }
  return 'system';
}

export function saveThemePreference(preference: ThemePreference): void {
  try {
    if (typeof localStorage !== 'undefined') {
      localStorage.setItem(THEME_STORAGE_KEY, preference);
    }
  } catch {
    // Ignore storage access errors.
  }
}

export function getSystemPrefersDark(): boolean {
  if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') {
    return false;
  }
  return window.matchMedia('(prefers-color-scheme: dark)').matches;
}

export function resolveTheme(
  preference: ThemePreference,
  systemPrefersDark: boolean
): ResolvedTheme {
  if (preference === 'system') {
    return systemPrefersDark ? 'night' : 'day';
  }
  return preference;
}

export function applyResolvedTheme(resolved: ResolvedTheme): void {
  if (typeof document === 'undefined') {
    return;
  }
  const root = document.documentElement;
  root.dataset.theme = resolved;
  root.style.colorScheme = resolved === 'night' ? 'dark' : 'light';
}
