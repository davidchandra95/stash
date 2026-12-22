import { invoke } from '@tauri-apps/api/core'
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { appearanceVariables } from '../appearanceVariables'
import { useDocumentTheme, useSystemAccent } from '../appearance'
import { ShortcutContext } from '../useShortcuts'
import { useMotionPreference } from '../motion'
import { notebookPath } from '../notebooks'
import { noteWindowTitle, openNoteWindow } from '../noteWindow'
import { platform } from '../platform'
import { observeEditorScrollSpace } from '../editorScrollSpace'
import { getEditor } from '../editor/session'
import type { NoteLinkContext } from '../editor/noteReferences'
import type { Note } from '../model'
import NoteTitleField from '../components/NoteTitleField'
import { useDesktopWindowAppearance } from '../useDesktopWindowAppearance'
import { useNoteActions } from '../useNoteActions'
import {
  LiveFileConflictDialog,
  LiveNoteEditor as NoteEditor,
  NoteStatistics,
  SaveFeedback,
  SaveStatus,
} from '../storage/libraryReaders'
import { libraryProjection } from '../storage/librarySelectors'
import { library as libraryStore, shallowEqual, useLibrarySelector } from '../storage/useLibrary'
import type { LibraryState } from '../storage/library'

const noteDate = new Intl.DateTimeFormat('en-US', {
  month: 'long',
  day: 'numeric',
  year: 'numeric',
  hour: 'numeric',
  minute: '2-digit',
})

const windowState = ({
  ready,
  startupError,
  appearance,
  conflicts,
  quitting,
  syncGeneration,
  noteErrors,
  notebooks,
}: LibraryState) => ({
  ready,
  startupError,
  appearance,
  conflicts,
  quitting,
  syncGeneration,
  noteErrors,
  notebooks,
})

/**
 * One note in its own window. It shares the library singleton, so saving, revisions and
 * conflicts behave exactly as in the main window; it only leaves out navigation.
 */
export default function NoteWindow({ noteId }: { noteId: string }) {
  const state = useLibrarySelector(windowState, shallowEqual)
  const { appearance } = state
  const note = useLibrarySelector((library) => libraryProjection.note(library, noteId))
  const loaded = useLibrarySelector((library) => library.loaded.has(noteId))
  const surface = useRef<HTMLDivElement>(null)
  const articleRef = useRef<HTMLElement>(null)
  const { update } = useNoteActions()
  const [message, setMessage] = useState('')
  const [resolving, setResolving] = useState(false)
  const motionActive = useMotionPreference(appearance.animationsEnabled)
  const dark = useDocumentTheme(appearance)
  const nativeMac = platform.platform === 'macos'
  useSystemAccent(nativeMac && state.ready && appearance.accent === 'system' && appearance.interfaceTheme === 'native')
  useDesktopWindowAppearance(
    surface,
    state.ready || !!state.startupError,
    state.ready ? dark : true,
    state.ready ? `${appearance.colorMode}:${appearance.accent}:${appearance.interfaceTheme}` : 'startup-error',
  )
  useEffect(() => {
    if (state.ready && note) void libraryStore.load(noteId)
  }, [state.ready, !note, noteId])
  const title = note?.title ?? ''
  useEffect(() => {
    void invoke('set_window_title', { title: noteWindowTitle(title) }).catch((error) =>
      console.error('Could not name the window', error),
    )
  }, [title])
  const conflict = state.conflicts[noteId]
  useEffect(() => {
    if (conflict) setResolving(true)
  }, [!!conflict])

  const noteLinks = useMemo<NoteLinkContext>(() => {
    const notes = () => {
      const { notes: all, notebooks } = libraryStore.getSnapshot()
      return all.map((n) => ({
        ...n,
        notebook:
          notebooks
            .filter((book) => n.notebookIds.includes(book.id))
            .map((book) => notebookPath(book, notebooks))
            .join(', ') || 'Uncategorized',
      }))
    }
    return {
      notes,
      create: (linkTitle) => {
        const snapshot = libraryStore.getSnapshot()
        if (snapshot.quitting || snapshot.syncing || snapshot.converting) return undefined
        const existing = snapshot.notes.find(
          (n) => !n.trashed && n.title.trim().toLocaleLowerCase() === linkTitle.trim().toLocaleLowerCase(),
        )
        const result = existing ?? ({
          id: crypto.randomUUID(),
          title: linkTitle.trim(),
          notebookIds: [...(snapshot.notes.find((n) => n.id === noteId)?.notebookIds ?? [])],
          quickAccess: false,
          tags: [],
          content: { type: 'doc', content: [{ type: 'paragraph' }] },
          text: '',
          pinned: false,
          trashed: false,
          status: null,
          updated: Date.now(),
        } satisfies Note)
        if (!existing) libraryStore.setNotes((old) => [...old, result])
        return notes().find((n) => n.id === result.id)
      },
      // A link opens its note in a window of its own, beside this one.
      open: (id) => {
        const target = libraryStore.getSnapshot().notes.find((n) => n.id === id)
        if (!target || target.trashed) {
          setMessage(
            target?.trashed
              ? 'This note is in Trash. Restore it to open this link.'
              : 'This linked note is not available in this library.',
          )
          return
        }
        void libraryStore
          .flush()
          .then(() => openNoteWindow(id))
          .catch((error) => setMessage(String(error)))
      },
    }
  }, [noteId])

  const attachScroll = useCallback((element: HTMLDivElement | null) => observeEditorScrollSpace(element), [])
  const style = useMemo(() => appearanceVariables(appearance), [appearance])

  if (!state.ready || !note)
    return (
      <div ref={surface} className="startup note-window-startup" data-tauri-drag-region>
        <h2>
          {state.startupError
            ? 'Couldn’t open your library'
            : state.ready
              ? 'This note is no longer available'
              : 'Opening note…'}
        </h2>
        {state.startupError && (
          <>
            <p role="alert">{state.startupError}</p>
            <button className="btn" onClick={() => void libraryStore.open()}>
              Try again
            </button>
          </>
        )}
        {state.ready && !note && (
          <button className="btn" onClick={() => void invoke('close_note_window')}>
            Close window
          </button>
        )}
      </div>
    )

  const readOnly = state.quitting || note.trashed || !!conflict || !loaded
  const noteError = state.noteErrors[noteId]
  return (
    <ShortcutContext.Provider value={appearance.shortcuts ?? {}}>
      <div
        ref={surface}
        className="note-window native-chrome"
        style={style}
        data-motion={motionActive ? undefined : 'off'}
      >
        <header className="app-bar note-window-bar" data-tauri-drag-region>
          <span className="window-controls-space" data-tauri-drag-region />
          <span className="note-window-name truncate" data-tauri-drag-region>
            {noteWindowTitle(title)}
          </span>
        </header>
        <div className="editor-pane note-window-pane">
          <div className="editor-document">
            <div
              className="note-scroll"
              ref={attachScroll}
              data-note-id={noteId}
              onClick={(event) => {
                if (readOnly) return
                if (event.target !== event.currentTarget && event.target !== articleRef.current)
                  return
                if (window.getSelection()?.toString()) return
                const body = event.currentTarget.querySelector<HTMLElement>('.editor-body')
                if (!body || event.clientY < body.getBoundingClientRect().bottom - 2) return
                const current = libraryProjection.note(libraryStore.getSnapshot(), noteId)
                if (!current) return
                getEditor(noteId, current.content).commands.focus('end')
              }}
            >
              {note.trashed && (
                <div className="pane-banner">
                  <span>This note is in Trash.</span>
                  <button className="btn btn-sm" onClick={() => update(noteId, { trashed: false })}>
                    Restore note
                  </button>
                </div>
              )}
              {message && (
                <div className="pane-banner" role="alert">
                  <span>{message}</span>
                  <button className="btn btn-sm" onClick={() => setMessage('')}>
                    Dismiss
                  </button>
                </div>
              )}
              {conflict && (
                <div role="alert" className="note-file is-warning">
                  <span>This note was changed in another window.</span>
                  <button className="btn btn-plain btn-sm" onClick={() => setResolving(true)}>
                    Resolve changes
                  </button>
                </div>
              )}
              <article className="note-article" ref={articleRef}>
                <div className="note-meta">
                  <span>{noteDate.format(note.updated)}</span>
                  <span aria-hidden="true">·</span>
                  <NoteStatistics noteId={noteId} />
                  <SaveStatus />
                </div>
                <NoteTitleField
                  spellCheck={appearance.spellcheck}
                  value={note.title}
                  readOnly={readOnly}
                  canEnterEditor={!readOnly}
                  onChange={(nextValue) => update(noteId, { title: nextValue })}
                  onEnterEditor={() =>
                    getEditor(
                      noteId,
                      libraryProjection.note(libraryStore.getSnapshot(), noteId)!.content,
                    ).commands.focus('start')
                  }
                />
                {noteError && (
                  <div role="alert" className="note-file is-error">
                    <span>{noteError}</span>
                    <button className="btn btn-plain btn-sm" onClick={() => void libraryStore.load(noteId, true)}>
                      Retry
                    </button>
                  </div>
                )}
                {loaded && (
                  <NoteEditor
                    appearance={appearance}
                    readOnly={readOnly}
                    key={`${noteId}:${state.syncGeneration}`}
                    noteId={noteId}
                    noteLinks={noteLinks}
                    onOpenTag={() => {}}
                    cursorSettings={appearance}
                    onChange={(content, text) => update(noteId, { content, text, hasTasks: undefined })}
                  />
                )}
              </article>
            </div>
          </div>
        </div>
        <div className="notices">
          <SaveFeedback syncNow={() => {}} />
        </div>
        <LiveFileConflictDialog
          noteId={resolving && conflict ? noteId : null}
          error={conflict ?? ''}
          onClose={() => setResolving(false)}
        />
      </div>
    </ShortcutContext.Provider>
  )
}
