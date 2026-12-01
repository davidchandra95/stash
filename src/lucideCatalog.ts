import { useEffect, useSyncExternalStore } from 'react'
import { appIcon, type IconComponent } from './icons'
import { lucideIconNames } from './lucideIconNames'

/** The full Lucide set loads on demand so its ~1,800 glyphs stay out of the startup bundle. */
let catalog: ReadonlyMap<string, IconComponent> | undefined
let loading: Promise<void> | undefined
const listeners = new Set<() => void>()

const pascal = (name: string) =>
  name
    .split('-')
    .map((part) => part[0].toUpperCase() + part.slice(1))
    .join('')

export function loadLucideCatalog(): Promise<void> {
  // The icon index, not the package root: the root would pull every glyph into the startup chunk.
  loading ??= import('lucide-react/dist/esm/icons/index.mjs').then((module) => {
    const glyphs = module as unknown as Record<string, Parameters<typeof appIcon>[0]>
    const entries = new Map<string, IconComponent>()
    for (const [name] of lucideIconNames) {
      const glyph = glyphs[pascal(name)]
      if (glyph) entries.set(name, appIcon(glyph))
    }
    catalog = entries
    listeners.forEach((listener) => listener())
  })
  // A failed load stays retryable and leaves callers on the default glyph.
  loading.catch(() => (loading = undefined))
  return loading
}

/** The catalog, once loaded. Asking for it starts the load when `enabled`. */
export function useLucideCatalog(enabled = true) {
  useEffect(() => {
    if (enabled && !catalog) void loadLucideCatalog().catch(() => {})
  }, [enabled])
  return useSyncExternalStore(
    (listener) => {
      listeners.add(listener)
      return () => void listeners.delete(listener)
    },
    () => catalog,
  )
}

export const lucideNamePattern = /^[a-z0-9]+(-[a-z0-9]+)*$/
