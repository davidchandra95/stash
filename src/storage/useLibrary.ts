import { useEffect, useMemo, useRef, useSyncExternalStore } from 'react'
import { platform } from '../platform'
import { addPluginListener, invoke, isTauri } from '@tauri-apps/api/core'
import { listen } from '@tauri-apps/api/event'
import { getCurrentWindow } from '@tauri-apps/api/window'
import { noteWindowId } from '../noteWindow'
import { isTrayPopover } from '../trayWindow'
import { habitStore } from '../habits/store'
import { projectStore } from '../projects/store'
import { LibraryStore, type LibraryChange, type LibraryState } from './library'
const native = isTauri()
// Secondary windows read the library without recovering or refreshing it, and never save settings.
const noteWindow = noteWindowId() !== null
const trayPopover = isTrayPopover()
const secondaryWindow = noteWindow || trayPopover
export const library = new LibraryStore(
  native
    ? {
        command: (name, args) => invoke(name, args),
        open: () => invoke(secondaryWindow ? 'window_library' : 'open_library'),
        load: (id) => invoke('load_note', { id }),
        saveNote: (input) => invoke('save_note', { input }),
        savePreferences: (input) => invoke('save_preferences', { input }),
        quit: () => invoke('finish_quit'),
        cancelQuit: () => invoke('cancel_quit'),
        closeWindow: () => invoke('close_note_window'),
      }
    : null,
)
if (secondaryWindow) library.followPreferences()
let started = false
function start() {
  if (started) return
  started = true
  if (native) {
    const startup = async () => {
      if (platform.mobile) {
        library.useImmediateSaves()
        if (platform.platform === 'android')
          await addPluginListener<{ state: string }>('stash-platform', 'lifecycle', ({ state }) => {
            if (state === 'paused') void library.flush().catch(() => {})
            else void library.refreshSyncStatus()
          })
        document.addEventListener('visibilitychange', () => {
          if (document.visibilityState === 'hidden') void library.flush().catch(() => {})
        })
      } else {
        await listen('save-before-quit', () => {
          if (document.activeElement instanceof HTMLElement) document.activeElement.blur()
          void library.requestQuit()
        })
        // Every window hears every save; the one that made it already has the result.
        const label = getCurrentWindow().label
        await listen<LibraryChange>('library-changed', ({ payload }) => {
          if (payload.origin !== label)
            void library
              .applyChange(payload)
              .catch((error) => console.error('Could not apply a change from another window', error))
        })
        await listen<string>('projects-changed', ({ payload }) => {
          if (payload !== label) void projectStore.refresh()
        })
        await listen<string>('habits-changed', ({ payload }) => {
          if (payload !== label) void habitStore.refresh()
        })
        await listen('quit-cancelled', () => library.quitCancelled())
        if (noteWindow) await listen('flush-before-close', () => void library.closeWindow())
        if (!trayPopover) await invoke('frontend_ready')
      }
      await library.open()
      await library.refreshSyncStatus()
    }
    void startup().catch((error) => {
      started = false
      library.failStartup(error)
    })
    void listen<string>('sync-progress', (event) => library.setSyncProgress(event.payload))
    window.addEventListener('blur', () => {
      void library.flush().catch(() => {})
    })
    document.addEventListener(
      'keydown',
      (event) => {
        if (
          library.getSnapshot().quitting ||
          library.getSnapshot().syncing ||
          library.getSnapshot().converting
        ) {
          event.preventDefault()
          event.stopImmediatePropagation()
        }
      },
      true,
    )
  }
}
export function useLibrarySelector<T>(
  select: (state: LibraryState) => T,
  equal: (a: T, b: T) => boolean = Object.is,
) {
  const committed = useRef<{ value: T } | null>(null)
  const getSelected = useMemo(() => {
    let snapshot: LibraryState | undefined
    let value: T
    return () => {
      const next = library.getSnapshot()
      if (snapshot === next) return value
      const selected = select(next)
      const previous = snapshot ? { value } : committed.current
      snapshot = next
      value = previous && equal(previous.value, selected) ? previous.value : selected
      return value
    }
  }, [select, equal])
  const value = useSyncExternalStore(library.subscribe, getSelected, getSelected)
  useEffect(() => {
    committed.current = { value }
  }, [value])
  useEffect(start, [])
  return value
}
const retryOpen = () => {
  if (!started) start()
  else void library.open()
}
export const libraryActions = {
  setNotes: library.setNotes,
  setNotebooks: library.setNotebooks,
  deleteNotebook: library.deleteNotebook,
  updateNotebook: library.updateNotebook,
  setAppearance: library.setAppearance,
  setWorkspace: library.setWorkspace,
  setPaneWidths: library.setPaneWidths,
  load: library.load,
  activate: library.activate,
  retryOpen,
  flush: library.flush,
  requestQuit: library.requestQuit,
  keepEditing: library.keepEditing,
  addSamples: library.addSamples,
}
export function useLibrary() {
  const state = useLibrarySelector(library.getSnapshot)
  return {
    ...state,
    ...libraryActions,
  }
}

export function shallowEqual<T extends object>(a: T, b: T) {
  const keys = Object.keys(a) as (keyof T)[]
  return keys.length === Object.keys(b).length && keys.every((key) => Object.is(a[key], b[key]))
}
