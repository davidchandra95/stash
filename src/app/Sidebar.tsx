import { displayZone, subscribeDisplayZone } from '../projects/schedule'
import { checkinId, isDue, liveHabits } from '../habits/model'
import {
  Fragment,
  useCallback,
  useEffect,
  useId,
  useRef,
  useState,
  useSyncExternalStore,
  type CSSProperties,
  type HTMLAttributes,
  type ReactNode,
  type Ref,
} from 'react'
import { isTauri } from '@tauri-apps/api/core'
import * as Dialog from '@radix-ui/react-dialog'
import AppTooltip from '../components/AppTooltip'
import NotebookTree from '../components/NotebookTree'
import { filterNotebooks } from '../notebooks'
import { NotebookIconGlyph } from '../notebookIcons'
import { libraryProjection } from '../storage/librarySelectors'
import { library as libraryStore, useLibrarySelector } from '../storage/useLibrary'
import { pdfStore } from '../pdf/store'
import { NewTaskForm } from '../projects/NewTask'
import RambleDialog from '../projects/RambleDialog'
import { supported as dictationSupported } from '../dictation/client'
import ProjectRing from '../projects/ProjectRing'
import { copyFilter, filterView, openFilterCount } from '../projects/filters'
import { newId } from '../projects/store'
import {
  health,
  healthLabel,
  isOpenProject,
  progress,
  today,
  nextSevenDaysGroups,
  taskTags,
  todayGroups,
  type Task,
} from '../projects/model'
import { noteStatuses, type View } from '../model'
import { noteStatusIcons } from '../noteStatus'
import TagChip from '../components/TagChip'
import NoteContextMenu from '../components/NoteContextMenu'
import {
  sectionVisible,
  setSidebarItemHidden,
  type SidebarItem,
  type SidebarSection,
} from '../sidebarLayout'
import type { LibraryState } from '../storage/library'
import {
  Activity,
  AudioLines,
  CalendarDays,
  ChevronRight,
  FileText,
  Files,
  Inbox,
  Briefcase,
  Calendar,
  CalendarClock,
  CircleCheck,
  Trash2,
  ListTodo,
  Pin,
  Plus,
  Search,
  Star,
  EyeOff,
  Settings,
  ListFilter,
  Target,
  Pencil,
  Copy,
  X,
} from '../icons'
import { trackApp, useApp, useBlocked } from './context'
import { SidebarToggle } from './WindowControls'

function Section({
  title,
  action,
  search,
  onHide,
  className,
  style,
  children,
}: {
  title: string
  action?: ReactNode
  /** Inline filter bar replacing the header when activated. */
  search?: {
    query: string
    onChange: (value: string) => void
    label: string
    placeholder: string
  }
  /** Adds Hide Section and Customize Sidebar to the header's context menu. */
  onHide?: () => void
  className?: string
  style?: CSSProperties
  children: ReactNode
}) {
  const app = useApp()
  const [expanded, setExpanded] = useState(true)
  const [searching, setSearching] = useState(false)
  const contentId = useId()
  const searchInputRef = useRef<HTMLInputElement>(null)
  const searchTriggerRef = useRef<HTMLButtonElement>(null)
  const showSearch = Boolean(search && (searching || search.query))

  useEffect(() => {
    if (searching) searchInputRef.current?.focus()
  }, [searching])

  const closeSearch = (returnFocus = false) => {
    search?.onChange('')
    setSearching(false)
    if (returnFocus) requestAnimationFrame(() => searchTriggerRef.current?.focus())
  }

  const header = showSearch && search ? (
    <div
      className="side-section-header is-searching"
      onBlur={(event) => {
        if (
          !search.query.trim() &&
          !event.currentTarget.contains(event.relatedTarget as Node | null)
        ) {
          setSearching(false)
        }
      }}
    >
      <div className="field-shell side-section-search">
        <Search aria-hidden="true" />
        <input
          ref={searchInputRef}
          type="text"
          value={search.query}
          placeholder={search.placeholder}
          aria-label={search.label}
          onChange={(event) => search.onChange(event.target.value)}
          onKeyDown={(event) => {
            if (event.key === 'Escape') {
              event.preventDefault()
              event.stopPropagation()
              closeSearch(true)
            }
          }}
        />
        <AppTooltip instant label="Close filter">
          <button
            type="button"
            className="icon-btn icon-btn-sm side-section-search-clear"
            aria-label="Close filter"
            onClick={() => closeSearch(true)}
          >
            <X aria-hidden="true" />
          </button>
        </AppTooltip>
      </div>
    </div>
  ) : (
    <div className="side-section-header">
      <button
        type="button"
        className="side-section-toggle"
        aria-expanded={expanded}
        aria-controls={contentId}
        onClick={() => setExpanded((open) => !open)}
      >
        <span>{title}</span>
        <ChevronRight size={11} aria-hidden="true" />
      </button>
      {(search || action) && (
        <span className="side-section-actions">
          {search && (
            <AppTooltip instant label={search.label}>
              <button
                ref={searchTriggerRef}
                type="button"
                className="icon-btn icon-btn-sm side-section-action"
                aria-label={search.label}
                onClick={() => {
                  setExpanded(true)
                  setSearching(true)
                }}
              >
                <Search aria-hidden="true" />
              </button>
            </AppTooltip>
          )}
          {action}
        </span>
      )}
    </div>
  )
  return (
    <section
      className={['side-section', className, !expanded && 'is-collapsed'].filter(Boolean).join(' ')}
      style={style}
    >
      {onHide && !showSearch ? (
        <NoteContextMenu
          disabled={false}
          actions={[
            { label: 'Hide Section', icon: EyeOff, run: onHide },
            {
              label: 'Customize Sidebar…',
              icon: Settings,
              run: () => app.setAppearanceOpen(true),
            },
          ]}
        >
          {header}
        </NoteContextMenu>
      ) : (
        header
      )}
      <div id={contentId} className="side-section-body" hidden={!expanded}>
        {children}
      </div>
    </section>
  )
}

const statusViews = noteStatuses.map(({ id }) => `status:${id}` as View)
const fixedViews: View[] = [
  'all',
  'today',
  'todo',
  'uncategorized',
  'pinned',
  'quickAccess',
  'trash',
  ...statusViews,
]
/** Counts are read on render; re-renders only when a shown count changes, not on every edit. */
function useViewCount(notebooks: { id: string }[]) {
  useLibrarySelector(
    useCallback(
      (state: LibraryState) =>
        [...fixedViews, ...notebooks.map((book) => `book:${book.id}` as View)]
          .map((view) => libraryProjection.count(state, view))
          .join(','),
      [notebooks],
    ),
  )
  return (view: View) => libraryProjection.count(libraryStore.getSnapshot(), view)
}

export default trackApp(function Sidebar({
  ...presence
}: {
  /** MotionPresence passes its ref, inert and state here; the aside must receive them. */
  ref?: Ref<HTMLElement>
} & HTMLAttributes<HTMLElement>) {
  const app = useApp()
  const blocked = useBlocked()
  const { notebooks, pdfs, workspace } = app
  // While a project page is open, no notes view is selected.
  const view: View | '' = app.projectView ? '' : app.view
  const count = useViewCount(notebooks)
  const showCounts = app.appearance.sidebarCounts

  const select = (next: View) => {
    app.setNoteList(true)
    app.navigate(next)
  }
  /** `tone` colors the view icon in themes that tint them. */
  const row = (id: View, icon: ReactNode, label: string, tone: string) => {
    const total = count(id)
    return (
      <button
        key={id}
        className={`side-row ${view === id ? 'is-selected' : ''}`}
        data-tone={tone}
        aria-current={view === id ? 'page' : undefined}
        onClick={() => select(id)}
      >
        {icon}
        <span className="side-label">{label}</span>
        {showCounts && total > 0 && <span className="count">{total.toLocaleString('en-US')}</span>}
      </button>
    )
  }
  const newNotebook = () => {
    app.setBookParent(undefined)
    app.setBookEditing(undefined)
    app.setBookOpen(true)
  }
  const openPdf = () => {
    if (isTauri()) void app.importPdf()
    else app.pdfInput.current?.click()
  }
  const pdfDisabled = app.pdfImporting || !pdfs.ready || blocked

  const [notebookQuery, setNotebookQuery] = useState('')
  const [tagQuery, setTagQuery] = useState('')

  const hidden = app.appearance.sidebarHidden
  const shows = (id: SidebarItem) => !hidden.includes(id)
  const hide = (id: SidebarItem) => () =>
    app.setAppearance({
      ...app.appearance,
      sidebarHidden: setSidebarItemHidden(hidden, id, true),
    })
  const sections: Record<SidebarSection, () => ReactNode> = {
    quick: () => (
      <Section title="Quick access" onHide={hide('quick')}>
        {shows('pinned') &&
          row('pinned', <Pin aria-hidden="true" filled={view === 'pinned'} />, 'Pinned notes', 'gold')}
        {shows('quickAccess') &&
          row(
            'quickAccess',
            <Star aria-hidden="true" filled={view === 'quickAccess'} />,
            'Quick Access',
            'purple',
          )}
      </Section>
    ),
    notebooks: () => {
      const filteredNotebooks = filterNotebooks(notebooks, notebookQuery)
      const filteringNotebooks = notebookQuery.trim().length > 0
      const rootCount = filteredNotebooks.filter((book) => !book.parentId).length
      return (
        <Section
          title="Notebooks"
          onHide={hide('notebooks')}
          className={rootCount > 0 ? 'side-section--notebooks is-scrollable' : 'side-section--notebooks'}
          style={
            rootCount > 0
              ? ({ '--section-min-rows': Math.min(rootCount, 3) } as CSSProperties)
              : undefined
          }
          search={
            notebooks.length > 0 || notebookQuery.length > 0
              ? {
                  query: notebookQuery,
                  onChange: setNotebookQuery,
                  label: 'Filter notebooks',
                  placeholder: 'Filter notebooks…',
                }
              : undefined
          }
          action={
            <AppTooltip instant label="New notebook" disabled={blocked}>
              <button
                className="icon-btn icon-btn-sm side-section-action"
                aria-label="New notebook"
                disabled={blocked}
                onClick={newNotebook}
              >
                <Plus aria-hidden="true" />
              </button>
            </AppTooltip>
          }
        >
        <NotebookTree
          books={filteredNotebooks}
          dropTarget={app.drag.target}
          active={view}
          forceExpand={filteringNotebooks}
          renderBook={(book) => {
            const id = `book:${book.id}` as View
            const total = count(id)
            return (
              <button
                className="side-row-main"
                aria-current={view === id ? 'page' : undefined}
                onClick={() => select(id)}
              >
                <NotebookIconGlyph icon={book.icon} />
                <span className="side-label">{book.name}</span>
                {showCounts && total > 0 && (
                  <span className="count">{total.toLocaleString('en-US')}</span>
                )}
              </button>
            )
          }}
          createNote={(book) => app.addNote(book.id)}
          edit={(book) => {
            app.setBookParent(undefined)
            app.setBookEditing(book)
            app.setBookOpen(true)
          }}
          deleteNotebook={(book) => app.setBookToDelete(book)}
          deleteDisabled={(book) => !!book.rootId}
          deleteDisabledReason={() => 'Folder-linked notebooks cannot be deleted.'}
          createChild={(book) => {
            app.setBookParent(book)
            app.setBookEditing(undefined)
            app.setBookOpen(true)
          }}
          convert={(book) => app.setBookToConvert(book)}
          exportNotebook={isTauri() ? (book) => app.exportNotebook(book) : undefined}
          refresh={(id) => void app.refreshFolder(id)}
          reselect={(id) => void app.locateFolder(id)}
          disabled={blocked}
        />
        {!notebooks.length ? (
          <p className="side-hint">No notebooks yet.</p>
        ) : (
          !filteredNotebooks.length && <p className="side-hint">No matching notebooks.</p>
        )}
        {app.folderBusy && (
          <p role="status" className="side-hint">
            Refreshing folder…
          </p>
        )}
        {app.folderError && (
          <p role="alert" className="side-hint is-error">
            {app.folderError}
          </p>
        )}
        {app.library.roots
          .filter((root) => root.error)
          .map((root) => (
            <div className="side-hint is-error" role="alert" key={root.id}>
              {root.error}
              <span className="side-hint-actions">
                <button className="btn-link" onClick={() => void app.locateFolder(root.id)}>
                  Locate folder
                </button>
                <button className="btn-link" onClick={() => void app.refreshFolder(root.id)}>
                  Retry
                </button>
              </span>
            </div>
          ))}
        {Object.keys(app.library.conflicts).length > 0 && (
          <div className="side-hint is-warning" role="status">
            Changes need attention
            <span className="side-hint-actions">
              {Object.keys(app.library.conflicts).map((id) => (
                <button key={id} className="btn-link" onClick={() => app.setConflictId(id)}>
                  {app.notes.find((n) => n.id === id)?.title || 'Untitled'}
                </button>
              ))}
            </span>
          </div>
        )}
      </Section>
      )
    },
    status: () => (
      <Section title="Status" onHide={hide('status')}>
        <div className="side-status-row" role="group" aria-label="Status">
          {noteStatuses.map(({ id, label, tone }) => {
            const viewId = `status:${id}` as View
            const Icon = noteStatusIcons[id]
            const total = count(viewId)
            return (
              <AppTooltip instant key={id} label={total > 0 ? `${label} (${total})` : label}>
                <button
                  type="button"
                  className={`side-row is-status ${view === viewId ? 'is-selected' : ''}`}
                  data-tone={tone}
                  aria-label={label}
                  aria-current={view === viewId ? 'page' : undefined}
                  onClick={() => select(viewId)}
                >
                  <Icon aria-hidden="true" />
                  {showCounts && total > 0 && (
                    <span className="count">{total.toLocaleString('en-US')}</span>
                  )}
                </button>
              </AppTooltip>
            )
          })}
        </div>
      </Section>
    ),
    pdfs: () => {
      const pdfCount = pdfs.documents.length
      return (
        <Section
          title="PDFs"
          onHide={hide('pdfs')}
          className={pdfCount > 0 ? 'side-section--pdfs is-scrollable' : 'side-section--pdfs'}
          style={
            pdfCount > 0
              ? ({ '--section-min-rows': Math.min(pdfCount, 2) } as CSSProperties)
              : undefined
          }
          action={
            <AppTooltip instant label="Open PDF" disabled={pdfDisabled}>
              <button
                className="icon-btn icon-btn-sm side-section-action"
                aria-label="Open PDF"
                disabled={pdfDisabled}
                onClick={openPdf}
              >
                <Plus aria-hidden="true" />
              </button>
            </AppTooltip>
          }
        >
        <input
          hidden
          ref={app.pdfInput}
          type="file"
          accept="application/pdf,.pdf"
          onChange={(event) => {
            const file = event.target.files?.[0]
            if (file) void app.importPdf(file)
            event.target.value = ''
          }}
        />
        {pdfs.documents.map((doc) => (
          <AppTooltip label={doc.name} disabled={blocked} key={doc.id}>
            <button
              className={`side-row ${workspace.documentId === doc.id ? 'is-selected' : ''}`}
              aria-current={workspace.documentId === doc.id ? 'true' : undefined}
              disabled={blocked}
              onClick={() => workspace.openPdf(doc.id)}
            >
              <FileText aria-hidden="true" className="ui-icon is-muted" />
              <span className="side-label">{doc.name}</span>
              {doc.unavailable && <span className="count">Missing</span>}
            </button>
          </AppTooltip>
        ))}
        {!pdfs.documents.length && <p className="side-hint">Open a PDF to read and annotate.</p>}
        {app.library.preview && (
          <p className="side-hint">Browser preview · PDFs last for this session only.</p>
        )}
        {app.pdfImporting && (
          <p className="side-hint" role="status">
            Importing PDF…
          </p>
        )}
        {(app.pdfImportError || pdfs.error) && (
          <div className="side-hint is-error" role="alert">
            {app.pdfImportError || pdfs.error}
            {pdfs.error && (
              <span className="side-hint-actions">
                <button className="btn-link" onClick={() => void pdfStore.open()}>
                  Retry
                </button>
              </span>
            )}
          </div>
        )}
      </Section>
      )
    },
    tags: () => {
      if (app.tags.length === 0) return false
      const tagTerm = tagQuery.trim().replace(/^#+/, '').toLowerCase()
      const filteredTags = tagTerm
        ? app.tags.filter((tag) => tag.toLowerCase().includes(tagTerm))
        : app.tags
      return (
        <Section
          title="Tags"
          onHide={hide('tags')}
          className={filteredTags.length > 0 ? 'side-section--tags is-scrollable' : 'side-section--tags'}
          search={{
            query: tagQuery,
            onChange: setTagQuery,
            label: 'Filter tags',
            placeholder: 'Filter tags…',
          }}
        >
          {filteredTags.length > 0 ? (
            <div className="side-tags">
              {filteredTags.map((tag) => (
                <TagChip
                  key={tag}
                  tag={tag}
                  selected={view === `tag:${tag}`}
                  appearance={app.appearance}
                  setAppearance={app.setAppearance}
                  onSelect={() => select(`tag:${tag}`)}
                />
              ))}
            </div>
          ) : (
            <p className="side-hint">No matching tags.</p>
          )}
        </Section>
      )
    },
  }

  const [quickAddOpen, setQuickAddOpen] = useState(false)
  const [quickAddOptionsOpen, setQuickAddOptionsOpen] = useState(false)
  const [rambleOpen, setRambleOpen] = useState(false)
  const canRamble = dictationSupported()

  return (
    <aside {...presence} className="sidebar" id="notebook-sidebar" aria-label="Sidebar">
      <div className="side-quick-add-wrap">
        {app.domain === 'projects' ? (
          <div className="side-quick-add-row">
            <button
              type="button"
              className="side-quick-add"
              disabled={blocked || !app.projects.ready}
              onClick={() => setQuickAddOpen(true)}
            >
              <span className="side-quick-add-badge" aria-hidden="true">
                <Plus />
              </span>
              <span className="side-quick-add-label">Add task</span>
            </button>
            {canRamble && (
              <AppTooltip instant label="Ramble — speak tasks">
                <button
                  type="button"
                  className="icon-btn side-ramble-btn"
                  aria-label="Ramble"
                  disabled={blocked || !app.projects.ready}
                  onClick={() => setRambleOpen(true)}
                >
                  <AudioLines />
                </button>
              </AppTooltip>
            )}
          </div>
        ) : (
          <button
            type="button"
            className="side-quick-add"
            disabled={blocked}
            onClick={() => app.addNote()}
          >
            <span className="side-quick-add-badge" aria-hidden="true">
              <Plus />
            </span>
            <span className="side-quick-add-label">New note</span>
            {app.shortcutFor('new-note') && (
              <kbd className="side-quick-add-shortcut" aria-hidden="true">
                {app.shortcutFor('new-note')}
              </kbd>
            )}
          </button>
        )}
      </div>
      <div className={`sidebar-scroll is-${app.domain}`}>
        <div key={app.domain} className={`sidebar-domain-view is-${app.domain}`}>
          {app.domain === 'projects' ? (
            <ProjectsNavigation />
          ) : (
            <>
              <nav aria-label="Notes navigation" className="side-group">
                {row('all', <Files aria-hidden="true" filled={view === 'all'} />, 'All notes', 'indigo')}
                {shows('today') &&
                  row(
                    'today',
                    <CalendarDays aria-hidden="true" filled={view === 'today'} />,
                    'Today',
                    'orange',
                  )}
                {shows('todo') &&
                  row('todo', <ListTodo aria-hidden="true" filled={view === 'todo'} />, 'To-do', 'green')}
                {shows('uncategorized') &&
                  row(
                    'uncategorized',
                    <Inbox aria-hidden="true" filled={view === 'uncategorized'} />,
                    'Uncategorized',
                    'slate',
                  )}
              </nav>

              {app.appearance.sidebarOrder
                .filter((id) => sectionVisible(hidden, id))
                .map((id) => (
                  <Fragment key={id}>{sections[id]()}</Fragment>
                ))}
            </>
          )}
        </div>
      </div>
      <Dialog.Root open={quickAddOpen} onOpenChange={setQuickAddOpen}>
        <Dialog.Portal>
          <Dialog.Overlay className="dialog-overlay quick-add-overlay" />
          <Dialog.Content
            className="dialog quick-add-dialog"
            aria-describedby={undefined}
            onEscapeKeyDown={(event) => {
              if (quickAddOptionsOpen) event.preventDefault()
            }}
          >
            <Dialog.Title className="sr-only">Add task</Dialog.Title>
            <NewTaskForm
              variant="quickAdd"
              projectId={null}
              dueToday={false}
              disabled={blocked || !app.projects.ready}
              appearance={app.appearance}
              onAppearance={app.setAppearance}
              onCreated={() => setQuickAddOpen(false)}
              onCancel={() => setQuickAddOpen(false)}
              onOptionsOpenChange={setQuickAddOptionsOpen}
            />
          </Dialog.Content>
        </Dialog.Portal>
      </Dialog.Root>
      {canRamble && (
        <RambleDialog
          open={rambleOpen}
          onOpenChange={setRambleOpen}
          projects={app.projects.projects}
          notify={app.setProjectNotice}
          onOpenSettings={() => {
            app.setSettingsCategory('editor')
            app.setAppearanceOpen(true)
          }}
        />
      )}
    </aside>
  )
})

function ProjectsNavigation() {
  useSyncExternalStore(subscribeDisplayZone, displayZone)
  const app = useApp()
  const blocked = useBlocked()
  const [othersOpen, setOthersOpen] = useState(false)
  const { projects, tasks, ready, error } = app.projects
  const showCounts = app.appearance.sidebarCounts
  const [notebookQuery, setNotebookQuery] = useState('')
  const [tagQuery, setTagQuery] = useState('')

  const hidden = app.appearance.sidebarHidden
  const live = projects.filter((project) => project.deletedAt === null)
  const tasksOf = new Map<string | null, Task[]>()
  for (const task of tasks)
    if (task.deletedAt === null)
      tasksOf.set(task.projectId, [...(tasksOf.get(task.projectId) ?? []), task])
  const inboxOpen = (tasksOf.get(null) ?? []).filter(
    (task) => task.status === 'todo' || task.status === 'doing',
  ).length
  const others = live.filter((project) => !isOpenProject(project))
  const tags = taskTags(tasks)
  const current = today()
  const dueTodayGroups = todayGroups(tasks, current)
  const overdueCount = dueTodayGroups.find((g) => g.id === 'overdue')?.tasks.length ?? 0
  // Habits due today and not yet checked off; weekly ones have no single due day.
  const habitsLeft = liveHabits(app.habits.habits).filter(
    (habit) =>
      habit.archivedAt === null &&
      habit.frequency.kind !== 'weekly' &&
      isDue(habit, current) &&
      !app.habits.checkins.some((c) => c.id === checkinId(habit.id, current) && c.done),
  ).length
  const openIn = (groups: { tasks: Task[] }[]) =>
    groups.reduce(
      (sum, group) =>
        sum + group.tasks.filter((t) => t.status === 'todo' || t.status === 'doing').length,
      0,
    )
  /** `tone` colors the view icon like the notes views; `countClass` marks late or attention counts. */
  const pageRow = (
    id: string,
    icon: ReactNode,
    label: string,
    tone: string,
    total: number,
    countClass = '',
    countTitle?: string,
  ) => (
    <button
      className={`side-row ${app.projectView === id ? 'is-selected' : ''}`}
      data-tone={tone}
      aria-current={app.projectView === id ? 'page' : undefined}
      disabled={blocked || !ready}
      onClick={() => app.openProject(id)}
    >
      {icon}
      <span className="side-label">{label}</span>
      {showCounts && total > 0 && (
        <span className={`count ${countClass}`} title={countTitle}>
          {total}
        </span>
      )}
    </button>
  )
  const attention = live.filter((project) => {
    const state = health(project, tasksOf.get(project.id) ?? [])
    return state === 'at_risk' || state === 'overdue'
  }).length
  const projectRow = (project: (typeof live)[number]) => {
    const own = tasksOf.get(project.id) ?? []
    const state = health(project, own)
    const selected = app.projectView === project.id
    return (
      <button
        key={project.id}
        className={`side-row ${selected ? 'is-selected' : ''}`}
        aria-current={selected ? 'page' : undefined}
        disabled={blocked}
        onClick={() => app.openProject(project.id)}
      >
        <ProjectRing project={project} ratio={progress(own).ratio} />
        <span className="side-label">{project.name}</span>
        {state && state !== 'on_track' && (
          <span className={`health-dot is-${state}`} role="img" aria-label={healthLabel[state]} />
        )}
      </button>
    )
  }
  return (
    <>
      <nav aria-label="Task views" className="side-group">
        {!hidden.includes('tasks:today') &&
          pageRow(
            'tasks:today',
            <Calendar aria-hidden="true" filled={app.projectView === 'tasks:today'} />,
            'Today',
            'orange',
            openIn(dueTodayGroups),
            overdueCount > 0 ? 'is-late' : '',
          )}
        {!hidden.includes('tasks:next7') &&
          pageRow(
            'tasks:next7',
            <CalendarClock aria-hidden="true" filled={app.projectView === 'tasks:next7'} />,
            'Next 7 Days',
            'purple',
            openIn(nextSevenDaysGroups(tasks, current)),
            overdueCount > 0 ? 'is-late' : '',
          )}
        {!hidden.includes('inbox') &&
          pageRow(
            'inbox',
            <Inbox aria-hidden="true" filled={app.projectView === 'inbox'} />,
            'Inbox',
            'indigo',
            inboxOpen,
          )}
        {!hidden.includes('tasks:summary') &&
          pageRow(
            'tasks:summary',
            <FileText aria-hidden="true" filled={app.projectView === 'tasks:summary'} />,
            'Summary',
            'teal',
            0,
          )}
        {!hidden.includes('tasks:calendar') &&
          pageRow(
            'tasks:calendar',
            <Calendar aria-hidden="true" filled={app.projectView === 'tasks:calendar'} />,
            'Calendar',
            'blue',
            0,
          )}
        {!hidden.includes('habits') &&
          pageRow(
            'habits',
            <Target aria-hidden="true" filled={app.projectView === 'habits'} />,
            'Habits',
            'green',
            habitsLeft,
          )}
        {!hidden.includes('activity') &&
          pageRow(
            'activity',
            <Activity aria-hidden="true" filled={app.projectView === 'activity'} />,
            'Activity',
            'pink',
            0,
          )}
        {pageRow(
          'all',
          <Briefcase aria-hidden="true" filled={app.projectView === 'all'} />,
          'All projects',
          'slate',
          attention,
          'is-attention',
          'Projects that need attention',
        )}
      </nav>
      <Section
        title="Projects"
        action={
          <AppTooltip instant label="New project" disabled={blocked || !ready}>
            <button
              className="icon-btn icon-btn-sm side-section-action"
              aria-label="New project"
              disabled={blocked || !ready}
              onClick={() => app.setProjectEditing('new')}
            >
              <Plus aria-hidden="true" />
            </button>
          </AppTooltip>
        }
      >
        {live.filter(isOpenProject).map(projectRow)}
        {others.length > 0 && (
          <>
            <button
              className="side-row side-row-quiet"
              aria-expanded={othersOpen}
              onClick={() => setOthersOpen((open) => !open)}
            >
              <span className="side-disclosure" aria-hidden="true">
                <ChevronRight />
              </span>
              <span className="side-label">Other projects</span>
              {showCounts && <span className="count">{others.length}</span>}
            </button>
            {othersOpen && others.map(projectRow)}
          </>
        )}
        {error && (
          <p role="alert" className="side-hint is-error">
            {error}
          </p>
        )}
      </Section>
      {!hidden.includes('tasks:filters') && (
        <Section
          title="Filters"
          onHide={() =>
            app.setAppearance({
              ...app.appearance,
              sidebarHidden: setSidebarItemHidden(hidden, 'tasks:filters', true),
            })
          }
          action={
            <AppTooltip instant label="New filter" disabled={blocked || !ready}>
              <button
                className="icon-btn icon-btn-sm side-section-action"
                aria-label="New filter"
                disabled={blocked || !ready}
                onClick={() => app.setFilterEditing('new')}
              >
                <Plus aria-hidden="true" />
              </button>
            </AppTooltip>
          }
        >
          {app.appearance.taskFilters.map((filter) => {
            const id = filterView(filter)
            const total = openFilterCount(tasks, filter, current)
            return (
              <NoteContextMenu
                key={filter.id}
                disabled={blocked}
                actions={[
                  { label: 'Edit Filter…', icon: Pencil, run: () => app.setFilterEditing(filter) },
                  {
                    label: 'Duplicate Filter',
                    icon: Copy,
                    run: () => {
                      const copy = copyFilter(filter, newId())
                      app.saveFilter(copy)
                      app.openProject(filterView(copy))
                    },
                  },
                  {
                    label: 'Delete Filter',
                    icon: Trash2,
                    separator: true,
                    run: () => app.deleteFilter(filter),
                  },
                ]}
              >
                <button
                  className={`side-row ${app.projectView === id ? 'is-selected' : ''}`}
                  data-tone="slate"
                  aria-current={app.projectView === id ? 'page' : undefined}
                  disabled={blocked || !ready}
                  onClick={() => app.openProject(id)}
                >
                  <ListFilter aria-hidden="true" filled={app.projectView === id} />
                  <span className="side-label">{filter.name}</span>
                  {showCounts && total > 0 && <span className="count">{total}</span>}
                </button>
              </NoteContextMenu>
            )
          })}
          {!app.appearance.taskFilters.length && (
            <p className="side-hint">Save tasks that match a project, tag, priority or date.</p>
          )}
        </Section>
      )}
      {tags.length > 0 && !hidden.includes('tasks:tags') && (
        <Section
          title="Tags"
          onHide={() =>
            app.setAppearance({
              ...app.appearance,
              sidebarHidden: setSidebarItemHidden(hidden, 'tasks:tags', true),
            })
          }
        >
          <div className="side-tags">
            {tags.map((tag) => (
              <TagChip
                key={tag}
                tag={tag}
                selected={app.projectView === `tag:${tag}`}
                disabled={blocked}
                appearance={app.appearance}
                setAppearance={app.setAppearance}
                onSelect={() => app.openProject(`tag:${tag}`)}
              />
            ))}
          </div>
        </Section>
      )}
      <nav aria-label="Finished tasks" className="side-group side-group-end">
        {pageRow(
          'tasks:completed',
          <CircleCheck aria-hidden="true" filled={app.projectView === 'tasks:completed'} />,
          'Completed',
          'green',
          0,
        )}
        {pageRow(
          'tasks:trash',
          <Trash2 aria-hidden="true" filled={app.projectView === 'tasks:trash'} />,
          'Trash',
          'slate',
          0,
        )}
      </nav>
    </>
  )
}
