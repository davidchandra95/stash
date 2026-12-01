import { Suspense, lazy, useCallback, useEffect, useState, type CSSProperties } from 'react'
import { isTauri } from '@tauri-apps/api/core'
import type { PaletteScope } from './components/CommandPalette'
import { MotionPresence, motion } from './motion'
import { platform } from './platform'
import { ShortcutContext, useShortcutActions } from './useShortcuts'
import { library as libraryStore } from './storage/useLibrary'
import { sameEditorNotes, useSettledLibrary } from './storage/settled'
import type { Note } from './model'
import { AppContext, AppStore, AppVersionContext } from './app/context'
import { useAppController } from './app/useAppController'
import { useLayoutMotion } from './layoutMotion'
import ActivityRail from './app/ActivityRail'
import AppBar from './app/AppBar'
import Sidebar from './app/Sidebar'
import NoteListPane from './app/NoteListPane'
import EditorPane from './app/EditorPane'
import Overlays from './app/Overlays'

const CommandPalette = lazy(() => import('./components/CommandPalette'))
const DictationComposer = lazy(() => import('./dictation/Composer'))
const ProjectPane = lazy(() => import('./projects/ProjectPane'))

const noNotes: Note[] = []

/** Tracks which pane the user last worked in, and whether the window is key. */
function usePaneFocus() {
  const [pane, setPane] = useState<string | null>(null)
  const [windowActive, setWindowActive] = useState(() => document.hasFocus())
  useEffect(() => {
    const focus = () => setWindowActive(true)
    const blur = () => setWindowActive(false)
    window.addEventListener('focus', focus)
    window.addEventListener('blur', blur)
    return () => {
      window.removeEventListener('focus', focus)
      window.removeEventListener('blur', blur)
    }
  }, [])
  const track = (event: { target: EventTarget }) => {
    const owner = (event.target as Element).closest?.<HTMLElement>('[data-pane]')
    if (owner) setPane(owner.dataset.pane ?? null)
  }
  return { pane, windowActive, track }
}

export default function App() {
  const app = useAppController()
  const [store] = useState(() => new AppStore(app))
  store.app = app
  const { library, appearance, workspace } = app
  const blocked = library.quitting || library.syncing || library.converting
  const [palette, setPalette] = useState<{ open: boolean; scope: PaletteScope }>({
    open: false,
    scope: 'titles',
  })
  const [paletteEverOpened, setPaletteEverOpened] = useState(false)
  useEffect(() => {
    if (palette.open) setPaletteEverOpened(true)
  }, [palette.open])
  const showPalette = palette.open || paletteEverOpened
  const openSearch = useCallback(() => setPalette({ open: true, scope: 'titles' }), [])
  const paletteNotes = useSettledLibrary(
    (state) => (palette.open ? state.notes : noNotes),
    sameEditorNotes,
    palette.open ? 'open' : '',
  )
  const paneFocus = usePaneFocus()
  useLayoutMotion(app.appRef)

  useShortcutActions(
    {
      'quick-open': () => setPalette({ open: true, scope: 'titles' }),
      search: () => setPalette({ open: true, scope: 'bodies' }),
    },
    !library.ready || blocked,
    appearance.shortcuts ?? {},
  )
  useEffect(() => {
    if (blocked) setPalette((value) => (value.open ? { ...value, open: false } : value))
  }, [blocked])

  // Native vibrancy needs a transparent page behind the sidebar. Only the native theme uses it, and not in sepia.
  const nativeChrome = isTauri() && platform.platform === 'macos'
  const vibrancy =
    nativeChrome &&
    appearance.translucentSidebar &&
    appearance.interfaceTheme === 'native' &&
    appearance.colorMode !== 'sepia'
  useEffect(() => {
    document.documentElement.toggleAttribute('data-vibrancy', vibrancy)
  }, [vibrancy])

  if (!library.ready)
    return (
      <div ref={app.appRef} className="startup">
        <h2>{library.startupError ? 'Couldn’t open your library' : 'Opening your library…'}</h2>
        {library.startupError && (
          <>
            <p role="alert">{library.startupError}</p>
            <p>Your existing library has not been replaced.</p>
            <button className="btn" onClick={() => void library.retryOpen()}>
              Try again
            </button>
          </>
        )}
      </div>
    )

  const sidebarVisible = app.sidebar && !app.focus
  const className = [
    'window',
    workspace.documentId && 'pdf-active',
    app.projectView && 'project-active',
    app.dictationTarget && 'has-dictation',
    app.focus && 'focus-mode',
    !sidebarVisible && 'no-sidebar',
    !app.noteListVisible && 'no-note-list',
    (app.paneResize.resizing || app.contentsResize.resizing) && 'is-resizing',
    nativeChrome && 'native-chrome',
    appearance.layout === 'cards' && 'layout-cards',
    !paneFocus.windowActive && 'is-inactive',
  ]
    .filter(Boolean)
    .join(' ')

  return (
    <ShortcutContext.Provider value={appearance.shortcuts ?? {}}>
      <AppContext.Provider value={store}>
        <AppVersionContext.Provider value={app}>
          <div
            className={className}
            ref={app.appRef}
            data-active-pane={paneFocus.pane ?? undefined}
            style={app.variables as CSSProperties}
            onPointerDownCapture={paneFocus.track}
            onFocusCapture={paneFocus.track}
          >
            <AppBar onSearch={openSearch} />
            <MotionPresence open={!app.focus} duration={motion.sidebar} initial={false}>
              <ActivityRail />
            </MotionPresence>
            <MotionPresence open={sidebarVisible} duration={motion.sidebar} initial={false}>
              <Sidebar />
            </MotionPresence>
            <NoteListPane />
            {sidebarVisible && (
              <div {...app.paneResize.dividerProps('sidebar')} aria-controls="notebook-sidebar" />
            )}
            {app.noteListVisible && (
              <div {...app.paneResize.dividerProps('noteList')} aria-controls="note-list" />
            )}
            <EditorPane />
            {app.projectView && (
              <Suspense fallback={null}>
                <ProjectPane />
              </Suspense>
            )}
            <Overlays />
            {app.dictationTarget && (
              <Suspense fallback={null}>
                <DictationComposer
                  target={app.dictationTarget}
                  stopRequest={app.dictationStopRequest}
                  activeNoteId={app.active?.id}
                  onClose={app.closeDictation}
                />
              </Suspense>
            )}
            {showPalette && (
              <Suspense fallback={null}>
                <CommandPalette
                  open={palette.open}
                  onOpenChange={(open) => setPalette((value) => ({ ...value, open }))}
                  initialScope={palette.scope}
                  notes={paletteNotes}
                  notebooks={app.notebooks}
                  projects={app.projects.projects}
                  tasks={app.projects.tasks}
                  disabled={blocked}
                  recentNoteIds={library.workspace?.recentNoteIds ?? []}
                  commands={app.paletteCommands}
                  readNote={libraryStore.readSearchNote}
                  searchCandidates={libraryStore.searchCandidates}
                  onSelect={(id, newTab) => {
                    if (!app.notes.some((note) => note.id === id && !note.trashed)) return
                    if (newTab) workspace.open(id, true)
                    else workspace.preview(id)
                    app.setFocus(false)
                  }}
                  onSelectProject={app.openProject}
                  onSelectTask={app.openTask}
                  onSelectMatch={(request, newTab) => {
                    if (!app.notes.some((note) => note.id === request.noteId && !note.trashed))
                      return
                    if (newTab) workspace.open(request.noteId, true)
                    else workspace.preview(request.noteId)
                    app.setFocus(false)
                    app.setFindOpen(true)
                    app.setMatchNavigation(request)
                  }}
                />
              </Suspense>
            )}
          </div>
        </AppVersionContext.Provider>
      </AppContext.Provider>
    </ShortcutContext.Provider>
  )
}
