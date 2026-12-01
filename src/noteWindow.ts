import { invoke, isTauri } from '@tauri-apps/api/core'
import { platform } from './platform'

/** The note a desktop note window shows, from its `?note=` address. Null in the main window. */
export function noteWindowId(search = location.search): string | null {
  return isTauri() ? new URLSearchParams(search).get('note') || null : null
}

/** Notes can open in their own window on desktop only. */
export const canOpenNoteWindow = () => isTauri() && !platform.mobile

/** Opens the note in its own window, or brings the one already showing it to the front. */
export async function openNoteWindow(id: string) {
  await invoke('open_note_window', { id })
}

export const noteWindowTitle = (title: string) => title.trim().slice(0, 120) || 'Untitled'
