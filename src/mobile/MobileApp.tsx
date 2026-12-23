import TaskCalendar, { savedCalendarDate } from '../projects/TaskCalendar'
import { MobileHabitList, MobileHabitPage } from './MobileHabits'
import MobileActivity from './MobileActivity'
import HabitDialog from '../habits/HabitDialog'
import { habitStore, useHabits } from '../habits/store'
import type { Habit } from '../habits/model'
import { useDocumentTheme } from '../appearance'
import {
  lazy,
  Suspense,
  useEffect,
  useLayoutEffect,
  useReducer,
  useRef,
  useState,
  type CSSProperties,
  type ReactNode,
} from 'react'
import AppTooltip from '../components/AppTooltip'
import { LiveNoteInformation } from '../storage/libraryReaders'
import NoteListNotebook from '../components/NoteListNotebook'
import VirtualNoteRows from '../components/VirtualNoteRows'
import {
  normalizeNoteListMode,
  noteListModes,
  notePreview,
  noteNotebookContext,
  type NoteListMode,
} from '../noteListPresentation'
import MobileSheet from './MobileSheet'
import MobilePopup, { usePopupAnchor } from './MobilePopup'
import MobileCollection from './MobileCollection'
import { useMobileMotion } from './useMobileMotion'
import { addPluginListener, invoke, isTauri } from '@tauri-apps/api/core'
import { platform } from '../platform'
import { onBackButtonPress } from '@tauri-apps/api/app'
import { writeText } from '@tauri-apps/plugin-clipboard-manager'
import {
  Activity,
  FileText,
  Bell,
  CalendarClock,
  CircleCheck,
  Calendar,
  Pencil,
  Target,
  ArrowDownWideNarrow,
  ArrowLeft,
  Book,
  Columns2,
  CalendarDays,
  ChevronDown,
  ChevronRight,
  FilePlus2,
  Files,
  FolderPlus,
  Inbox,
  ListChecks,
  ListFilter,
  ListTodo,
  Hash,
  MoreHorizontal,
  MoreVertical,
  BookPlus,
  PenLine,
  Plus,
  Search,
  Settings2,
  X,
  Pin,
  PinOff,
  Star,
  StarOff,
  BookOpen,
  Copy,
  Link,
  List,
  Info,
  Trash2,
  ArchiveRestore,
  RefreshCw,
  type IconComponent,
} from '../icons'
import { useLibrary, library } from '../storage/useLibrary'
import { parsePdfCitation, resolvePdfCitation } from '../pdf/citations'
import { pdfStore, usePdfs } from '../pdf/store'
import { PdfToolbarButton } from '../pdf/PdfTooltip'
import {
  isNoteStatus,
  matchesView,
  noteStatuses,
  noteStatusLabel,
  type Note,
  type Notebook,
  type NoteStatus,
  type View,
} from '../model'
import { noteStatusIcons } from '../noteStatus'
import { fontFamily } from '../fonts'
import { headingStyleVariables } from '../headingStyles'
import { motion, useAnimatedItems, useMotionPreference } from '../motion'
import { ShortcutContext } from '../useShortcuts'
import { useNoteActions } from '../useNoteActions'
import { notebookPath } from '../notebooks'
import { compileQuery, parseQuery } from '../search/query'
import { NotebookIconGlyph } from '../notebookIcons'
import NoteEditor from '../components/NoteEditor'
import NoteTools from '../components/NoteTools'
import NotebookDialog from '../components/NotebookDialog'
import NotebookDeleteDialog from '../components/NotebookDeleteDialog'
import MobileSettings from './MobileSettings'
import SyncConnection from '../components/SyncConnection'
import { formatSyncTime } from '../syncTime'
import { getEditor } from '../editor/session'
import { followsFirstLine } from '../noteTitles'
import { startAutoSync } from '../autoSync'
import {
  currentRoutes,
  initialNavigation,
  mobileNavigation,
  projectRoute,
  type MobileRoute,
  type MobileTab,
  type TaskDateView,
  type SettingsCategory,
} from './navigation'
import RecentReminders, { useRecentReminders } from '../projects/RecentReminders'
import { useTaskReminders } from '../projects/reminderService'
import { TaskRowsMotion } from '../projects/useTaskToggle'
import { projectStore, useProjects } from '../projects/store'
import { setRepeatNotify, type Notify } from '../projects/actions'
import {
  bySort,
  health,
  isOpenProject,
  progress,
  taskTags,
  taskViewMeta,
  type Project,
  type TaskListView,
} from '../projects/model'
import ProjectRing from '../projects/ProjectRing'
import FilterDialog from '../projects/FilterDialog'
import {
  copyFilter,
  filterOf,
  filterView,
  isFilterView,
  maxFilters,
  openFilterCount,
  type TaskFilter,
} from '../projects/filters'
import { deleteTaskFilter, saveTaskFilter } from '../projects/filterActions'
import { newId } from '../projects/store'
import { FilterActionsMenu } from './MobileFilters'
import ProjectDialog from '../projects/ProjectDialog'
import DeleteProjectDialog from '../projects/DeleteProjectDialog'
import { taskLink } from '../editor/taskReferences'
import {
  AddTaskSheet,
  addTaskDefaults,
  openCount,
  ProjectList,
  ProjectPage,
  projectName,
  projectSheetTitle,
  ProjectSheetBody,
  TaskDateList,
  TaskPage,
  type AddTaskDefaults,
  type ProjectSheet,
} from './MobileProjects'

function NoteStatusGlyph({ status }: { status?: NoteStatus | null }) {
  const Icon = status ? noteStatusIcons[status] : CircleCheck
  return <Icon aria-hidden="true" />
}

const PdfReader = lazy(() => import('../pdf/PdfViewer'))
const viewNames: Record<string, string> = {
  all: 'All notes',
  today: 'Today',
  todo: 'To-do',
  uncategorized: 'Uncategorized',
  pinned: 'Pinned notes',
  quickAccess: 'Quick Access',
  trash: 'Trash',
}
// The same views and icons as the desktop sidebar.
const viewIcons: Record<string, IconComponent> = {
  all: Files,
  today: CalendarDays,
  todo: ListTodo,
  uncategorized: Inbox,
  pinned: Pin,
  quickAccess: Star,
  trash: Trash2,
  ...Object.fromEntries(noteStatuses.map(({ id }) => [`status:${id}`, noteStatusIcons[id]])),
}
const categoryNames = {
  appearance: 'Appearance',
  typography: 'Typography',
  editor: 'Editor',
  defaults: 'Defaults',
  notifications: 'Notifications',
  sync: 'Sync',
}
type BrowsePage = 'status' | 'tags' | 'pdfs' | 'filters'
const browseTitles = { status: 'Status', tags: 'Tags', pdfs: 'PDFs', filters: 'Filters' }
const tabs: { id: MobileTab; label: string; Icon: typeof FileText }[] = [
  { id: 'notes', label: 'Notes', Icon: FileText },
  { id: 'tasks', label: 'Tasks', Icon: ListTodo },
  { id: 'calendar', label: 'Calendar', Icon: CalendarDays },
  { id: 'habits', label: 'Habits', Icon: Target },
]
type Overlay =
  | { kind: 'list-actions' }
  /** Everything the page title opens: the tab's lists, with longer groups as pages inside. */
  | { kind: 'browse'; tab: 'notes' | 'tasks'; page?: BrowsePage }
  | { kind: 'add-task'; defaults: AddTaskDefaults }
  | { kind: 'note-actions' | 'organization' | 'information' | 'status'; id: string }
  | { kind: 'book-actions'; id: string }
  | { kind: 'filter-actions'; id: string }
  | ProjectSheet
const isProjectSheet = (overlay: Overlay | null): overlay is ProjectSheet =>
  !!overlay && (overlay.kind.startsWith('project-') || overlay.kind.startsWith('task-'))

/** Android parses only rgb() and hex; a tinted surface computes to a color() or oklab() value. */
function plainColor(color: string) {
  if (!color || /^(rgb|#)/.test(color)) return color
  const context = document.createElement('canvas').getContext('2d')
  if (!context) return color
  context.fillStyle = color
  context.fillRect(0, 0, 1, 1)
  const [r, g, b] = context.getImageData(0, 0, 1, 1).data
  return `rgb(${r}, ${g}, ${b})`
}

export default function MobileApp() {
  const state = useLibrary()
  const { notes, notebooks, appearance } = state
  const projectData = useProjects(state.ready)
  const habitData = useHabits(state.ready)
  const [habitDialog, setHabitDialog] = useState<{ habit?: Habit } | null>(null)
  useEffect(
    () =>
      library.registerFlush(async () => {
        // Android Back and app pause can leave the last field focused. Let its blur handler
        // commit the draft before taking the snapshot of outstanding saves.
        const field = document.activeElement
        if (field instanceof HTMLElement && field.matches('.mobile-task-page :is(input, textarea)')) {
          field.blur()
        }
        await Promise.all([habitStore.flush(), projectStore.flush()])
      }),
    [],
  )
  const pdfs = usePdfs(state.ready)
  useEffect(() => library.registerFlush(pdfStore.flush), [])
  const pdfInput = useRef<HTMLInputElement>(null)
  const [pdfImporting, setPdfImporting] = useState(false)
  const [projectsLayout, setProjectsLayout] = useState<'list' | 'timeline'>('list')
  const [taskLayout, setTaskLayout] = useState<'list' | 'board'>('list')
  const [navigation, dispatch] = useReducer(mobileNavigation, undefined, initialNavigation)
  const routes = currentRoutes(navigation)
  const route = routes.at(-1)!
  const [overlay, setOverlay] = useState<Overlay | null>(null)
  const popup = usePopupAnchor()
  const OverlayPanel =
    overlay?.kind === 'add-task' || overlay?.kind === 'task-when' || overlay?.kind === 'project-dates'
      ? MobileSheet
      : MobilePopup
  const [bookDialog, setBookDialog] = useState<{ parent?: Notebook; notebook?: Notebook } | null>(
    null,
  )
  const [deleteBook, setDeleteBook] = useState<Notebook | null>(null)
  const [projectDialog, setProjectDialog] = useState<{ project?: Project } | null>(null)
  const [filterDialog, setFilterDialog] = useState<{ filter?: TaskFilter } | null>(null)
  const [projectToDelete, setProjectToDelete] = useState<Project | null>(null)
  const [projectNotice, setProjectNotice] = useState<Parameters<Notify>[0]>(null)
  useEffect(() => setRepeatNotify(setProjectNotice), [])
  const notice = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const element = notice.current
    if (!projectNotice || !element) return
    // An Undo action focused by a keyboard user must stay available.
    let timer: number
    const pause = () => window.clearTimeout(timer)
    const resume = () => {
      pause()
      timer = window.setTimeout(() => setProjectNotice(null), 6000)
    }
    if (!element.contains(document.activeElement)) resume()
    element.addEventListener('focusin', pause)
    element.addEventListener('focusout', resume)
    return () => {
      pause()
      element.removeEventListener('focusin', pause)
      element.removeEventListener('focusout', resume)
    }
  }, [projectNotice])
  const [collapsed, setCollapsed] = useState<Set<string>>(new Set())
  const [findOpen, setFindOpen] = useState(false)
  const [contentsOpen, setContentsOpen] = useState(false)
  const [searchOpen, setSearchOpen] = useState(false)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const busyRef = useRef(false)
  const [calendarHeader, setCalendarHeader] = useState<HTMLElement | null>(null)
  const keyboardVisible = useRef(false)
  const [keyboardOpen, setKeyboardOpen] = useState(false)
  /** The note body has the caret, so the formatting bar shows. */
  const [writing, setWriting] = useState(false)
  const scroll = useRef<HTMLDivElement>(null)
  const titleInput = useRef<HTMLTextAreaElement>(null)
  const root = useRef<HTMLDivElement>(null)
  const note = route.kind === 'note' ? notes.find((n) => n.id === route.id) : undefined
  const active = note && state.loaded.has(note.id) ? note : undefined
  const blocked = busy || state.syncing || state.converting
  const noteListMode = normalizeNoteListMode(state.workspace?.noteListMode)
  const listModeScroll = useRef<number | null>(null)
  const listModeFocus = useRef(false)
  useLayoutEffect(() => {
    if (listModeScroll.current !== null && scroll.current) {
      scroll.current.scrollTop = listModeScroll.current
      listModeScroll.current = null
    }
    if (listModeFocus.current && !overlay) {
      root.current?.querySelector<HTMLButtonElement>('[aria-label="Page actions"]')?.focus()
      listModeFocus.current = false
    }
  }, [noteListMode, overlay])
  const changeListMode = (mode: NoteListMode) => {
    listModeFocus.current = true
    if (mode !== noteListMode) {
      listModeScroll.current = scroll.current?.scrollTop ?? null
      library.setNoteListMode(mode)
    }
    setOverlay(null)
  }
  const [nativeReduced, setNativeReduced] = useState(false)
  useMotionPreference(appearance.animationsEnabled, nativeReduced)

  useEffect(() => {
    const element = document.documentElement
    const pointer = () => {
      element.dataset.mobileFocusInput = 'pointer'
    }
    const keyboard = (event: KeyboardEvent) => {
      // Typing on an Android keyboard is still touch input. Show rings for keyboard navigation.
      if (event.key === 'Tab' || event.key.startsWith('Arrow')) {
        element.dataset.mobileFocusInput = 'keyboard'
      }
    }
    document.addEventListener('pointerdown', pointer, true)
    document.addEventListener('keydown', keyboard, true)
    return () => {
      document.removeEventListener('pointerdown', pointer, true)
      document.removeEventListener('keydown', keyboard, true)
      delete element.dataset.mobileFocusInput
    }
  }, [])

  useEffect(() => {
    const inside = (target: EventTarget | null) =>
      target instanceof Element && !!target.closest('.tiptap, .writing-dock')
    const enter = (event: FocusEvent) => setWriting(inside(event.target))
    const leave = (event: FocusEvent) => setWriting(inside(event.relatedTarget))
    document.addEventListener('focusin', enter)
    document.addEventListener('focusout', leave)
    return () => {
      document.removeEventListener('focusin', enter)
      document.removeEventListener('focusout', leave)
    }
  }, [])

  // Color mode and accent live on <html>, so sheets and dialogs share them.
  const dark = useDocumentTheme(appearance)
  useLayoutEffect(() => {
    document.documentElement.dataset.platform = 'mobile'
  }, [])
  useEffect(() => {
    if (!isTauri() || !state.ready || !root.current) return
    // The Android system bars match the content surface behind the app bar.
    const background = plainColor(getComputedStyle(root.current).backgroundColor)
    void invoke('set_mobile_appearance', { dark, background }).catch((e) => setError(String(e)))
  }, [
    state.ready,
    dark,
    appearance.colorMode,
    appearance.interfaceTheme,
    appearance.accent,
    appearance.customAccent,
    appearance.surfaceColor,
  ])
  useEffect(() => {
    const viewport = window.visualViewport
    const update = () => {
      document.documentElement.style.setProperty(
        '--mobile-height',
        `${viewport?.height ?? window.innerHeight}px`,
      )
      document.documentElement.style.setProperty('--mobile-top', `${viewport?.offsetTop ?? 0}px`)
      document.documentElement.style.setProperty(
        '--mobile-bottom',
        `${Math.max(0, window.innerHeight - (viewport?.height ?? window.innerHeight) - (viewport?.offsetTop ?? 0))}px`,
      )
    }
    const resize = () => {
      // A focus scroll can arrive while the keyboard is still moving. Only a
      // resize makes the WebView's own height authoritative again.
      document.documentElement.style.removeProperty('--mobile-keyboard-edge')
      update()
    }
    update()
    // The keyboard may already be open for the notebook name. Reveal results on focus
    // as well as on resize, even when switching fields leaves the viewport unchanged.
    const revealIconResults = () => {
      const field = document.activeElement
      if (field?.matches('.notebook-icon-picker input[type="search"]')) {
        field.closest('.field-shell')?.scrollIntoView({ block: 'start' })
      }
    }
    document.addEventListener('focusin', revealIconResults)
    viewport?.addEventListener('resize', resize)
    viewport?.addEventListener('resize', revealIconResults)
    viewport?.addEventListener('scroll', update)
    window.addEventListener('resize', resize)
    return () => {
      document.removeEventListener('focusin', revealIconResults)
      viewport?.removeEventListener('resize', revealIconResults)
      viewport?.removeEventListener('resize', resize)
      viewport?.removeEventListener('scroll', update)
      window.removeEventListener('resize', resize)
    }
  }, [])
  useEffect(() => {
    if (note) void library.activate(note.id)
  }, [note?.id, state.syncGeneration])
  const pageKey =
    route.kind === 'note'
      ? `note:${route.id}`
      : route.kind === 'list'
        ? `list:${route.view}`
        : route.kind === 'settings'
          ? `settings:${route.category ?? ''}`
          : route.kind === 'calendar' ||
          route.kind === 'reminders' ||
          route.kind === 'habits' ||
          route.kind === 'activity'
            ? route.kind
            : route.kind === 'projects'
              ? 'projects'
            : route.kind === 'tasks'
                ? `tasks:${route.view}`
                : `${route.kind}:${route.id}`
  // Two tabs can show the same page; each keeps its own scroll.
  const routeKey = `${navigation.tab}/${pageKey}`
  const tabIndex = tabs.findIndex(({ id }) => id === navigation.tab)
  const layout = route.kind === 'project' ? taskLayout : route.kind === 'projects' ? projectsLayout : ''
  useMobileMotion(root, `${routeKey}/${layout}`, tabIndex, routes.length)
  // A note that goes away while focused sends no focusout.
  useEffect(() => {
    setWriting(!!document.activeElement?.closest('.tiptap, .writing-dock'))
  }, [routeKey])
  const animateRows = useAnimatedItems(
    scroll,
    '[data-motion-key]',
    `${routeKey}:${route.kind === 'list' ? route.query : ''}:${noteListMode}`,
    motion.row,
    false,
    true,
  )
  const actions = useNoteActions((id, patch) => {
    if (patch && 'pinned' in patch) animateRows(id)
  })
  useLayoutEffect(() => {
    if (scroll.current) scroll.current.scrollTop = 'scroll' in route ? route.scroll : 0
    setFindOpen(false)
    setContentsOpen(false)
  }, [routeKey, active?.id])
  useLayoutEffect(() => {
    const resize = () => {
      const input = titleInput.current
      if (input) {
        input.style.height = '0'
        input.style.height = `${input.scrollHeight}px`
      }
    }
    resize()
    window.addEventListener('resize', resize)
    return () => window.removeEventListener('resize', resize)
  }, [active?.title, active?.id])
  useEffect(() => {
    if (route.kind === 'note' && route.focusTitle && active && !blocked && titleInput.current) {
      // "First line" notes start in the body, which then names the note.
      if (followsFirstLine(active.id)) getEditor(active.id, active.content).commands.focus('start')
      else titleInput.current.focus()
      if (isTauri())
        void invoke('set_mobile_keyboard', { visible: true }).catch((e) => setError(String(e)))
      dispatch({ type: 'replace', route: { ...route, focusTitle: false } })
    }
  }, [route, active?.id, blocked])

  useEffect(() => {
    if (!active) return
    const keepCaretVisible = () =>
      requestAnimationFrame(() => {
        const editor = getEditor(active.id, active.content)
        if (editor.isFocused) editor.commands.scrollIntoView()
        else if (document.activeElement === titleInput.current)
          titleInput.current?.scrollIntoView({ block: 'nearest' })
      })
    window.addEventListener('resize', keepCaretVisible)
    window.visualViewport?.addEventListener('resize', keepCaretVisible)
    return () => {
      window.removeEventListener('resize', keepCaretVisible)
      window.visualViewport?.removeEventListener('resize', keepCaretVisible)
    }
  }, [active?.id])

  const capture = () => {
    if ('scroll' in route)
      dispatch({
        type: 'replace',
        route: { ...route, scroll: scroll.current?.scrollTop ?? route.scroll },
      })
  }
  const perform = async (run: () => void | Promise<void>, close = true) => {
    if (busyRef.current || state.syncing || state.converting) return
    busyRef.current = true
    setBusy(true)
    setError('')
    try {
      await library.flush()
      await run()
      if (close) setOverlay(null)
    } catch (e) {
      setError(String(e))
    } finally {
      busyRef.current = false
      setBusy(false)
    }
  }
  const push = (next: MobileRoute) =>
    void perform(() => {
      capture()
      dispatch({ type: 'push', route: next })
    })
  const navigate = (view: View, nested = false) =>
    void perform(() => {
      if (nested) {
        capture()
        dispatch({
          type: 'push',
          route: { kind: 'list', view, query: '', scroll: 0, sortTitle: false },
        })
      } else dispatch({ type: 'library', view })
      setSearchOpen(false)
    })
  const openNote = (id: string) => push({ kind: 'note', id, scroll: 0 })
  const openTask = (id: string) => push({ kind: 'task', id, scroll: 0 })
  useTaskReminders(projectData.ready, (id) =>
    void perform(() => {
      capture()
      dispatch({ type: 'push', route: { kind: 'task', id, scroll: 0 }, tab: 'tasks' })
    }),
  )
  const selectTab = (tab: MobileTab) =>
    void perform(() => {
      if (tab !== navigation.tab) capture()
      else if (routes.length === 1 && scroll.current) scroll.current.scrollTop = 0
      dispatch({ type: 'tab', tab })
      setSearchOpen(false)
    })
  const { unread: recentUnread } = useRecentReminders()
  const openProjects = (project?: string) =>
    void perform(() => {
      dispatch({ type: 'projects', project })
      setSearchOpen(false)
    })
  const openTaskList = (view: TaskDateView | 'inbox') =>
    void perform(() => {
      dispatch({ type: 'tasks', view })
      setSearchOpen(false)
    })
  const taskViewRow = (view: TaskListView, icon: ReactNode, label = taskViewMeta(view).label) => {
    const selected = route.kind === 'tasks' && route.view === view
    return (
      <button
        key={view}
        className={selected ? 'selected' : ''}
        aria-current={selected ? 'page' : undefined}
        onClick={() => openTaskList(view)}
      >
        {icon}
        <span>{label}</span>
      </button>
    )
  }
  const filterRow = (filter: TaskFilter) => {
    const view = filterView(filter)
    const selected = route.kind === 'tasks' && route.view === view
    const total = appearance.sidebarCounts ? openFilterCount(projectData.tasks, filter) : 0
    return (
      <button
        key={filter.id}
        className={selected ? 'selected' : ''}
        aria-current={selected ? 'page' : undefined}
        onClick={() => openTaskList(view)}
      >
        <ListFilter aria-hidden="true" />
        <span>{filter.name}</span>
        {total > 0 && <small className="count">{total}</small>}
      </button>
    )
  }
  const canAddFilter = appearance.taskFilters.length < maxFilters
  const duplicateFilter = (filter: TaskFilter) => {
    const copy = copyFilter(filter, newId())
    saveTaskFilter(copy)
    setOverlay(null)
    openTaskList(filterView(copy))
  }
  const removeFilter = (filter: TaskFilter) => {
    setOverlay(null)
    if (deleteTaskFilter(filter, setProjectNotice) && route.kind === 'tasks' && route.view === filterView(filter))
      dispatch({ type: 'replace', route: { kind: 'tasks', view: 'today', scroll: 0 } })
  }
  const importPdf = async (file?: File) => {
    setPdfImporting(true)
    try {
      const doc = file ? await pdfStore.import(file) : await pdfStore.pick()
      if (doc) {
        setOverlay(null)
        push({ kind: 'pdf', id: doc.id })
      }
    } catch (failure) {
      setError(String(failure))
    } finally {
      setPdfImporting(false)
    }
  }
  const openPdfNotes = async (id: string) => {
    const doc = pdfs.documents.find((item) => item.id === id)
    if (!doc) return
    try {
      openNote(await library.ensurePdfCompanion(doc))
    } catch (failure) {
      setError(String(failure))
    }
  }
  useEffect(() => {
    const open = (event: Event) => {
      try {
        const citation = parsePdfCitation((event as CustomEvent<string>).detail)
        if (!citation) throw Error('This PDF citation is malformed or uses an unsupported version.')
        const { document: doc, changed } = resolvePdfCitation(citation, pdfs.documents)
        if (changed)
          setError('This PDF differs from the quoted revision. The selected region cannot be shown.')
        push({
          kind: 'pdf',
          id: doc.id,
          target: {
            page: citation.page,
            requestId: crypto.randomUUID(),
            regions: changed ? undefined : citation.regions,
          },
        })
      } catch (failure) {
        setError(String(failure))
      }
    }
    document.addEventListener('pdf-citation', open)
    return () => document.removeEventListener('pdf-citation', open)
  })
  const copyTaskLink = (id: string) => {
    const text = taskLink(id)
    void (isTauri() ? writeText(text) : navigator.clipboard.writeText(text)).catch((e) =>
      setError(`Couldn’t copy the task link. ${String(e)}`),
    )
  }
  const newNote = (notebookId?: string) =>
    void perform(() => {
      const view = route.kind === 'list' ? route.view : 'all'
      const created = actions.create(view, notebookId)
      if (created) {
        capture()
        dispatch({
          type: 'push',
          route: { kind: 'note', id: created.id, focusTitle: true, scroll: 0 },
        })
      }
    })
  const openSettings = (category?: SettingsCategory) =>
    void perform(() => {
      capture()
      dispatch({ type: 'push', route: { kind: 'settings' } })
      if (category) dispatch({ type: 'push', route: { kind: 'settings', category } })
    })
  const sync = () => {
    if (!state.syncStatus?.configured) {
      openSettings('sync')
      return
    }
    void perform(async () => {
      await library.sync()
    })
  }
  const syncConfigured = !!state.syncStatus?.configured
  useEffect(() => {
    if (!syncConfigured || !appearance.autoSyncMinutes) return
    return startAutoSync(appearance.autoSyncMinutes * 60_000, () => {
      if (document.activeElement instanceof HTMLElement) document.activeElement.blur()
      void library.sync()
    })
  }, [syncConfigured, appearance.autoSyncMinutes])
  const closeKeyboard = () => {
    if (isTauri() && !keyboardVisible.current) return false
    const element = document.activeElement
    if (
      element instanceof HTMLElement &&
      (element.isContentEditable || element.matches('input, textarea'))
    ) {
      element.blur()
      if (isTauri())
        void invoke('set_mobile_keyboard', { visible: false }).catch((e) => setError(String(e)))
      return true
    }
    return false
  }
  /** Return to the first page of a date form or the list menu. */
  const overlayBack = () =>
    setOverlay(
      overlay?.kind === 'task-when' && overlay.inner
        ? { kind: 'task-when', id: overlay.id, view: 'main' }
        : overlay?.kind === 'browse' && overlay.page
          ? { kind: 'browse', tab: overlay.tab }
          : null,
    )
  const leavePage = () =>
    void perform(async () => {
      if (routes.length > 1 || navigation.tab !== 'notes') {
        if (routes.length === 1) capture()
        dispatch({ type: 'back' })
      } else if (isTauri()) await invoke('mobile_background')
    })
  /** The bar's arrow leaves at once; Android Back closes the keyboard and find bar first. */
  const arrowBack = () => {
    if (blocked) return
    closeKeyboard()
    setFindOpen(false)
    setContentsOpen(false)
    leavePage()
  }
  const back = () => {
    if (blocked) return
    if (overlay?.kind === 'browse' && overlay.page) {
      overlayBack()
      return
    }
    const popup = document.querySelector('.mobile-popup')
    if (popup) {
      popup.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))
      return
    }
    if (closeKeyboard()) return
    if (document.querySelector('.rich-menu')) {
      active &&
        getEditor(active.id, active.content).view.dom.dispatchEvent(new Event('writing-dismiss'))
      return
    }
    // The drawing dialog has its own Escape handling for Excalidraw's menus and dialogs.
    if (document.querySelector('.drawing-dialog')) {
      document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))
      return
    }
    // Let nested Radix controls dismiss before their owning sheet.
    const nested = document.querySelector('[role="menu"], .popover[role="dialog"]')
    if (nested) {
      nested.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))
      return
    }
    if (habitDialog) {
      setHabitDialog(null)
      return
    }
    if (bookDialog || deleteBook || projectDialog || filterDialog || projectToDelete) {
      setBookDialog(null)
      setDeleteBook(null)
      setProjectDialog(null)
      setFilterDialog(null)
      setProjectToDelete(null)
      return
    }
    if (overlay?.kind === 'task-when' && overlay.inner) {
      overlayBack()
      return
    }
    // Let the active sheet run its dismissal, including on Android Back.
    const owned = document.querySelector('[role="dialog"]:is(.mobile-sheet, .dialog)')
    if (owned) {
      owned.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))
      return
    }
    const closePanel = root.current?.querySelector<HTMLButtonElement>(
      '.mobile-arrange-close, [aria-label="Close PDF search"], .pdf-outline-header .icon-btn',
    )
    if (closePanel) {
      closePanel.click()
      return
    }
    if (route.kind === 'calendar' && route.monthDetail) {
      dispatch({ type: 'replace', route: { kind: 'calendar', scroll: 0 } })
      return
    }
    if (route.kind === 'list' && (searchOpen || route.query)) {
      dispatch({ type: 'replace', route: { ...route, query: '' } })
      setSearchOpen(false)
      return
    }
    if (findOpen || contentsOpen) {
      setFindOpen(false)
      setContentsOpen(false)
      return
    }
    leavePage()
  }
  const backRef = useRef(back)
  backRef.current = back
  useEffect(() => {
    if (!isTauri()) return
    const registration = onBackButtonPress(() => backRef.current())
    return () => {
      void registration.then((listener) => listener.unregister())
    }
  }, [])
  useEffect(() => {
    if (!isTauri() || platform.platform !== 'android') return
    const lifecycle = addPluginListener<{ reduceMotion?: boolean }>(
      'stash-platform',
      'lifecycle',
      ({ reduceMotion }) => {
        if (reduceMotion !== undefined) setNativeReduced(reduceMotion)
      },
    )
    const registration = addPluginListener<{ visible: boolean; targetHeight?: number }>(
      'stash-platform',
      'keyboard',
      (event) => {
        const edge = (event.targetHeight ?? 0) / window.devicePixelRatio
        if (edge > 0 && edge < window.innerHeight - 1) {
          document.documentElement.style.setProperty('--mobile-keyboard-edge', `${edge}px`)
        } else {
          document.documentElement.style.removeProperty('--mobile-keyboard-edge')
        }
        keyboardVisible.current = event.visible
        setKeyboardOpen(event.visible)
        // Closing the keyboard leaves the caret in the note, but the typing is over. A hardware
        // keyboard never opens this one, so it keeps the bar.
        if (document.activeElement?.closest('.tiptap')) setWriting(event.visible)
      },
    )
    return () => {
      document.documentElement.style.removeProperty('--mobile-keyboard-edge')
      void lifecycle.then((listener) => listener.unregister())
      void registration.then((listener) => listener.unregister())
    }
  }, [])
  const headingNotebook =
    route.kind === 'list' && route.view.startsWith('book:')
      ? notebooks.find((b) => b.id === route.view.slice(5))
      : undefined
  const routePdf =
    route.kind === 'pdf' ? pdfs.documents.find((doc) => doc.id === route.id) : undefined
  const title =
    route.kind === 'list'
      ? route.view.startsWith('book:')
        ? (headingNotebook?.name ?? 'Notebook')
        : route.view.startsWith('tag:')
          ? `#${route.view.slice(4)}`
          : route.view.startsWith('status:') && isNoteStatus(route.view.slice(7))
            ? noteStatusLabel(route.view.slice(7) as NoteStatus)
            : viewNames[route.view]
      : route.kind === 'settings'
        ? route.category
          ? categoryNames[route.category]
          : 'Settings'
        : route.kind === 'calendar'
          ? 'Calendar'
          : route.kind === 'reminders'
            ? 'Recent reminders'
          : route.kind === 'habits'
            ? 'Habits'
          : route.kind === 'activity'
            ? 'Activity'
          : route.kind === 'habit'
            ? 'Habit'
          : route.kind === 'projects'
            ? 'Projects'
            : route.kind === 'project'
              ? projectData.ready
                ? projectName(route.id, projectData.projects)
                : ''
            : route.kind === 'tasks'
              ? isFilterView(route.view)
                ? (filterOf(appearance.taskFilters, route.view)?.name ?? 'Filter')
                : taskViewMeta(route.view).label
              : route.kind === 'pdf'
                ? (routePdf?.name ?? 'PDF')
                : ''
  // A tab's own list names what it shows and opens the rest; pages above it have Back instead.
  const browseTab =
    routes.length === 1 && (navigation.tab === 'notes' || navigation.tab === 'tasks')
      ? navigation.tab
      : undefined
  // Keep the page behind quick add in place until Android restores the WebView,
  // which can happen after the form has already closed.
  const [backdrop, setBackdrop] = useState<{ width: number; height: number } | null>(null)
  const composing = overlay?.kind === 'add-task'
  useEffect(() => {
    if (!backdrop) return
    const release = () => {
      if (window.innerWidth !== backdrop.width || (!composing && window.innerHeight >= backdrop.height))
        setBackdrop(null)
    }
    release()
    window.addEventListener('resize', release)
    const fallback = composing ? undefined : window.setTimeout(() => setBackdrop(null), 750)
    return () => {
      window.removeEventListener('resize', release)
      window.clearTimeout(fallback)
    }
  }, [backdrop, composing])
  const showTabs = !['note', 'task', 'pdf'].includes(route.kind) && (!keyboardOpen || !!backdrop)
  const addTask = (defaults: AddTaskDefaults) => ({
    label: 'Add task',
    disabled: !projectData.ready,
    run: () => {
      if (!keyboardVisible.current)
        setBackdrop({ width: window.innerWidth, height: window.innerHeight })
      setOverlay({ kind: 'add-task', defaults })
      // Android shows the keyboard for a focused field only after a tap on it.
      if (isTauri())
        void invoke('set_mobile_keyboard', { visible: true }).catch((e) => setError(String(e)))
    },
  })
  /** The same action appears inline on an empty page and as a floating + on a full page. */
  const add = (() => {
    switch (route.kind) {
      case 'list':
        return route.view === 'trash'
          ? null
          : { label: 'New note', disabled: false, run: () => newNote() }
      case 'project': {
        const project = projectData.projects.find((p) => p.id === route.id && p.deletedAt === null)
        return project || route.id === 'inbox' ? addTask({ projectId: project?.id ?? null }) : null
      }
      case 'tasks': {
        const defaults = addTaskDefaults(route.view, appearance.taskFilters)
        return defaults && addTask(defaults)
      }
      case 'calendar':
        return {
          ...addTask({ projectId: null }),
          run: () => addTask({ projectId: null, defaultDue: savedCalendarDate() }).run(),
        }
      case 'projects':
        return { label: 'New project', disabled: false, run: () => setProjectDialog({}) }
      case 'habits':
        return { label: 'New habit', disabled: !habitData.ready, run: () => setHabitDialog({}) }
      default:
        return null
    }
  })()
  const compose = add && (
    <button
      className="mobile-compose"
      aria-label={add.label}
      disabled={blocked || add.disabled}
      onClick={add.run}
    >
      <Plus aria-hidden="true" />
      <span>{add.label}</span>
    </button>
  )
  const routeTask =
    route.kind === 'task' ? projectData.tasks.find((t) => t.id === route.id) : undefined
  const variables = {
    '--task-backdrop': backdrop ? `${backdrop.height}px` : undefined,
    '--title-font': fontFamily(appearance.titleFont),
    '--note-font': fontFamily(appearance.noteFont),
    '--code-font': fontFamily(appearance.codeFont),
    '--note-size': `${appearance.size}px`,
    '--writing-width': '100%',
    '--line-spacing': appearance.lineSpacing,
    '--paragraph-spacing': `${appearance.paragraphSpacing}px`,
    '--list-item-spacing': `${appearance.listItemSpacing}px`,
    '--editor-bottom-space': `${Math.max(112, appearance.editorBottomSpace)}px`,
    ...headingStyleVariables(appearance.headingStyles, appearance.noteFont),
  } as CSSProperties
  const listQuery =
    route.kind === 'list' ? compileQuery(parseQuery(route.query), notebooks) : undefined
  const listNotes =
    route.kind === 'list'
      ? notes
          .filter((n) => matchesView(n, route.view) && listQuery!.matches(n))
          .sort(
            (a, b) =>
              Number(b.pinned) - Number(a.pinned) ||
              (route.sortTitle ? a.title.localeCompare(b.title) : b.updated - a.updated),
          )
      : []
  const children =
    route.kind === 'list' && route.view.startsWith('book:')
      ? notebooks.filter((book) => book.parentId === route.view.slice(5))
      : []
  const currentBook =
    route.kind === 'list' && route.view.startsWith('book:')
      ? notebooks.find((b) => b.id === route.view.slice(5))
      : undefined
  const overlayNote =
    overlay && 'id' in overlay && overlay.kind !== 'filter-actions' && !isProjectSheet(overlay)
      ? notes.find((n) => n.id === overlay.id)
      : undefined
  const overlayBook =
    overlay?.kind === 'book-actions' ? notebooks.find((b) => b.id === overlay.id) : undefined
  const count = (view: View) =>
    (appearance.sidebarCounts && notes.filter((n) => matchesView(n, view)).length) || ''
  const bookRow = (book: Notebook, browsing: boolean, depth = 0): ReactNode => (
    <div key={book.id}>
      <div
        className={`mobile-book-row ${route.kind === 'list' && route.view === `book:${book.id}` ? 'selected' : ''}`}
        style={{ paddingInlineStart: depth * 16 }}
      >
        <button
          className="mobile-book-label"
          aria-current={
            route.kind === 'list' && route.view === `book:${book.id}` ? 'page' : undefined
          }
          onClick={() => navigate(`book:${book.id}`, !browsing)}
        >
          <NotebookIconGlyph icon={book.icon} color={book.color} />
          <span>{book.name}</span>
          <small className="count">{count(`book:${book.id}`)}</small>
        </button>
        {browsing && notebooks.some((b) => b.parentId === book.id) && (
          <button
            className="icon-btn"
            aria-label={`${collapsed.has(book.id) ? 'Expand' : 'Collapse'} ${book.name}`}
            aria-expanded={!collapsed.has(book.id)}
            onClick={() =>
              setCollapsed((old) => {
                const next = new Set(old)
                next.has(book.id) ? next.delete(book.id) : next.add(book.id)
                return next
              })
            }
          >
            <ChevronRight size={20} aria-hidden="true" />
          </button>
        )}
        <button
          className="icon-btn"
          aria-label={`Actions for ${book.name}`}
          onClick={() => setOverlay({ kind: 'book-actions', id: book.id })}
        >
          <MoreHorizontal size={20} />
        </button>
      </div>
      {browsing &&
        !collapsed.has(book.id) &&
        notebooks.filter((b) => b.parentId === book.id).map((b) => bookRow(b, true, depth + 1))}
    </div>
  )
  const projectRow = (project: Project) => {
    const own = projectData.tasks.filter((t) => t.deletedAt === null && t.projectId === project.id)
    const state = health(project, own)
    const selected = route.kind === 'project' && route.id === project.id
    return (
      <button
        key={project.id}
        className={selected ? 'selected' : ''}
        aria-current={selected ? 'page' : undefined}
        onClick={() => openProjects(project.id)}
      >
        <ProjectRing project={project} ratio={progress(own).ratio} />
        <span>{project.name}</span>
        {state && state !== 'on_track' && <i className={`health-dot is-${state}`} aria-hidden />}
      </button>
    )
  }
  const inboxOpen = route.kind === 'project' && route.id === 'inbox'
  const noteTags = [...new Set(notes.filter((n) => !n.trashed).flatMap((n) => n.tags))].sort()
  /** Open a longer group as a page inside the browse menu. */
  const browseRow = (page: BrowsePage, icon: ReactNode, total = 0) => (
    <button
      onClick={() => {
        if (overlay?.kind === 'browse') setOverlay({ ...overlay, page })
      }}
    >
      {icon}
      <span>{browseTitles[page]}</span>
      {appearance.sidebarCounts && total > 0 && <small className="count">{total}</small>}
    </button>
  )
  const viewRow = (view: View, label: string, showCount = true) => {
    const Icon = viewIcons[view]
    const selected = route.kind === 'list' && route.view === view
    return (
      <button
        key={view}
        className={selected ? 'selected' : ''}
        aria-current={selected ? 'page' : undefined}
        onClick={() => navigate(view)}
      >
        <Icon aria-hidden="true" />
        <span>{label}</span>
        {showCount && <small className="count">{count(view)}</small>}
      </button>
    )
  }
  const noteMutation = (n: Note, patch: Partial<Note>) =>
    void perform(async () => {
      actions.update(n.id, patch)
      await library.flush()
    })
  const noteLinks = {
    notes: () =>
      notes.map((n) => ({
        ...n,
        notebook: notebooks
          .filter((b) => n.notebookIds.includes(b.id))
          .map((b) => b.name)
          .join(', '),
      })),
    create: (name: string) => {
      const existing = notes.find(
        (n) => !n.trashed && n.title.trim().toLocaleLowerCase() === name.trim().toLocaleLowerCase(),
      )
      const created = existing ?? actions.create('all', active?.notebookIds[0], name.trim())
      return created ? { ...created, notebook: '' } : undefined
    },
    open: (id: string) => {
      const target = notes.find((n) => n.id === id)
      if (!target || target.trashed) {
        setError('This linked note is unavailable or in Trash.')
        return
      }
      openNote(id)
    },
    openTask,
  }
  // A failed task save has already reloaded the stored state, so it only needs dismissing.
  const projectFailure = projectData.saveError || projectData.error || habitData.saveError || habitData.error
  const saveFailure = (error || state.error || state.syncError || projectFailure) && (
    <div className="mobile-error" role="alert">
      <span>{error || state.error || state.syncError || projectFailure}</span>
      <button
        className="btn btn-sm"
        onClick={() =>
          void perform(async () => {
            if (error || state.error) await library.flush()
            else if (state.syncError) await library.sync()
            else if (projectData.saveError) projectStore.clearSaveError()
            else if (habitData.saveError) habitStore.clearSaveError()
            else if (habitData.error) await habitStore.open()
            else await projectStore.open()
          }, false)
        }
      >
        {!error && !state.error && !state.syncError && (projectData.saveError || habitData.saveError) ? 'Dismiss' : 'Retry'}
      </button>
    </div>
  )
  if (!state.ready)
    return (
      <main className="startup">
        <h2>{state.startupError ? 'Couldn’t open your library' : 'Opening your library…'}</h2>
        {state.startupError && (
          <>
            <p role="alert">{state.startupError}</p>
            <button className="btn" onClick={() => void state.retryOpen()}>
              Retry
            </button>
          </>
        )}
      </main>
    )
  return (
    <ShortcutContext.Provider value={appearance.shortcuts ?? {}}>
      <div
        className="mobile-app"
        ref={root}
        onPointerDownCapture={popup.capture}
        onClickCapture={popup.capture}
        onContextMenuCapture={popup.capture}
        style={variables}
        data-checkbox-side={appearance.mobileCheckboxSide}
        data-tabs={showTabs || undefined}
        data-root-page={routes.length === 1 || undefined}
        data-writing={writing || undefined}
      >
        <input
          ref={pdfInput}
          type="file"
          accept="application/pdf,.pdf"
          hidden
          onChange={(event) => {
            const file = event.target.files?.[0]
            event.target.value = ''
            if (file) void importPdf(file)
          }}
        />
        {route.kind === 'calendar' ? (
          // The calendar fills its own bar.
          <header key="calendar" className="mobile-header" ref={setCalendarHeader} />
        ) : (
          <header className={`mobile-header${route.kind === 'note' ? ' mobile-note-header' : ''}`}>
            {routes.length > 1 && (
              <button className="icon-btn" aria-label="Back" onClick={arrowBack}>
                <ArrowLeft />
              </button>
            )}
            {route.kind === 'task' && (
              <span className="mobile-header-context">
                {routeTask && routeTask.deletedAt === null && (
                  <button
                    aria-description="Move to another project"
                    disabled={blocked}
                    onClick={() => setOverlay({ kind: 'task-project', id: routeTask.id })}
                  >
                    <span className="truncate">
                      {projectName(routeTask.projectId, projectData.projects)}
                    </span>
                    <ChevronDown aria-hidden="true" />
                  </button>
                )}
              </span>
            )}
            {route.kind !== 'note' && route.kind !== 'task' && (
              <h1>
                {headingNotebook && (
                  <NotebookIconGlyph
                    className="mobile-heading-icon"
                    icon={headingNotebook.icon}
                    color={headingNotebook.color}
                    size={18}
                    aria-hidden={true}
                  />
                )}
                {browseTab ? (
                  <button
                    className="mobile-title-button"
                    aria-haspopup="dialog"
                    aria-description="Choose what to show"
                    aria-expanded={overlay?.kind === 'browse'}
                    onClick={() => setOverlay({ kind: 'browse', tab: browseTab })}
                  >
                    <span className="mobile-heading-title">{title || 'Stash'}</span>
                    <ChevronDown aria-hidden="true" />
                  </button>
                ) : (
                  <span className="mobile-heading-title">{title || 'Stash'}</span>
                )}
              </h1>
            )}
            {route.kind === 'list' && (
              <button
                className="icon-btn"
                aria-label="Search notes"
                aria-pressed={searchOpen || !!route.query}
                onClick={() => setSearchOpen((v) => !v)}
              >
                <Search />
              </button>
            )}
            {route.kind === 'habits' && (
              <button
                className="icon-btn"
                aria-label="Activity"
                onClick={() => push({ kind: 'activity' })}
              >
                <Activity aria-hidden="true" />
              </button>
            )}
            {route.kind === 'habit' && (
              <button
                className="icon-btn"
                aria-label="Edit habit"
                disabled={blocked}
                onClick={() => setHabitDialog({ habit: habitData.habits.find((h) => h.id === route.id) })}
              >
                <Pencil aria-hidden="true" />
              </button>
            )}
            {route.kind === 'project' && (
              <button
                className="icon-btn"
                aria-label={taskLayout === 'list' ? 'Show board' : 'Show list'}
                onClick={() => setTaskLayout(taskLayout === 'list' ? 'board' : 'list')}
              >
                {taskLayout === 'list' ? <Columns2 aria-hidden="true" /> : <List aria-hidden="true" />}
              </button>
            )}
            {route.kind === 'project' && route.id !== 'inbox' && (
              <button
                className="icon-btn"
                aria-label="Project actions"
                disabled={blocked}
                onClick={() => setOverlay({ kind: 'project-actions', id: route.id })}
              >
                <MoreHorizontal aria-hidden="true" />
              </button>
            )}
            {route.kind === 'tasks' && isFilterView(route.view) && (
              <button
                className="icon-btn"
                aria-label="Filter actions"
                disabled={blocked || !filterOf(appearance.taskFilters, route.view)}
                onClick={() => setOverlay({ kind: 'filter-actions', id: route.view.slice('filter:'.length) })}
              >
                <MoreHorizontal aria-hidden="true" />
              </button>
            )}
            {route.kind === 'task' && (
              <button
                className="icon-btn"
                aria-label="Task actions"
                disabled={blocked || !routeTask || routeTask.deletedAt !== null}
                onClick={() => setOverlay({ kind: 'task-actions', id: route.id })}
              >
                <MoreHorizontal aria-hidden="true" />
              </button>
            )}
            {(route.kind === 'list' || route.kind === 'note') && (
              <button
                className="icon-btn"
                aria-label={route.kind === 'note' ? 'Note actions' : 'Page actions'}
                disabled={blocked}
                onClick={() =>
                  setOverlay(
                    route.kind === 'note'
                      ? { kind: 'note-actions', id: route.id }
                      : { kind: 'list-actions' },
                  )
                }
              >
                {route.kind === 'note' ? <MoreVertical /> : <MoreHorizontal />}
              </button>
            )}
          </header>
        )}
        {!overlay && saveFailure}
        {route.kind === 'list' && (
          <>
            {(searchOpen || route.query) && (
              <label className="field-shell mobile-search">
                <Search aria-hidden="true" />
                <input
                  autoFocus
                  aria-label="Search notes"
                  placeholder="Search notes…"
                  value={route.query}
                  onChange={(e) =>
                    dispatch({
                      type: 'replace',
                      route: { ...route, query: e.target.value, scroll: 0 },
                    })
                  }
                />
                <button
                  type="button"
                  className="icon-btn"
                  aria-label="Close search"
                  onClick={() => {
                    dispatch({ type: 'replace', route: { ...route, query: '' } })
                    setSearchOpen(false)
                  }}
                >
                  <X aria-hidden="true" />
                </button>
              </label>
            )}
            <MobileCollection
              key={routeKey}
              className="mobile-list"
              scrollRef={scroll}
              compose={route.query ? null : compose}
              empty={!listNotes.length && {
                kind: route.query ? 'search' : route.view === 'trash' ? 'trash' : 'notes',
                title: route.query
                  ? 'No matching notes'
                  : route.view === 'trash'
                    ? 'Trash is empty'
                    : route.view === 'all'
                      ? 'Your first note'
                      : 'No notes here',
                help: route.query
                  ? 'Try a different word or phrase.'
                  : route.view === 'all'
                    ? 'Write down an idea, a list, or something to remember.'
                    : undefined,
              }}
            >
              {children.length > 0 && (
                <section aria-label="Sub-notebooks" className="mobile-subnotebooks">
                  {children.map((b) => bookRow(b, false))}
                </section>
              )}
              <section aria-label="Notes">
                <VirtualNoteRows
                  items={listNotes}
                  scrollRef={scroll}
                  initialOffset={route.scroll}
                  retainedIds={[overlay?.kind === 'note-actions' ? overlay.id : undefined]}
                  // Row heights from mobile.css; the notebook context shares the title line.
                  estimatedSize={noteListMode === 'preview' ? 68 : 52}
                  geometryKey={`${noteListMode}:${route.view}`}
                  renderRow={(n) => {
                    const context =
                      route.view === 'all' ? noteNotebookContext(n, notebooks) : undefined
                    const preview = noteListMode === 'preview' ? notePreview(n.text) : undefined
                    return (
                      <div
                        className="mobile-note-row"
                        key={n.id}
                        data-note-id={n.id}
                        data-motion-key={n.id}
                        // Long-press on Android; also the context-menu key and right click.
                        onContextMenu={(e) => {
                          e.preventDefault()
                          setOverlay({ kind: 'note-actions', id: n.id })
                        }}
                      >
                        <AppTooltip label={context?.description}>
                          <button
                            className="mobile-note-label"
                            aria-label={n.title || 'Untitled note'}
                            aria-description={
                              [preview, context?.description].filter(Boolean).join('. ') ||
                              undefined
                            }
                            onClick={() => openNote(n.id)}
                          >
                            <span className="mobile-note-copy">
                              <span className="mobile-note-line">
                                <span className="mobile-note-title">
                                  {n.pinned && <Pin aria-hidden="true" />}
                                  <span>{n.title || 'Untitled note'}</span>
                                </span>
                                {context && (
                                  <span className="mobile-note-book">
                                    {context.icon ? (
                                      <>
                                        <NotebookIconGlyph
                                          icon={context.icon}
                                          color={context.color}
                                          size={14}
                                          aria-hidden={true}
                                        />
                                        <NoteListNotebook context={context} />
                                      </>
                                    ) : (
                                      <Book aria-hidden="true" />
                                    )}
                                  </span>
                                )}
                              </span>
                              {preview && <span className="note-list-preview">{preview}</span>}
                            </span>
                          </button>
                        </AppTooltip>
                        {/* Long-press has no screen reader or Tab route; this appears on focus. */}
                        <button
                          className="icon-btn mobile-note-actions"
                          aria-label={`Actions for ${n.title || 'Untitled note'}`}
                          onClick={() => setOverlay({ kind: 'note-actions', id: n.id })}
                        >
                          <MoreHorizontal aria-hidden="true" />
                        </button>
                      </div>
                    )
                  }}
                />
              </section>
              {state.preview && <p className="mobile-preview">Browser preview · session only</p>}
            </MobileCollection>
          </>
        )}
        {route.kind === 'note' && (
          <>
            <div id="note-find-slot" />
            {active ? (
              <>
                <div className="note-scroll mobile-note-scroll" ref={scroll} key={active.id}>
                  {active.trashed && (
                    <div className="pane-banner">
                      <span>This note is in Trash.</span>
                      <button
                        className="btn btn-sm"
                        onClick={() => noteMutation(active, { trashed: false })}
                      >
                        Restore note
                      </button>
                    </div>
                  )}
                  <article className="note-article">
                    <div className="note-title-wrap">
                      <div className="note-title-highlights" aria-hidden="true" />
                      <textarea
                        rows={1}
                        ref={titleInput}
                        className="note-title"
                        aria-label="Note title"
                        placeholder="Untitled note"
                        spellCheck={appearance.spellcheck}
                        value={active.title}
                        disabled={blocked || active.trashed}
                        enterKeyHint="next"
                        onChange={(e) =>
                          actions.update(active.id, { title: e.target.value.replace(/\n/g, ' ') })
                        }
                        onKeyDown={(e) => {
                          if (
                            ['Enter', 'ArrowDown'].includes(e.key) &&
                            !e.nativeEvent.isComposing
                          ) {
                            e.preventDefault()
                            getEditor(active.id, active.content).commands.focus('start')
                          }
                        }}
                      />
                    </div>
                    <NoteEditor
                      note={active}
                      readOnly={blocked || active.trashed}
                      appearance={appearance}
                      onAppearance={state.setAppearance}
                      cursorSettings={appearance}
                      noteLinks={noteLinks}
                      onOpenTag={(tag) => navigate(`tag:${tag}`, true)}
                      onChange={(content, text) =>
                        actions.update(active.id, { content, text, hasTasks: undefined })
                      }
                    />
                  </article>
                </div>
                <NoteTools
                  note={active}
                  contentsOpen={contentsOpen}
                  findOpen={findOpen}
                  onFindOpenChange={setFindOpen}
                  disabled={blocked}
                  readOnly={!!active.trashed}
                  contentsMode="overlay"
                  onContentsOpenChange={setContentsOpen}
                />
              </>
            ) : (
              <div className="mobile-empty">
                <p>
                  {note
                    ? state.noteErrors[note.id] || 'Opening note…'
                    : 'This note is no longer available.'}
                </p>
                {note && state.noteErrors[note.id] && (
                  <button className="btn" onClick={() => void library.load(note.id)}>
                    Retry
                  </button>
                )}
              </div>
            )}
          </>
        )}
        {route.kind === 'settings' && (
          <MobileSettings
            value={appearance}
            onChange={state.setAppearance}
            syncSettings={<SyncConnection state={state} />}
            onSync={sync}
            syncDisabled={blocked || state.preview}
            category={route.category}
            onCategory={(category) => push({ kind: 'settings', category })}
          />
        )}
        {route.kind === 'reminders' && <RecentReminders onOpen={openTask} />}
        {route.kind === 'habits' && (
          <MobileHabitList
            compose={compose}
            habits={habitData.habits}
            checkins={habitData.checkins}
            disabled={blocked}
            scrollRef={scroll}
            onOpen={(id) => push({ kind: 'habit', id, scroll: 0 })}
          />
        )}
        {route.kind === 'activity' && (
          <MobileActivity
            ready={state.ready}
            tasks={projectData.tasks}
            habits={habitData.habits}
            checkins={habitData.checkins}
          />
        )}
        {route.kind === 'habit' &&
          (() => {
            const habit = habitData.habits.find((h) => h.id === route.id && h.deletedAt === null)
            return habit ? (
              <MobileHabitPage
                key={habit.id}
                habit={habit}
                checkins={habitData.checkins}
                disabled={blocked}
                notify={setProjectNotice}
                onDeleted={back}
              />
            ) : (
              <p className="mobile-empty">This habit was deleted.</p>
            )
          })()}
        {route.kind === 'calendar' && (
          <TaskCalendar
            tasks={projectData.tasks}
            projects={projectData.projects}
            disabled={blocked}
            selectedId={null}
            onSelect={(id) => { if (id) openTask(id) }}
            notify={setProjectNotice}
            mobile
            mobileHeader={calendarHeader}
            monthDetail={{
              expanded: !!route.monthDetail,
              list: scroll,
              compose,
              onExpand: (monthDetail) =>
                dispatch({ type: 'replace', route: { kind: 'calendar', monthDetail, scroll: 0 } }),
            }}
          />
        )}
        {route.kind === 'tasks' && (
          <TaskRowsMotion.Provider value={animateRows}>
            <TaskDateList
              compose={compose}
              key={routeKey}
              view={route.view}
              projects={projectData.projects}
              tasks={projectData.tasks}
              appearance={appearance}
              disabled={blocked}
              scrollRef={scroll}
              onOpenTask={openTask}
              onSheet={setOverlay}
            />
          </TaskRowsMotion.Provider>
        )}
        {route.kind === 'pdf' &&
          (routePdf ? (
            <div className="mobile-pdf">
              <Suspense fallback={<p role="status" className="pane-message">Loading PDF viewer…</p>}>
                <PdfReader
                  key={routePdf.id}
                  source={pdfStore.source(routePdf)}
                  reading={routePdf.reading}
                  target={route.target}
                  onReading={(reading) => pdfStore.reading(routePdf.id, reading)}
                  registerCapture={pdfStore.capture}
                  contentsWidth={state.workspace?.contentsWidth}
                  onContentsWidth={library.setContentsWidth}
                  disabled={blocked}
                  notesAction={
                    <PdfToolbarButton
                      className="icon-btn"
                      aria-label="Notes for this PDF"
                      title="Notes for this PDF"
                      disabled={blocked}
                      onClick={() => void openPdfNotes(routePdf.id)}
                    >
                      <FileText />
                    </PdfToolbarButton>
                  }
                />
              </Suspense>
            </div>
          ) : (
            <div className="mobile-empty">
              <p>This PDF is no longer available.</p>
            </div>
          ))}
        {route.kind === 'projects' && (
          <ProjectList
            compose={compose}
            key={routeKey}
            projects={projectData.projects}
            tasks={projectData.tasks}
            ready={projectData.ready}
            showCounts={appearance.sidebarCounts}
            layout={projectsLayout}
            scrollRef={scroll}
            onLayout={setProjectsLayout}
            onOpen={(id) => push(projectRoute(id))}
          />
        )}
        {route.kind === 'project' && (
          <TaskRowsMotion.Provider value={taskLayout === 'list' ? animateRows : null}>
            <ProjectPage
              compose={compose}
              key={routeKey}
              id={route.id}
              projects={projectData.projects}
              tasks={projectData.tasks}
              ready={projectData.ready}
              disabled={blocked}
              collapsed={route.collapsed}
              layout={taskLayout}
              scrollRef={scroll}
              onCollapsed={(collapsed) =>
                dispatch({
                  type: 'replace',
                  route: { ...route, collapsed, scroll: scroll.current?.scrollTop ?? route.scroll },
                })
              }
              onOpenTask={openTask}
              onSheet={setOverlay}
            />
          </TaskRowsMotion.Provider>
        )}
        {route.kind === 'task' && (
          <TaskPage
            key={routeKey}
            id={route.id}
            projects={projectData.projects}
            tasks={projectData.tasks}
            notes={notes}
            ready={projectData.ready}
            disabled={blocked}
            scrollRef={scroll}
            onOpenNote={openNote}
            onSheet={setOverlay}
          />
        )}
        {route.kind === 'calendar' && !route.monthDetail && compose}
        {showTabs && (
          <nav
            className="mobile-tabs"
            aria-label="Main"
            style={{ '--active-tab': tabIndex } as CSSProperties}
          >
            {tabs.map(({ id, label, Icon }) => (
              <button
                key={id}
                aria-current={navigation.tab === id ? 'page' : undefined}
                onClick={() => selectTab(id)}
              >
                <Icon aria-hidden="true" filled={navigation.tab === id} />
                {label}
              </button>
            ))}
          </nav>
        )}
        {projectNotice && (
          <div className="notices" ref={notice}>
            <div className="notice" role="status" aria-live="polite">
              <span>
                {projectNotice.message}
                {projectNotice.emphasis && (
                  <>
                    {' '}
                    <span className="notice-emphasis">{projectNotice.emphasis}</span>
                  </>
                )}
              </span>
              {projectNotice.undo && (
                <button
                  className="btn btn-sm"
                  disabled={blocked}
                  onClick={() => {
                    projectNotice.undo?.()
                    setProjectNotice(null)
                  }}
                >
                  Undo
                </button>
              )}
              <button
                className="icon-btn"
                aria-label="Dismiss notice"
                onClick={() => setProjectNotice(null)}
              >
                <X aria-hidden="true" />
              </button>
            </div>
          </div>
        )}
        {overlay && (
          <OverlayPanel
            anchor={popup.anchor}
            title={
              isProjectSheet(overlay)
                ? projectSheetTitle(
                    overlay,
                    projectData.projects.find((p) => p.id === overlay.id),
                    projectData.tasks.find((t) => t.id === overlay.id),
                  )
                : overlay.kind === 'browse'
                  ? overlay.page
                    ? browseTitles[overlay.page]
                    : overlay.tab === 'notes'
                      ? 'Notes'
                      : 'Tasks'
                : overlay.kind === 'add-task'
                  ? 'Add task'
                : overlay.kind === 'filter-actions'
                  ? (appearance.taskFilters.find((f) => f.id === overlay.id)?.name ?? 'Filter')
                : overlay.kind === 'organization'
                  ? 'Notebooks'
                  : overlay.kind === 'status'
                    ? 'Status'
                  : overlay.kind === 'information'
                    ? 'Note information'
                    : overlay.kind === 'book-actions'
                      ? (overlayBook?.name ?? 'Notebook')
                      : overlay.kind === 'list-actions'
                        ? title
                        : overlayNote?.title || 'Untitled note'
            }
            close={() => setOverlay(null)}
            done={overlay.kind === 'task-when'}
            onBack={
              (overlay.kind === 'task-when' && overlay.inner) ||
              (overlay.kind === 'browse' && overlay.page)
                ? overlayBack
                : undefined
            }
            backLabel={overlay.kind === 'browse' ? 'Back to lists' : 'Back to date and time'}
          >
            {saveFailure}
            {overlay.kind === 'browse' ? (
              <div className="mobile-browse">
                {!overlay.page && overlay.tab === 'notes' && (
                <>
                  <nav aria-label="Notes navigation">
                    {Object.entries(viewNames)
                      .filter(([key]) => key !== 'trash')
                      .map(([key, label]) => viewRow(key as View, label))}
                  </nav>
                  <div className="mobile-section-label">
                    <span>Notebooks</span>
                    <button
                      className="icon-btn"
                      aria-label="New notebook"
                      onClick={() => {
                        setOverlay(null)
                        setBookDialog({})
                      }}
                    >
                      <BookPlus aria-hidden="true" />
                    </button>
                  </div>
                  <nav aria-label="Notebooks">
                    {notebooks.filter((b) => !b.parentId).map((b) => bookRow(b, true))}
                  </nav>
                  <div className="mobile-section-label">More</div>
                  <nav aria-label="More">
                    {browseRow('status', <CircleCheck aria-hidden="true" />)}
                    {browseRow('tags', <Hash aria-hidden="true" />)}
                    {browseRow('pdfs', <FileText aria-hidden="true" />, pdfs.documents.length)}
                    {viewRow('trash', viewNames.trash, false)}
                  </nav>
                </>
                )}
                {!overlay.page && overlay.tab === 'tasks' && (
                <>
                  <nav aria-label="Task lists">
                    {taskViewRow('today', <Calendar aria-hidden="true" />)}
                    {taskViewRow('next7', <CalendarClock aria-hidden="true" />)}
                    <button
                      className={inboxOpen ? 'selected' : ''}
                      aria-current={inboxOpen ? 'page' : undefined}
                      onClick={() => openTaskList('inbox')}
                    >
                      <Inbox aria-hidden="true" />
                      <span>Inbox</span>
                      <small className="count">
                        {(appearance.sidebarCounts && openCount(projectData.tasks, null)) || ''}
                      </small>
                    </button>
                  </nav>
                  <div className="mobile-section-label">
                    <span>Projects</span>
                    <button
                      className="icon-btn"
                      aria-label="New project"
                      onClick={() => {
                        setOverlay(null)
                        setProjectDialog({})
                      }}
                    >
                      <Plus aria-hidden="true" />
                    </button>
                  </div>
                  <nav aria-label="Projects">
                    {projectData.projects
                      .filter((p) => p.deletedAt === null && isOpenProject(p))
                      .sort(bySort)
                      .map(projectRow)}
                    <button onClick={() => openProjects()}>
                      <ListChecks aria-hidden="true" />
                      <span>All projects</span>
                    </button>
                  </nav>
                  <div className="mobile-section-label">More</div>
                  <nav aria-label="More">
                    {browseRow('tags', <Hash aria-hidden="true" />)}
                    {browseRow('filters', <ListFilter aria-hidden="true" />)}
                    {taskViewRow('summary', <FileText aria-hidden="true" />)}
                    <button onClick={() => push({ kind: 'reminders' })}>
                      <Bell aria-hidden="true" />
                      <span>Reminders</span>
                      {recentUnread > 0 && (
                        <span
                          className="mobile-reminder-dot"
                          role="img"
                          aria-label={`${recentUnread} new`}
                        />
                      )}
                    </button>
                    {taskViewRow('completed', <CircleCheck aria-hidden="true" />)}
                    {taskViewRow('trash', <Trash2 aria-hidden="true" />)}
                  </nav>
                </>
                )}
                {overlay.page === 'status' && (
                  <nav aria-label="Status">
                    {noteStatuses.map(({ id, label }) => viewRow(`status:${id}`, label))}
                  </nav>
                )}
                {overlay.page === 'pdfs' && (
                <>
                  <button
                    className="mobile-browse-new"
                    disabled={blocked || pdfImporting || !pdfs.ready}
                    onClick={() => {
                      if (isTauri()) void importPdf()
                      else pdfInput.current?.click()
                    }}
                  >
                    <Plus aria-hidden="true" />
                    Open PDF
                  </button>
                  <nav aria-label="PDFs">
                    {pdfs.documents.map((doc) => (
                      <button
                        key={doc.id}
                        className={route.kind === 'pdf' && route.id === doc.id ? 'selected' : ''}
                        aria-current={route.kind === 'pdf' && route.id === doc.id ? 'page' : undefined}
                        disabled={doc.unavailable}
                        onClick={() => {
                          setOverlay(null)
                          push({ kind: 'pdf', id: doc.id })
                        }}
                      >
                        <FileText aria-hidden="true" />
                        <span>{doc.name}</span>
                      </button>
                    ))}
                  </nav>
                </>
                )}
                {overlay.page === 'tags' &&
                  overlay.tab === 'notes' &&
                  (noteTags.length ? (
                  <nav aria-label="Tags">
                    {noteTags.map((tag) => (
                        <button
                          key={tag}
                          className={
                            route.kind === 'list' && route.view === `tag:${tag}` ? 'selected' : ''
                          }
                          aria-current={
                            route.kind === 'list' && route.view === `tag:${tag}`
                              ? 'page'
                              : undefined
                          }
                          onClick={() => navigate(`tag:${tag}`)}
                        >
                          <span className="mobile-tag-icon" aria-hidden="true">
                            #
                          </span>
                          <span>{tag}</span>
                        </button>
                      ))}
                  </nav>
                  ) : (
                    <p className="mobile-browse-hint">No tags yet. Type # in a note to add one.</p>
                  ))}
                {overlay.page === 'tags' &&
                  overlay.tab === 'tasks' &&
                  (taskTags(projectData.tasks).length ? (
                    <nav aria-label="Task tags">
                      {taskTags(projectData.tasks).map((tag) =>
                        taskViewRow(
                          `tag:${tag}`,
                          <span className="mobile-tag-icon" aria-hidden="true">
                            #
                          </span>,
                          tag,
                        ),
                      )}
                    </nav>
                  ) : (
                    <p className="mobile-browse-hint">No tags yet. Type # in a new task to add one.</p>
                  ))}
                {overlay.page === 'filters' && (
                <>
                  <button
                    className="mobile-browse-new"
                    disabled={blocked || !canAddFilter}
                    onClick={() => {
                      setOverlay(null)
                      setFilterDialog({})
                    }}
                  >
                    <Plus aria-hidden="true" />
                    New filter
                  </button>
                  <nav aria-label="Filters">
                    {appearance.taskFilters.map(filterRow)}
                    {!appearance.taskFilters.length && (
                      <p className="mobile-browse-hint">
                        Save tasks that match a project, tag, priority or date.
                      </p>
                    )}
                  </nav>
                </>
                )}
                {!overlay.page && (
                <footer className="mobile-browse-footer">
                  <button disabled={blocked || state.preview} onClick={sync}>
                    <RefreshCw aria-hidden="true" />
                    <span>Sync</span>
                  </button>
                  <button onClick={() => openSettings()}>
                    <Settings2 aria-hidden="true" />
                    <span>Settings</span>
                  </button>
                  {state.syncStatus?.lastSuccess && (
                    <small>Last sync: {formatSyncTime(state.syncStatus.lastSuccess)}</small>
                  )}
                </footer>
                )}
              </div>
            ) : overlay.kind === 'add-task' ? (
              <AddTaskSheet
                keyboardOpen={isTauri() && platform.platform === 'android' ? keyboardOpen : undefined}
                defaults={overlay.defaults}
                onCreated={() => setOverlay((current) => (current === overlay ? null : current))}
                disabled={blocked}
                appearance={appearance}
                onAppearance={state.setAppearance}
              />
            ) : (
              <div className="mobile-sheet-actions">
                {isProjectSheet(overlay) && (
                  <ProjectSheetBody
                    sheet={overlay}
                    projects={projectData.projects}
                    tasks={projectData.tasks}
                    notebooks={notebooks}
                    disabled={blocked}
                    notify={setProjectNotice}
                    onSheet={setOverlay}
                    onClose={() => setOverlay(null)}
                    onEditProject={(project) => {
                      setOverlay(null)
                      setProjectDialog({ project })
                    }}
                    onDeleteProject={(project) => {
                      setOverlay(null)
                      setProjectToDelete(project)
                    }}
                    onOpenNotebook={(id) => navigate(`book:${id}`, true)}
                    onCopyTaskLink={copyTaskLink}
                    onDeletedTask={(id) => {
                      if (route.kind === 'task' && route.id === id) dispatch({ type: 'back' })
                    }}
                  />
                )}
                {overlay.kind === 'filter-actions' && (
                  <FilterActionsMenu
                    filter={appearance.taskFilters.find((f) => f.id === overlay.id)}
                    disabled={blocked}
                    canDuplicate={canAddFilter}
                    onEdit={(filter) => {
                      setOverlay(null)
                      setFilterDialog({ filter })
                    }}
                    onDuplicate={duplicateFilter}
                    onDelete={removeFilter}
                  />
                )}
                {overlay.kind === 'list-actions' && (
                  <>
                    <button
                      onClick={() => {
                        if (route.kind === 'list')
                          dispatch({
                            type: 'replace',
                            route: { ...route, sortTitle: !route.sortTitle },
                          })
                        setOverlay(null)
                      }}
                    >
                      <ArrowDownWideNarrow aria-hidden="true" />
                      Sort by {route.kind === 'list' && route.sortTitle ? 'last updated' : 'title'}
                    </button>
                    <fieldset className="mobile-list-modes" disabled={blocked || state.quitting}>
                      <legend>Note list view</legend>
                      {(Object.keys(noteListModes) as NoteListMode[]).map((mode) => (
                        <label key={mode}>
                          <input
                            className="checkbox"
                            type="radio"
                            name="note-list-mode"
                            value={mode}
                            checked={noteListMode === mode}
                            onChange={() => changeListMode(mode)}
                          />
                          {noteListModes[mode]}
                        </label>
                      ))}
                    </fieldset>
                    <button
                      onClick={() => {
                        setOverlay(null)
                        setBookDialog(currentBook ? { parent: currentBook } : {})
                      }}
                    >
                      {currentBook ? (
                        <FolderPlus aria-hidden="true" />
                      ) : (
                        <BookPlus aria-hidden="true" />
                      )}
                      {currentBook ? 'New sub-notebook' : 'New notebook'}
                    </button>
                    {currentBook && (
                      <button
                        onClick={() => setOverlay({ kind: 'book-actions', id: currentBook.id })}
                      >
                        <MoreHorizontal aria-hidden="true" />
                        Notebook actions
                      </button>
                    )}
                    <button onClick={() => openSettings()}>
                      <Settings2 aria-hidden="true" />
                      Settings
                    </button>
                  </>
                )}
                {overlayBook && (
                  <>
                    <button onClick={() => newNote(overlayBook.id)}>
                      <FilePlus2 aria-hidden="true" />
                      New note
                    </button>
                    <button
                      onClick={() => {
                        setBookDialog({ notebook: overlayBook })
                        setOverlay(null)
                      }}
                    >
                      <PenLine aria-hidden="true" />
                      Edit notebook
                    </button>
                    <button
                      onClick={() => {
                        setBookDialog({ parent: overlayBook })
                        setOverlay(null)
                      }}
                    >
                      <FolderPlus aria-hidden="true" />
                      New sub-notebook
                    </button>
                    <button
                      className="danger"
                      onClick={() => {
                        setDeleteBook(overlayBook)
                        setOverlay(null)
                      }}
                    >
                      <Trash2 aria-hidden="true" />
                      Delete notebook
                    </button>
                  </>
                )}
                {overlayNote &&
                  overlay.kind === 'note-actions' &&
                  (overlayNote.trashed ? (
                    <button onClick={() => noteMutation(overlayNote, { trashed: false })}>
                      <ArchiveRestore aria-hidden="true" />
                      Restore note
                    </button>
                  ) : (
                    <>
                      <div className="mobile-sheet-tiles">
                        <button
                          aria-label={overlayNote.pinned ? 'Unpin' : 'Pin to top'}
                          onClick={() => noteMutation(overlayNote, { pinned: !overlayNote.pinned })}
                        >
                          {overlayNote.pinned ? (
                            <PinOff aria-hidden="true" />
                          ) : (
                            <Pin aria-hidden="true" />
                          )}
                          {overlayNote.pinned ? 'Unpin' : 'Pin'}
                        </button>
                        <button
                          aria-label={
                            overlayNote.quickAccess
                              ? 'Remove from Quick Access'
                              : 'Add to Quick Access'
                          }
                          onClick={() =>
                            noteMutation(overlayNote, { quickAccess: !overlayNote.quickAccess })
                          }
                        >
                          {overlayNote.quickAccess ? (
                            <StarOff aria-hidden="true" />
                          ) : (
                            <Star aria-hidden="true" />
                          )}
                          Quick Access
                        </button>
                        <button
                          onClick={() =>
                            void perform(async () => {
                              const id = await actions.duplicate(overlayNote.id)
                              if (id) {
                                capture()
                                dispatch({ type: 'push', route: { kind: 'note', id, scroll: 0 } })
                              }
                            })
                          }
                        >
                          <Copy aria-hidden="true" />
                          Duplicate
                        </button>
                        <button
                          aria-label="Copy link to note"
                          onClick={() =>
                            void perform(async () => {
                              const text = `upnote2://note/${overlayNote.id}`
                              if (isTauri()) await writeText(text)
                              else await navigator.clipboard.writeText(text)
                            })
                          }
                        >
                          <Link aria-hidden="true" />
                          Copy link
                        </button>
                      </div>
                      <button
                        aria-label="Notebooks"
                        aria-description={noteNotebookContext(overlayNote, notebooks).description}
                        onClick={() => setOverlay({ kind: 'organization', id: overlayNote.id })}
                      >
                        <BookOpen aria-hidden="true" />
                        Notebooks
                        <span className="mobile-sheet-value">
                          <NoteListNotebook context={noteNotebookContext(overlayNote, notebooks)} />
                        </span>
                      </button>
                      <button
                        aria-label="Status"
                        onClick={() => setOverlay({ kind: 'status', id: overlayNote.id })}
                      >
                        <NoteStatusGlyph status={overlayNote.status} />
                        Status
                        <span className="mobile-sheet-value">
                          {overlayNote.status ? noteStatusLabel(overlayNote.status) : 'None'}
                        </span>
                      </button>
                      {active?.id === overlayNote.id && (
                        <>
                          <button
                            onClick={() => {
                              setOverlay(null)
                              setFindOpen(true)
                            }}
                          >
                            <Search aria-hidden="true" />
                            Find in note
                          </button>
                          <button
                            onClick={() => {
                              setOverlay(null)
                              setContentsOpen(true)
                            }}
                          >
                            <List aria-hidden="true" />
                            Table of contents
                          </button>
                        </>
                      )}
                      <button
                        onClick={() => setOverlay({ kind: 'information', id: overlayNote.id })}
                      >
                        <Info aria-hidden="true" />
                        Note information
                      </button>
                      <button
                        className="danger"
                        onClick={() => noteMutation(overlayNote, { trashed: true })}
                      >
                        <Trash2 aria-hidden="true" />
                        Move to trash
                      </button>
                    </>
                  ))}
                {overlayNote && overlay.kind === 'organization' && (
                  <>
                    {notebooks.map((book) => (
                      <label className="mobile-membership" key={book.id}>
                        <input
                          className="checkbox"
                          type="checkbox"
                          checked={overlayNote.notebookIds.includes(book.id)}
                          disabled={blocked}
                          onChange={(e) =>
                            void perform(async () => {
                              actions.update(overlayNote.id, {
                                notebookIds: e.target.checked
                                  ? [...overlayNote.notebookIds, book.id]
                                  : overlayNote.notebookIds.filter((id) => id !== book.id),
                              })
                              await library.flush()
                            }, false)
                          }
                        />
                        <NotebookIconGlyph icon={book.icon} color={book.color} />
                        <span>{notebookPath(book, notebooks)}</span>
                      </label>
                    ))}
                    {!notebooks.length && (
                      <p className="mobile-sheet-note">Create a notebook first: tap the page title in Notes.</p>
                    )}
                  </>
                )}
                {overlayNote && overlay.kind === 'status' && (
                  <fieldset className="mobile-list-modes" disabled={blocked || state.quitting}>
                    <legend>Note status</legend>
                    {[{ id: null, label: 'No status' }, ...noteStatuses].map(({ id, label }) => {
                      const Icon = id ? noteStatusIcons[id] : X
                      return (
                        <label className="mobile-membership" key={id ?? 'none'}>
                          <input
                            className="checkbox"
                            type="radio"
                            name="note-status"
                            checked={(overlayNote.status ?? null) === id}
                            onChange={() => noteMutation(overlayNote, { status: id })}
                          />
                          <Icon aria-hidden="true" />
                          <span>{label}</span>
                        </label>
                      )
                    })}
                  </fieldset>
                )}
                {overlayNote && overlay.kind === 'information' && (
                  <LiveNoteInformation
                    noteId={overlayNote.id}
                    open={(id) => {
                      setOverlay(null)
                      noteLinks.open(id)
                    }}
                  />
                )}
              </div>
            )}
          </OverlayPanel>
        )}
        {bookDialog && (
          <NotebookDialog
            open
            onOpenChange={(open) => {
              if (!open) setBookDialog(null)
            }}
            {...bookDialog}
            onCreated={(id) => navigate(`book:${id}`)}
            onUpdated={state.updateNotebook}
            allowFolderLinking={false}
          />
        )}
        {deleteBook && (
          <NotebookDeleteDialog
            open
            notebook={deleteBook}
            notebooks={notebooks}
            notes={notes}
            onClose={() => setDeleteBook(null)}
            onConfirm={async (options) => {
              const result = await library.deleteNotebook(
                deleteBook.id,
                options.includeChildren,
                options.deleteNotes,
              )
              dispatch({
                type: 'library',
                view: result.parentId ? `book:${result.parentId}` : 'all',
              })
              setDeleteBook(null)
            }}
          />
        )}
        {habitDialog && (
          <HabitDialog
            open
            habit={habitDialog.habit}
            onClose={() => setHabitDialog(null)}
            onCreated={(habit) => push({ kind: 'habit', id: habit.id, scroll: 0 })}
          />
        )}
        {projectDialog && (
          <ProjectDialog
            open
            project={projectDialog.project}
            notebooks={notebooks}
            onClose={() => setProjectDialog(null)}
            onCreated={(project) => openProjects(project.id)}
          />
        )}
        <FilterDialog
          open={!!filterDialog}
          filter={filterDialog?.filter}
          projects={projectData.projects}
          tasks={projectData.tasks}
          onClose={() => setFilterDialog(null)}
          onSave={(filter, created) => {
            saveTaskFilter(filter)
            if (created) openTaskList(filterView(filter))
          }}
        />
        <DeleteProjectDialog
          project={projectToDelete}
          tasks={projectData.tasks}
          onClose={() => setProjectToDelete(null)}
          notify={(notice) => {
            setProjectNotice(notice)
            if (notice) dispatch({ type: 'projects' })
          }}
        />
        {state.syncing && (
          <div className="mobile-busy" role="status">
            <span>
              <RefreshCw aria-hidden="true" className="ui-icon spinner" />
              {state.syncProgress || 'Syncing…'}
            </span>
          </div>
        )}
      </div>
    </ShortcutContext.Provider>
  )
}
