import { isNoteStatus, type Note, type View } from './model'
import { tagFooter, tagFooterContent } from './tags'
import { library } from './storage/useLibrary'
import {
  followFirstLine,
  followsFirstLine,
  stopFollowingFirstLine,
  titleFromFirstLine,
} from './noteTitles'

// Both shells use the same mutations and save queue; navigation belongs to the shell.
export function useNoteActions(beforeUpdate?: (id?: string, patch?: Partial<Note>) => void) {
  const update = (id: string, patch: Partial<Note>) => {
    if (['pinned', 'trashed', 'quickAccess', 'status', 'notebookIds'].some((key) => key in patch))
      beforeUpdate?.(id, patch)
    if ('title' in patch) stopFollowingFirstLine(id)
    else if (patch.content && followsFirstLine(id))
      patch = { ...patch, title: titleFromFirstLine(patch.content) }
    library.patchNote(id, { ...patch, updated: Date.now() })
  }
  const create = (view: View, requestedNotebookId?: string, title = '') => {
    const state = library.getSnapshot()
    if (state.syncing || state.converting || state.quitting) return undefined
    const { appearance, notebooks } = state
    // The default notebook applies outside notebook views, except where it would hide the note.
    const fallbackId =
      view === 'uncategorized'
        ? undefined
        : notebooks.find((book) => book.id === appearance.defaultNotebookId)?.id
    const notebookId =
      requestedNotebookId ?? (view.startsWith('book:') ? view.slice(5) : fallbackId)
    const viewTags = !requestedNotebookId && view.startsWith('tag:') ? [view.slice(4)] : []
    const defaultTag = appearance.defaultNoteTag.trim()
    const tags = [...new Set([...viewTags, ...(defaultTag ? [defaultTag] : [])])]
    // Like a tag page, a status page starts its new notes with that status; otherwise use the default.
    const statusView = !requestedNotebookId && view.startsWith('status:') ? view.slice(7) : ''
    const status = isNoteStatus(statusView)
      ? statusView
      : isNoteStatus(appearance.defaultNoteStatus)
        ? appearance.defaultNoteStatus
        : null
    const text = tagFooter(tags)
    const note: Note = {
      id: crypto.randomUUID(),
      title,
      notebookIds: notebookId ? [notebookId] : [],
      quickAccess: false,
      tags,
      text,
      pinned: false,
      trashed: false,
      status,
      updated: Date.now(),
      content: {
        type: 'doc',
        content: [tags.length ? tagFooterContent(tags) : { type: 'paragraph' }],
      },
    }
    // Notes in linked folders are files named by their title, so they keep the title field.
    const linked = notebooks.some((book) => book.id === notebookId && book.rootId)
    if (!title && !linked && appearance.newNoteTitle === 'firstLine') followFirstLine(note.id)
    beforeUpdate?.()
    library.setNotes((old) => [note, ...old])
    return note
  }
  return { update, create, duplicate: library.duplicate }
}
