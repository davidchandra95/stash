import { useEffect, useMemo, useRef, useState, type FormEvent } from 'react'
import AppTooltip from '../components/AppTooltip'
import TabChips from '../components/TabChips'
import { useDocumentTheme, useSystemAccent } from '../appearance'
import { setCheckin } from '../habits/actions'
import { checkinId, isDue, type Habit } from '../habits/model'
import { useHabits } from '../habits/store'
import {
  Calendar,
  Check,
  CircleCheck,
  ExternalLink,
  FileText,
  NotebookPen,
  Pin,
  Plus,
  Settings,
  Star,
} from '../icons'
import { isNoteStatus, type Note } from '../model'
import { tagFooter, tagFooterContent } from '../tags'
import { useMotionPreference } from '../motion'
import { notebookColorValue } from '../notebookColors'
import { platform } from '../platform'
import { createTask } from '../projects/actions'
import {
  bySort,
  formatDate,
  formatTaskTiming,
  taskViewGroups,
  today,
  type Project,
  type Task,
} from '../projects/model'
import { TaskCheckbox } from '../projects/ProjectPane'
import { recognizeDates, recognizePriority, recognizeTags, taskTitle } from '../projects/smartInput'
import { useProjects } from '../projects/store'
import type { LibraryState } from '../storage/library'
import { library as libraryStore, shallowEqual, useLibrarySelector } from '../storage/useLibrary'
import { hideTrayPopover, trayOpenMain } from '../trayWindow'
import { useDesktopWindowAppearance } from '../useDesktopWindowAppearance'

type TrayTab = 'today' | 'notes'

const popoverLibraryState = ({
  ready,
  startupError,
  appearance,
  notes,
  notebooks,
}: LibraryState) => ({
  ready,
  startupError,
  appearance,
  notes,
  notebooks,
})

const shortDateFmt = new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric' })

function formatNoteDate(timestamp: number, now = Date.now()) {
  const diffMs = Math.max(0, now - timestamp)
  const mins = Math.floor(diffMs / 60_000)
  if (mins < 1) return 'Now'
  if (mins < 60) return `${mins}m`
  const hours = Math.floor(mins / 60)
  if (hours < 24) return `${hours}h`
  return shortDateFmt.format(new Date(timestamp))
}

function TrayTaskRow({
  task,
  project,
  overdue,
  current,
}: {
  task: Task
  project?: Project
  overdue: boolean
  current: string
}) {
  const timing = formatTaskTiming(task, current)
  const meta = overdue ? (task.dueDate ? formatDate(task.dueDate, current) : 'Overdue') : timing || 'Today'
  return (
    <div className={`tray-row ${task.status === 'done' ? 'is-done' : ''}`}>
      <TaskCheckbox task={task} />
      <button
        type="button"
        className="tray-row-main"
        onClick={() => void trayOpenMain({ kind: 'task', id: task.id })}
      >
        {project && (
          <span
            className="tray-project-dot"
            style={{ background: notebookColorValue(project.color) }}
            aria-hidden="true"
          />
        )}
        <span className="tray-row-title">{task.title}</span>
        <span className={`tray-row-meta ${overdue ? 'is-overdue' : 'is-today'}`}>{meta}</span>
      </button>
    </div>
  )
}

function TrayHabitRow({
  habit,
  done,
  current,
}: {
  habit: Habit
  done: boolean
  current: string
}) {
  const color = notebookColorValue(habit.color)
  return (
    <div className={`tray-row ${done ? 'is-done' : ''}`}>
      <button
        type="button"
        className={`tray-habit-check ${done ? 'is-done' : ''}`}
        style={{ ['--habit-color' as string]: color }}
        aria-label={done ? `Mark ${habit.name} not done` : `Check off ${habit.name}`}
        aria-pressed={done}
        onClick={() => setCheckin(habit, current, { done: !done })}
      >
        {done && <Check aria-hidden="true" />}
      </button>
      <button
        type="button"
        className="tray-row-main"
        onClick={() => void trayOpenMain({ kind: 'habits' })}
      >
        <span className="tray-row-title">{habit.name}</span>
        <span className={`tray-row-meta ${done ? 'is-done' : 'is-today'}`}>
          {done ? 'Done' : 'Today'}
        </span>
      </button>
    </div>
  )
}

function TrayNoteRow({
  note,
  notebookColor,
}: {
  note: Note
  notebookColor?: string
}) {
  const title = note.title.trim() || 'Untitled'
  return (
    <div className="tray-row">
      {note.pinned ? (
        <Pin className="tray-note-glyph is-pinned" aria-hidden="true" />
      ) : note.quickAccess ? (
        <Star className="tray-note-glyph is-pinned" aria-hidden="true" />
      ) : notebookColor ? (
        <span
          className="tray-project-dot"
          style={{ background: notebookColorValue(notebookColor), marginLeft: 3, marginRight: 3 }}
          aria-hidden="true"
        />
      ) : (
        <FileText className="tray-note-glyph" aria-hidden="true" />
      )}
      <button
        type="button"
        className="tray-row-main"
        onClick={() => void trayOpenMain({ kind: 'note', id: note.id })}
      >
        <span className="tray-row-title">{title}</span>
        <span className="tray-row-meta">{formatNoteDate(note.updated)}</span>
      </button>
    </div>
  )
}

/**
 * Compact macOS menu bar popover companion: Today (quick-add task, Overdue, Today's tasks,
 * Today's habits) and Notes (quick-capture note, Pinned/Quick Access, Recent).
 */
export default function TrayPopover() {
  const state = useLibrarySelector(popoverLibraryState, shallowEqual)
  const { appearance } = state
  const projects = useProjects(state.ready)
  const habits = useHabits(state.ready)
  const [tab, setTab] = useState<TrayTab>('today')
  const [taskDraft, setTaskDraft] = useState('')
  const [noteDraft, setNoteDraft] = useState('')
  const surface = useRef<HTMLDivElement>(null)
  const inputRef = useRef<HTMLInputElement>(null)

  useMotionPreference(appearance.animationsEnabled)
  const dark = useDocumentTheme(appearance)
  const nativeMac = platform.platform === 'macos'
  const vibrancy =
    nativeMac &&
    appearance.interfaceTheme === 'native' &&
    appearance.colorMode !== 'sepia' &&
    appearance.translucentSidebar

  useSystemAccent(
    nativeMac && state.ready && appearance.accent === 'system' && appearance.interfaceTheme === 'native',
  )
  useDesktopWindowAppearance(
    surface,
    state.ready || !!state.startupError,
    state.ready ? dark : true,
    state.ready
      ? `${appearance.colorMode}:${appearance.accent}:${appearance.interfaceTheme}:${appearance.surfaceColor}:${vibrancy}`
      : 'startup-error',
    vibrancy,
  )

  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        event.preventDefault()
        void hideTrayPopover()
      } else if ((event.metaKey || event.ctrlKey) && event.key === '1') {
        event.preventDefault()
        setTab('today')
      } else if ((event.metaKey || event.ctrlKey) && event.key === '2') {
        event.preventDefault()
        setTab('notes')
      }
    }
    window.addEventListener('keydown', onKeyDown)
    return () => window.removeEventListener('keydown', onKeyDown)
  }, [])

  const current = today()
  const projectById = useMemo(
    () => new Map(projects.projects.filter((p) => p.deletedAt === null).map((p) => [p.id, p])),
    [projects.projects],
  )
  const todayGroups = useMemo(
    () => taskViewGroups('today', projects.tasks),
    [projects.tasks],
  )
  const overdueTasks = todayGroups.find((g) => g.id === 'overdue')?.tasks ?? []
  const todayTasks = todayGroups.find((g) => g.id === 'today')?.tasks ?? []

  const dueHabits = useMemo(() => {
    const active = habits.habits
      .filter((h) => h.deletedAt === null && h.archivedAt === null && isDue(h, current))
      .sort(bySort)
    const checkins = new Map(habits.checkins.map((c) => [c.id, c]))
    return active.map((habit) => ({
      habit,
      done: !!checkins.get(checkinId(habit.id, current))?.done,
    }))
  }, [habits.habits, habits.checkins, current])

  const { pinnedNotes, recentNotes, notebookColors } = useMemo(() => {
    const colors = new Map(state.notebooks.map((b) => [b.id, b.color]))
    const live = state.notes
      .filter((n) => !n.trashed)
      .sort((a, b) => b.updated - a.updated)
    const pinned = live.filter((n) => n.pinned || n.quickAccess).slice(0, 6)
    const pinnedIds = new Set(pinned.map((n) => n.id))
    const recent = live.filter((n) => !pinnedIds.has(n.id)).slice(0, 12)
    return { pinnedNotes: pinned, recentNotes: recent, notebookColors: colors }
  }, [state.notes, state.notebooks])

  const submitTask = (event: FormEvent) => {
    event.preventDefault()
    const raw = taskDraft.trim()
    if (!raw) return
    const dates = appearance.smartTaskDates ? recognizeDates(raw, current) : []
    const priorityMatch = recognizePriority(raw)
    const tagMatches = recognizeTags(raw)
    const parsedDate = dates[0]?.date ?? current
    const spans = [
      ...(!appearance.keepTaskDateWords ? dates : []),
      ...(priorityMatch ? [priorityMatch] : []),
      ...tagMatches,
    ]
    const cleanTitle = taskTitle(raw, spans).trim() || raw
    const defaultProjectId =
      appearance.defaultTaskProjectId &&
      projects.projects.some((p) => !p.deletedAt && p.id === appearance.defaultTaskProjectId)
        ? appearance.defaultTaskProjectId
        : null
    const defaultTag = appearance.defaultTaskTag.trim()
    createTask(defaultProjectId, cleanTitle, {
      dueDate: parsedDate,
      priority: priorityMatch?.priority ?? appearance.defaultTaskPriority,
      tags: [...new Set([...(defaultTag ? [defaultTag] : []), ...tagMatches.map((t) => t.tag)])],
    })
    setTaskDraft('')
  }

  const submitNote = (event: FormEvent) => {
    event.preventDefault()
    const raw = noteDraft.trim()
    if (!raw) return
    const notebookId = appearance.defaultNotebookId
    const validBook = notebookId && state.notebooks.some((b) => b.id === notebookId) ? [notebookId] : []
    const defaultTag = appearance.defaultNoteTag.trim()
    const tags = defaultTag ? [defaultTag] : []
    const status = isNoteStatus(appearance.defaultNoteStatus) ? appearance.defaultNoteStatus : null
    const note: Note = {
      id: crypto.randomUUID(),
      title: raw,
      notebookIds: validBook,
      quickAccess: false,
      tags,
      content: {
        type: 'doc',
        content: [tags.length ? tagFooterContent(tags) : { type: 'paragraph' }],
      },
      text: tagFooter(tags),
      pinned: false,
      trashed: false,
      status,
      updated: Date.now(),
    }
    libraryStore.setNotes((old) => [note, ...old])
    void libraryStore.flush().catch(() => {})
    setNoteDraft('')
  }

  const openCount = overdueTasks.length + todayTasks.length
  const habitsDone = dueHabits.filter((h) => h.done).length
  const todayEmpty = openCount === 0 && dueHabits.length === 0
  const notesEmpty = pinnedNotes.length === 0 && recentNotes.length === 0

  return (
    <div ref={surface} className="tray-popover">
      <header className="tray-header">
        <div className="tray-header-left">
          <h1 className="tray-title">{tab === 'today' ? 'Today' : 'Notes'}</h1>
          <span className="tray-subtitle">
            {tab === 'today' ? formatDate(current, current) : `${state.notes.filter((n) => !n.trashed).length}`}
          </span>
        </div>
        <AppTooltip label="Open Stash" instant>
          <button
            type="button"
            className="icon-btn"
            aria-label="Open Stash"
            onClick={() => void trayOpenMain({ kind: tab === 'today' ? 'today' : 'notes' })}
          >
            <ExternalLink aria-hidden="true" />
          </button>
        </AppTooltip>
      </header>

      <div className="tray-quick-add">
        {tab === 'today' ? (
          <form className="tray-quick-form" onSubmit={submitTask}>
            <Plus className="tray-quick-icon" aria-hidden="true" />
            <input
              ref={inputRef}
              type="text"
              className="tray-quick-input"
              placeholder='Add task to "Today"…'
              value={taskDraft}
              onChange={(event) => setTaskDraft(event.target.value)}
            />
            {taskDraft.trim() && (
              <button type="submit" className="tray-quick-submit">
                Add
              </button>
            )}
          </form>
        ) : (
          <form className="tray-quick-form" onSubmit={submitNote}>
            <Plus className="tray-quick-icon" aria-hidden="true" />
            <input
              ref={inputRef}
              type="text"
              className="tray-quick-input"
              placeholder="Quick note…"
              value={noteDraft}
              onChange={(event) => setNoteDraft(event.target.value)}
            />
            {noteDraft.trim() && (
              <button type="submit" className="tray-quick-submit">
                Save
              </button>
            )}
          </form>
        )}
      </div>

      <main className="tray-body">
        <div key={tab} className="tray-tab-panel panel-reveal">
        {tab === 'today' ? (
          todayEmpty ? (
            <div className="tray-empty">
              <CircleCheck className="tray-empty-icon" aria-hidden="true" />
              <span>All clear for today</span>
            </div>
          ) : (
            <>
              {overdueTasks.length > 0 && (
                <section className="tray-section">
                  <div className="tray-section-head is-overdue">
                    <span>Overdue</span>
                    <span>{overdueTasks.length}</span>
                  </div>
                  <div className="tray-list">
                    {overdueTasks.map((task) => (
                      <TrayTaskRow
                        key={task.id}
                        task={task}
                        project={task.projectId ? projectById.get(task.projectId) : undefined}
                        overdue
                        current={current}
                      />
                    ))}
                  </div>
                </section>
              )}

              {todayTasks.length > 0 && (
                <section className="tray-section">
                  <div className="tray-section-head">
                    <span>Today</span>
                    <span>{todayTasks.length}</span>
                  </div>
                  <div className="tray-list">
                    {todayTasks.map((task) => (
                      <TrayTaskRow
                        key={task.id}
                        task={task}
                        project={task.projectId ? projectById.get(task.projectId) : undefined}
                        overdue={false}
                        current={current}
                      />
                    ))}
                  </div>
                </section>
              )}

              {dueHabits.length > 0 && (
                <section className="tray-section">
                  <div className="tray-section-head">
                    <span>Habits</span>
                    <span>
                      {habitsDone}/{dueHabits.length}
                    </span>
                  </div>
                  <div className="tray-list">
                    {dueHabits.map(({ habit, done }) => (
                      <TrayHabitRow
                        key={habit.id}
                        habit={habit}
                        done={done}
                        current={current}
                      />
                    ))}
                  </div>
                </section>
              )}
            </>
          )
        ) : notesEmpty ? (
          <div className="tray-empty">
            <NotebookPen className="tray-empty-icon" aria-hidden="true" />
            <span>No notes yet</span>
          </div>
        ) : (
          <>
            {pinnedNotes.length > 0 && (
              <section className="tray-section">
                <div className="tray-section-head">
                  <span>Pinned &amp; Quick Access</span>
                  <span>{pinnedNotes.length}</span>
                </div>
                <div className="tray-list">
                  {pinnedNotes.map((note) => (
                    <TrayNoteRow
                      key={note.id}
                      note={note}
                      notebookColor={
                        note.notebookIds[0] ? notebookColors.get(note.notebookIds[0]) : undefined
                      }
                    />
                  ))}
                </div>
              </section>
            )}

            {recentNotes.length > 0 && (
              <section className="tray-section">
                <div className="tray-section-head">
                  <span>Recent</span>
                  <span>{recentNotes.length}</span>
                </div>
                <div className="tray-list">
                  {recentNotes.map((note) => (
                    <TrayNoteRow
                      key={note.id}
                      note={note}
                      notebookColor={
                        note.notebookIds[0] ? notebookColors.get(note.notebookIds[0]) : undefined
                      }
                    />
                  ))}
                </div>
              </section>
            )}
          </>
        )}
        </div>
      </main>

      <footer className="tray-footer">
        <TabChips className="tray-tabs" role="tablist" aria-label="Menu bar sections" activeKey={tab}>
          <button
            type="button"
            role="tab"
            className="tray-tab"
            aria-selected={tab === 'today'}
            onClick={() => setTab('today')}
          >
            <Calendar aria-hidden="true" />
            <span>Today</span>
            {overdueTasks.length > 0 && <span className="tray-tab-dot" aria-hidden="true" />}
          </button>
          <button
            type="button"
            role="tab"
            className="tray-tab"
            aria-selected={tab === 'notes'}
            onClick={() => setTab('notes')}
          >
            <NotebookPen aria-hidden="true" />
            <span>Notes</span>
          </button>
        </TabChips>

        <AppTooltip label="Settings" instant>
          <button
            type="button"
            className="icon-btn"
            aria-label="Settings"
            onClick={() => void trayOpenMain({ kind: 'settings' })}
          >
            <Settings aria-hidden="true" />
          </button>
        </AppTooltip>
      </footer>
    </div>
  )
}
