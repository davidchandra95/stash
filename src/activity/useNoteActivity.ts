import { invoke, isTauri } from '@tauri-apps/api/core'
import { useEffect, useMemo, useState } from 'react'
import { useSettledNotes } from '../storage/settled'
import { previewNoteDays, type NoteDay } from './model'

const native = isTauri()
/**
 * Days on which notes were edited, from the native edit log. It is read when the page opens and
 * again after typing pauses and the notes have changed, so it never works per keystroke.
 */
export function useNoteActivity(ready: boolean) {
  const notes = useSettledNotes()
  // A save changes some note's `updated`; this is the cheapest signal that the log has grown.
  const version = useMemo(
    () => notes.reduce((latest, note) => Math.max(latest, note.updated), notes.length),
    [notes],
  )
  const [stored, setStored] = useState<{ days: NoteDay[]; error: string }>({ days: [], error: '' })
  useEffect(() => {
    if (!native || !ready) return
    let current = true
    invoke<NoteDay[]>('note_activity').then(
      (days) => current && setStored({ days, error: '' }),
      (error) => current && setStored({ days: [], error: `Note activity could not be read. ${error}` }),
    )
    return () => {
      current = false
    }
  }, [ready, version])
  const preview = useMemo(() => (native ? [] : previewNoteDays(notes.filter((n) => !n.trashed))), [notes])
  return native ? stored : { days: preview, error: '' }
}
