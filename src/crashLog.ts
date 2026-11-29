import { invoke, isTauri } from '@tauri-apps/api/core'

const STORAGE_KEY = 'stash:crash-log'
const MAX_LOCAL_ENTRIES = 10

export function formatCrashEntry(source: string, error: unknown, extra?: string) {
  const time = new Date().toISOString()
  const message =
    error instanceof Error
      ? `${error.name}: ${error.message}`
      : typeof error === 'string'
        ? error
        : String(error)
  const stack = error instanceof Error && error.stack ? error.stack : ''
  const parts = [`[${time}] (${source}) ${message}`]
  if (stack) parts.push(stack)
  if (extra?.trim()) parts.push(`Component stack:${extra}`)
  return parts.join('\n')
}

function saveLocally(entry: string) {
  try {
    const raw = localStorage.getItem(STORAGE_KEY)
    const existing: string[] = raw ? JSON.parse(raw) : []
    const next = [...existing.slice(-(MAX_LOCAL_ENTRIES - 1)), entry]
    localStorage.setItem(STORAGE_KEY, JSON.stringify(next))
  } catch {
    /* ignore storage quota or restricted environment */
  }
}

/**
 * Records an uncaught error to console, localStorage, and (in Tauri) `<app_data_dir>/logs/crash.log`.
 * Returns the written log file path in Tauri, or null otherwise.
 */
export async function recordCrash(
  source: string,
  error: unknown,
  extra?: string,
): Promise<string | null> {
  const entry = formatCrashEntry(source, error, extra)
  console.error('[Stash crash]', entry)
  saveLocally(entry)
  if (isTauri()) {
    try {
      return await invoke<string>('append_crash_log', { entry })
    } catch (writeError) {
      console.error('[Stash crash] failed to write crash.log', writeError)
    }
  }
  return null
}

let installed = false
export function installCrashHandlers() {
  if (installed || typeof window === 'undefined') return
  installed = true
  window.addEventListener('error', (event) => {
    void recordCrash('window.error', event.error ?? event.message)
  })
  window.addEventListener('unhandledrejection', (event) => {
    void recordCrash('unhandledrejection', event.reason)
  })
}
