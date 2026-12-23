import { PopupChoice } from './MobilePopup'
import MobileCollection from './MobileCollection'
import TaskCheck from './TaskCheck'
import { formatRepeat } from '../projects/repeat'
import { ReminderMark } from '../projects/TaskReminders'
import { reminderAnchor, reminderLabel, taskReminders } from '../projects/reminders'
import { useReminderState } from '../projects/reminderService'
import { formatTime12, repeatShortLabel } from '../projects/SmartDatePicker'
import {
  clockAt,
  displayZone,
  effectiveDueDate,
  subscribeDisplayZone,
} from '../projects/schedule'
import WhenSheet, { DraftDatePicker, separateDeadline, whenText, whenTitles, type WhenView } from './WhenSheet'
import {
  useEffect,
  useRef,
  useState,
  useSyncExternalStore,
  type CSSProperties,
  type HTMLAttributes,
  type ReactNode,
  type Ref,
} from 'react'
import { useBoardDrag } from './useBoardDrag'
import { NewTaskForm } from '../projects/NewTask'
import TabChips from '../components/TabChips'
import { describeFilter, filterGroups, filterOf, isFilterView, newTaskDefaults } from '../projects/filters'
import type { TaskDateView } from './navigation'
import ProjectsTimeline from '../projects/ProjectsTimeline'
import { DateCalendar } from '../components/DateField'
import { when as stamp } from '../projects/stamp'
import {
  ArrowDown,
  ArrowRight,
  ArrowUp,
  Bell,
  Calendar,
  Calendar as CalendarIcon,
  ChevronRight,
  CircleCheck,
  FileText,
  Flag,
  FolderInput,
  Inbox,
  Link2,
  ListTodo,
  MoreVertical,
  Notebook as NotebookIcon,
  Pencil,
  Repeat,
  Target,
  Trash2,
  X,
} from '../icons'
import type { Appearance, Note, Notebook } from '../model'
import { NotebookIconGlyph } from '../notebookIcons'
import ProjectRing from '../projects/ProjectRing'
import {
  createTask,
  deleteTask,
  moveTask,
  reorderTask,
  setTaskStatus,
  toggleTask,
  updateProject,
  updateTask,
  type Notify,
  restoreTask,
} from '../projects/actions'
import MobileTaskTags from './MobileTaskTags'
import TaskChecklist from '../projects/TaskChecklist'
import { checklistProgress } from '../projects/checklist'
import { findTaskMentions } from '../projects/mentions'
import {
  boardColumns,
  bySort,
  daysBetween,
  dueState,
  elapsed,
  formatDate,
  formatRange,
  groupOf,
  health,
  healthLabel,
  sortBetween,
  isOpenProject,
  priorities,
  progress,
  projectStatusLabel,
  projectStatuses,
  summarize,
  taskStatusLabel,
  taskStatusSteps,
  today,
  taskViewGroups,
  taskViewMeta,
  type SummaryPeriod,
  type Priority,
  type Project,
  type ProjectSummary,
  type Task,
  type TaskGroup,
} from '../projects/model'

/** The sheets a project or task screen asks the app to open. */
export type ProjectSheet =
  | {
      kind: 'project-actions' | 'project-status' | 'project-dates' | 'project-notebook'
      id: string
    }
  | {
      kind: 'task-actions' | 'task-status' | 'task-priority' | 'task-project'
      id: string
      /** Opened from a project's list or board, where the order is the person's own. */
      reorder?: boolean
    }
  | {
      kind: 'task-when'
      id: string
      view: WhenView
      /** Opened from the sheet's first page, so Back returns there. */
      inner?: boolean
    }

const liveTasks = (tasks: Task[]) => tasks.filter((t) => t.deletedAt === null)
export const projectName = (id: string | null, projects: Project[]) =>
  id === null || id === 'inbox' ? 'Inbox' : (projects.find((p) => p.id === id)?.name ?? 'Project')
/** Tasks that still need doing, for list counts. */
export const openCount = (tasks: Task[], projectId: string | null) =>
  liveTasks(tasks).filter(
    (t) => t.projectId === projectId && (t.status === 'todo' || t.status === 'doing'),
  ).length

function ProjectRow({
  row,
  onOpen,
  showCounts,
}: {
  row: ProjectSummary
  onOpen: (id: string) => void
  showCounts: boolean
}) {
  const { project } = row
  const range = formatRange(project.startDate, project.endDate)
  const detail = [
    row.progress.total ? `${row.progress.done} of ${row.progress.total} done` : 'No tasks',
    range,
    !isOpenProject(project) && projectStatusLabel(project.status),
  ]
    .filter(Boolean)
    .join(' · ')
  return (
    <button className="mobile-project-row" onClick={() => onOpen(project.id)}>
      <ProjectRing project={project} ratio={row.progress.ratio} className="is-large" />
      <span className="mobile-row-copy">
        <span className="mobile-row-title">{project.name}</span>
        <span className="mobile-row-meta">{detail}</span>
      </span>
      {row.health && row.health !== 'on_track' && (
        <span
          className={`health-dot is-${row.health}`}
          role="img"
          aria-label={healthLabel[row.health]}
        />
      )}
      {showCounts && row.open > 0 && <small className="count">{row.open}</small>}
    </button>
  )
}

export function ProjectList({
  projects,
  tasks,
  ready,
  showCounts,
  layout,
  scrollRef,
  compose,
  onLayout,
  onOpen,
}: {
  projects: Project[]
  tasks: Task[]
  ready: boolean
  showCounts: boolean
  layout: 'list' | 'timeline'
  scrollRef: Ref<HTMLDivElement>
  compose: ReactNode
  onLayout: (layout: 'list' | 'timeline') => void
  onOpen: (id: string) => void
}) {
  const [otherOpen, setOtherOpen] = useState(false)
  const rows = summarize(projects, tasks).sort((a, b) => bySort(a.project, b.project))
  const open = rows.filter((row) => isOpenProject(row.project))
  const other = rows.filter((row) => !isOpenProject(row.project))
  const inbox = openCount(tasks, null)
  return (
    <MobileCollection
      scrollRef={scrollRef}
      compose={compose}
      empty={ready && !rows.length && {
        kind: 'projects',
        title: 'No projects yet',
        help: 'Group related tasks in a project. Other tasks stay in your Inbox.',
      }}
    >
      {rows.length > 0 && (
        <LayoutSwitch
          label="Projects layout"
          value={layout}
          options={[
            { id: 'list', label: 'List' },
            { id: 'timeline', label: 'Timeline' },
          ]}
          onChange={onLayout}
        />
      )}
      {layout === 'timeline' && rows.length > 0 ? (
        <ProjectsTimeline rows={[...open, ...other]} current={today()} onOpen={onOpen} />
      ) : (
        <>
          <button className="mobile-project-row" onClick={() => onOpen('inbox')}>
            <Inbox aria-hidden="true" />
            <span className="mobile-row-copy">
              <span className="mobile-row-title">Inbox</span>
            </span>
            {showCounts && inbox > 0 && <small className="count">{inbox}</small>}
          </button>
          {open.map((row) => (
            <ProjectRow key={row.project.id} row={row} onOpen={onOpen} showCounts={showCounts} />
          ))}
          {other.length > 0 && (
            <>
              <button
                className="mobile-task-group"
                aria-expanded={otherOpen}
                onClick={() => setOtherOpen((value) => !value)}
              >
                <ChevronRight aria-hidden="true" />
                Other projects
                <span className="mobile-group-count">{other.length}</span>
              </button>
              {otherOpen &&
                other.map((row) => (
                  <ProjectRow
                    key={row.project.id}
                    row={row}
                    onOpen={onOpen}
                    showCounts={showCounts}
                  />
                ))}
            </>
          )}
        </>
      )}
    </MobileCollection>
  )
}

function LayoutSwitch<T extends string>({
  label,
  value,
  options,
  onChange,
}: {
  label: string
  value: T
  options: { id: T; label: string }[]
  onChange: (value: T) => void
}) {
  return (
    <TabChips className="mobile-layout-switch" role="group" aria-label={label} activeKey={value}>
      {options.map((option) => (
        <button
          key={option.id}
          aria-pressed={value === option.id}
          onClick={() => onChange(option.id)}
        >
          {option.label}
        </button>
      ))}
    </TabChips>
  )
}

const groupOrder: { id: TaskGroup; label: string }[] = [
  { id: 'doing', label: 'Doing' },
  { id: 'todo', label: 'To do' },
  { id: 'done', label: 'Done' },
]

/** The due day at the end of a row: "Today", "Tomorrow" or the date, with its year only when far off. */
function rowDay(date: string) {
  const days = daysBetween(today(), date)
  return days === 0 ? 'Today' : days === 1 ? 'Tomorrow' : formatDate(date, Math.abs(days) < 180 ? date : undefined)
}
const rowTime = (task: Task) =>
  task.schedule && task.schedule.kind !== 'allDay'
    ? formatTime12(clockAt(task.schedule.start))
    : task.dueTime
      ? formatTime12(task.dueTime)
      : null

function TaskRow({
  task,
  disabled,
  project,
  groupedByDay,
  onOpen,
  onActions,
  className = '',
  style,
  press,
}: {
  task: Task
  disabled: boolean
  project?: string
  groupedByDay?: boolean
  onOpen: (id: string) => void
  onActions: (id: string) => void
  className?: string
  style?: CSSProperties
  /** Handlers that lift the whole row on a long press; without them a long press opens its actions. */
  press?: HTMLAttributes<HTMLDivElement>
}) {
  const open = task.status === 'todo' || task.status === 'doing'
  const priority = task.priority > 0 && priorities.find((p) => p.id === task.priority)?.label
  const due = effectiveDueDate(task)
  const time = open && rowTime(task)
  const tags = open ? (task.tags ?? []) : []
  const repeat = open && task.repeat
  return (
    <div
      className={`mobile-task-row ${className}`}
      data-task-id={task.id}
      data-motion-key={task.id}
      style={style}
      onContextMenu={(event) => {
        event.preventDefault()
        if (!disabled) onActions(task.id)
      }}
      {...press}
    >
      <TaskCheck task={task} disabled={disabled} />
      <button className="mobile-task-label" onClick={() => onOpen(task.id)}>
        <span className="mobile-row-copy">
          <span className={`mobile-row-title is-${task.status}`}>{task.title}</span>
          {task.description && <span className="mobile-row-description">{task.description}</span>}
          {(time || repeat || tags.length > 0 || project) && (
            <span className="mobile-row-meta">
              {project && <span>{project}</span>}
              {time && <span>{time}</span>}
              {repeat && <span>{formatRepeat(repeat)}</span>}
              {tags.map((tag) => (
                <span key={tag}>#{tag}</span>
              ))}
            </span>
          )}
        </span>
        {open && (
          <span className="mobile-row-end">
            {priority && <span className="sr-only">{priority} priority</span>}
            {!!task.checklist?.length && (
              <span aria-label={`${checklistProgress(task).done} of ${task.checklist.length} subtasks done`}>
                {checklistProgress(task).done}/{task.checklist.length}
              </span>
            )}
            {/* Every dated task has the default reminder; only one set by hand is worth a mark. */}
            {task.reminders && <ReminderMark task={task} />}
            {due && !groupedByDay && <span className={`is-${dueState(task)}`}>{rowDay(due)}</span>}
          </span>
        )}
      </button>
      {/* Long-press has no screen reader or Tab route; this appears on focus. */}
      <button
        className="icon-btn mobile-note-actions"
        aria-label={`Actions for ${task.title}`}
        disabled={disabled}
        onClick={() => onActions(task.id)}
      >
        <MoreVertical aria-hidden="true" />
      </button>
    </div>
  )
}

/**
 * One status group's rows. Holding a row lifts it: drag to reorder within the group, or let go in
 * place for its actions, which hold Move up and Move down for keyboards and screen readers.
 */
function TaskGroupRows({
  group,
  tasks,
  disabled,
  onOpen,
  onActions,
}: {
  group: TaskGroup
  tasks: Task[]
  disabled: boolean
  onOpen: (id: string) => void
  onActions: (id: string) => void
}) {
  const list = useRef<HTMLDivElement>(null)
  const drag = useBoardDrag(
    () => list.current,
    (id, { index }) => {
      const task = tasks.find((t) => t.id === id)
      const others = tasks.filter((t) => t.id !== id)
      if (task && index !== tasks.indexOf(task)) reorderTask(task, others[index - 1], others[index])
    },
    onActions,
  )
  const others = tasks.filter((t) => t.id !== drag.id)
  return (
    <div ref={list} className={drag.id ? 'is-lifting' : undefined}>
      <div data-column={group}>
        {tasks.map((task) => {
          const lifted = drag.id === task.id
          const slot = others.indexOf(task)
          const at = drag.target?.index ?? -1
          const drop =
            lifted || at < 0
              ? ''
              : slot === at
                ? 'drop-before'
                : slot === others.length - 1 && at === others.length
                  ? 'drop-after'
                  : ''
          return (
            <TaskRow
              key={task.id}
              task={task}
              disabled={disabled}
              onOpen={onOpen}
              onActions={onActions}
              className={lifted ? 'is-dragging' : drop}
              style={lifted ? { transform: `translateY(${drag.dy}px)` } : undefined}
              press={disabled ? undefined : drag.handle(task.id)}
            />
          )
        })}
      </div>
    </div>
  )
}

/**
 * A project's board: one snap-scrolling column per status. Hold a card to lift it, then drag it
 * within or across columns, or let go in place for its actions; the Status and Move sheets stay as the route without dragging.
 */
function BoardColumns({
  tasks,
  disabled,
  onOpen,
  onActions,
}: {
  tasks: Task[]
  disabled: boolean
  onOpen: (id: string) => void
  onActions: (id: string) => void
}) {
  const board = useRef<HTMLDivElement>(null)
  const column = (id: string) => tasks.filter((t) => groupOf(t) === id).sort(bySort)
  const drag = useBoardDrag(
    () => board.current,
    (id, target) => {
      const task = tasks.find((t) => t.id === id)
      if (!task) return
      const siblings = column(target.column).filter((t) => t.id !== id)
      const before = siblings[target.index - 1]
      const after = siblings[target.index]
      if (target.column === groupOf(task)) {
        if (target.index !== column(target.column).indexOf(task)) reorderTask(task, before, after)
        return
      }
      updateTask(task, {
        status: boardColumns.find((c) => c.id === target.column)!.status,
        sort: sortBetween(before?.sort, after?.sort),
      })
    },
    onActions,
  )
  return (
    <div ref={board} className={`mobile-board ${drag.id ? 'is-lifting' : ''}`}>
      {boardColumns.map((col) => {
        const cards = column(col.id)
        const others = cards.filter((t) => t.id !== drag.id)
        const here = drag.target?.column === col.id
        return (
          <section
            key={col.id}
            className={`mobile-board-column ${here ? 'is-target' : ''}`}
            data-column={col.id}
            aria-label={col.label}
          >
            <h2 className="mobile-task-group">
              {col.label}
              <span className="mobile-group-count">{cards.length}</span>
            </h2>
            {cards.map((task) => {
              const lifted = drag.id === task.id
              const slot = others.indexOf(task)
              const at = here && drag.target ? drag.target.index : -1
              const drop =
                lifted || at < 0
                  ? ''
                  : slot === at
                    ? 'drop-before'
                    : slot === others.length - 1 && at === others.length
                      ? 'drop-after'
                      : ''
              return (
                <TaskRow
                  key={task.id}
                  task={task}
                  disabled={disabled}
                  onOpen={onOpen}
                  onActions={onActions}
                  className={lifted ? 'is-dragging' : drop}
                  style={lifted ? { transform: `translate(${drag.dx}px, ${drag.dy}px)` } : undefined}
                  press={disabled ? undefined : drag.handle(task.id)}
                />
              )
            })}
            {!cards.length && <p className="mobile-sheet-note">No tasks</p>}
          </section>
        )
      })}
    </div>
  )
}

/** One line of facts that opens the project's sheet, over a thin progress line. */
function ProjectHeader({
  project,
  tasks,
  disabled,
  onSheet,
}: {
  project: Project
  tasks: Task[]
  disabled: boolean
  onSheet: (sheet: ProjectSheet) => void
}) {
  const stats = progress(tasks)
  const state = health(project, tasks)
  const time = elapsed(project)
  const range = formatRange(project.startDate, project.endDate)
  return (
    <div className="mobile-project-head">
      <button
        className="mobile-project-facts"
        disabled={disabled}
        aria-description="Project details"
        onClick={() => onSheet({ kind: 'project-actions', id: project.id })}
      >
        <span className={`status-dot is-${project.status}`} aria-hidden="true" />
        <span className="truncate">
          {[projectStatusLabel(project.status), range].filter(Boolean).join(' · ')}
          {state && (
            <>
              {' · '}
              <span className={`mobile-project-health is-${state}`}>{healthLabel[state]}</span>
            </>
          )}
        </span>
        <span className="mobile-project-count">
          {stats.done} of {stats.total} done
        </span>
      </button>
      <div
        className="progress-track"
        role="progressbar"
        aria-label="Tasks done"
        aria-valuemin={0}
        aria-valuemax={stats.total}
        aria-valuenow={stats.done}
        style={
          {
            '--done': `${(stats.ratio ?? 0) * 100}%`,
            '--elapsed': `${(time ?? 0) * 100}%`,
          } as CSSProperties
        }
      >
        <i />
        {time !== null && <b />}
      </div>
    </div>
  )
}

export function ProjectPage({
  id,
  projects,
  tasks,
  ready,
  disabled,
  collapsed,
  layout,
  scrollRef,
  compose,
  onCollapsed,
  onOpenTask,
  onSheet,
}: {
  id: string
  projects: Project[]
  tasks: Task[]
  ready: boolean
  disabled: boolean
  collapsed: TaskGroup[]
  layout: 'list' | 'board'
  scrollRef: Ref<HTMLDivElement>
  compose: ReactNode
  onCollapsed: (collapsed: TaskGroup[]) => void
  onOpenTask: (id: string) => void
  onSheet: (sheet: ProjectSheet) => void
}) {
  const inbox = id === 'inbox'
  const project = inbox ? undefined : projects.find((p) => p.id === id && p.deletedAt === null)
  if (!inbox && !project)
    return (
      <div className="mobile-empty">
        <p>{ready ? 'This project is no longer available.' : 'Opening project…'}</p>
      </div>
    )
  const projectId = project?.id ?? null
  const own = liveTasks(tasks).filter((t) => t.projectId === projectId)
  const groups = groupOrder
    .map((group) => ({
      ...group,
      tasks: own.filter((t) => groupOf(t) === group.id).sort(bySort),
    }))
    .filter((group) => group.tasks.length)
  return (
    <MobileCollection
      scrollRef={scrollRef}
      compose={compose}
      empty={ready && !own.length && {
        kind: 'tasks',
        title: inbox ? 'Your inbox is empty' : 'No tasks yet',
        help: inbox ? 'Tasks without a project appear here.' : 'Add the first task for this project.',
      }}
    >
      {project && (
        <ProjectHeader project={project} tasks={own} disabled={disabled} onSheet={onSheet} />
      )}
      {layout === 'board' && own.length > 0 && (
        <BoardColumns
          tasks={own}
          disabled={disabled}
          onOpen={onOpenTask}
          onActions={(taskId) => onSheet({ kind: 'task-actions', id: taskId, reorder: true })}
        />
      )}
      {layout === 'list' &&
        groups.map((group) => {
          const closed = collapsed.includes(group.id)
          return (
            <section key={group.id} aria-label={group.label}>
              <button
                className="mobile-task-group"
                aria-expanded={!closed}
                onClick={() =>
                  onCollapsed(
                    closed ? collapsed.filter((c) => c !== group.id) : [...collapsed, group.id],
                  )
                }
              >
                <ChevronRight aria-hidden="true" />
                {group.label}
                <span className="mobile-group-count">{group.tasks.length}</span>
              </button>
              {!closed && (
                <TaskGroupRows
                  group={group.id}
                  tasks={group.tasks}
                  disabled={disabled}
                  onOpen={onOpenTask}
                  onActions={(taskId) => onSheet({ kind: 'task-actions', id: taskId, reorder: true })}
                />
              )}
            </section>
          )
        })}
    </MobileCollection>
  )
}

/** What a task added from a page starts with; null where the page can't take new ones. */
export interface AddTaskDefaults {
  projectId: string | null
  dueToday?: boolean
  defaultDue?: string
  tags?: string[]
}
export function addTaskDefaults(
  view: TaskDateView,
  filters: Appearance['taskFilters'],
): AddTaskDefaults | null {
  if (view === 'today' || view === 'next7') return { projectId: null, dueToday: true }
  if (view.startsWith('tag:')) return { projectId: null, tags: [view.slice(4)] }
  const filter = filterOf(filters, view)
  return filter && filter.status !== 'done' ? newTaskDefaults(filter) : null
}

export function AddTaskSheet({
  keyboardOpen,
  defaults,
  onCreated,
  disabled,
  appearance,
  onAppearance,
}: {
  keyboardOpen?: boolean
  defaults: AddTaskDefaults
  onCreated: (task: Task) => void
  disabled: boolean
  appearance: Appearance
  onAppearance: (appearance: Appearance) => void
}) {
  // Focus immediately, but reveal only once Android reports the keyboard edge.
  // A physical keyboard may send input without a visibility event.
  const [waiting, setWaiting] = useState(keyboardOpen === false)
  useEffect(() => {
    if (!waiting) return
    if (keyboardOpen) {
      setWaiting(false)
      return
    }
    const fallback = window.setTimeout(() => setWaiting(false), 900)
    return () => window.clearTimeout(fallback)
  }, [waiting, keyboardOpen])
  return (
    <div
      className="mobile-add-task"
      data-awaiting-keyboard={(waiting && !keyboardOpen) || undefined}
      onInputCapture={waiting ? () => setWaiting(false) : undefined}
    >
      <NewTaskForm
        {...defaults}
        disabled={disabled}
        appearance={appearance}
        onAppearance={onAppearance}
        onCreated={onCreated}
        renderDatePicker={(props) => (
          <div className="mobile-draft-picker">
            <DraftDatePicker {...props} disabled={disabled} />
          </div>
        )}
      />
    </div>
  )
}

/** The smart lists: tasks from every project and the Inbox, grouped by when they matter. */
export function TaskDateList({
  view,
  projects,
  tasks,
  appearance,
  disabled,
  scrollRef,
  compose,
  onOpenTask,
  onSheet,
}: {
  view: TaskDateView
  projects: Project[]
  tasks: Task[]
  appearance: Appearance
  disabled: boolean
  scrollRef: Ref<HTMLDivElement>
  compose: ReactNode
  onOpenTask: (id: string) => void
  onSheet: (sheet: ProjectSheet) => void
}) {
  const [period, setPeriod] = useState<SummaryPeriod>(7)
  const filter = filterOf(appearance.taskFilters, view)
  const listView = isFilterView(view) ? null : view
  const groups = filter
    ? filterGroups(tasks, filter)
    : listView
      ? taskViewGroups(listView, tasks, period)
      : []
  return (
    <MobileCollection
      scrollRef={scrollRef}
      compose={compose}
      empty={!groups.length && {
        kind: view === 'trash' ? 'trash' : filter ? 'search' : 'tasks',
        title: filter
          ? 'No tasks match this filter'
          : listView
            ? taskViewMeta(listView).empty.replace(/\.$/, '')
            : 'This filter is no longer available',
        help: view === 'today'
          ? 'Add a task for today or plan ahead.'
          : view === 'completed'
            ? 'Check off a task to see it here.'
            : undefined,
      }}
    >
      {filter && <p className="mobile-filter-description">{describeFilter(filter, projects)}</p>}
      {view === 'summary' && (
        <TabChips className="mobile-summary-period" role="group" aria-label="Summary period" activeKey={period}>
          <button aria-pressed={period === 7} onClick={() => setPeriod(7)}>
            Last 7 days
          </button>
          <button aria-pressed={period === 30} onClick={() => setPeriod(30)}>
            Last 30 days
          </button>
        </TabChips>
      )}
      {groups.map((group) => (
        <section key={group.id} aria-label={group.label}>
          <h2 className={`mobile-task-group ${group.id === 'overdue' ? 'is-late' : ''}`}>
            {view === 'today' && group.id === 'today'
              ? new Date(today() + 'T12:00:00').toLocaleDateString('en-US', {
                  weekday: 'long', month: 'short', day: 'numeric',
                })
              : group.label}
            <span className="mobile-group-count">{group.tasks.length}</span>
          </h2>
          {group.tasks.map((task) =>
            view === 'trash' ? (
              <div className="mobile-task-row" key={task.id}>
                <span className="mobile-task-label">
                  <span className="mobile-row-copy">
                    <span className="mobile-row-title">{task.title}</span>
                    <span className="mobile-row-meta">
                      <span>{projectName(task.projectId, projects)}</span>
                    </span>
                  </span>
                </span>
                <button
                  className="btn btn-sm"
                  disabled={disabled}
                  onClick={() => restoreTask(task)}
                >
                  Restore
                </button>
              </div>
            ) : (
              <TaskRow
                key={task.id}
                task={task}
                disabled={disabled}
                project={projectName(task.projectId, projects)}
                groupedByDay={(view === 'today' || view === 'next7') && group.id !== 'overdue'}
                onOpen={onOpenTask}
                onActions={(taskId) => onSheet({ kind: 'task-actions', id: taskId })}
              />
            ),
          )}
        </section>
      ))}
    </MobileCollection>
  )
}

/**
 * Text fields keep a draft and save on blur. Android Back can remove a focused field without a
 * blur, and the app can be killed from the background, so leaving the screen and hiding the app
 * save as well.
 */
function useDraft(value: string, commit: (next: string) => void) {
  const [draft, setDraft] = useState(value)
  const latest = useRef({ draft, value, commit })
  latest.current = { draft, value, commit }
  useEffect(() => setDraft(value), [value])
  useEffect(() => {
    const save = () => {
      if (latest.current.draft !== latest.current.value) latest.current.commit(latest.current.draft)
    }
    const hidden = () => {
      if (document.visibilityState === 'hidden') save()
    }
    document.addEventListener('visibilitychange', hidden)
    return () => {
      document.removeEventListener('visibilitychange', hidden)
      save()
    }
  }, [])
  return {
    reset: () => setDraft(value),
    props: {
      value: draft,
      onChange: (event: { target: { value: string } }) => setDraft(event.target.value),
      onBlur: () => {
        if (draft !== value) commit(draft)
      },
    },
  }
}

/** A textarea that grows with its text. */
function useAutoHeight(value: string) {
  const ref = useRef<HTMLTextAreaElement>(null)
  useEffect(() => {
    const element = ref.current
    if (!element) return
    element.style.height = '0'
    element.style.height = `${element.scrollHeight}px`
  }, [value])
  return ref
}

/** Notes that mention the task, refreshed as notes change. */
function MentionedIn({
  taskId,
  notes,
  onOpenNote,
}: {
  taskId: string
  notes: Note[]
  onOpenNote: (id: string) => void
}) {
  const [ids, setIds] = useState<string[] | null>(null)
  const [error, setError] = useState('')
  useEffect(() => {
    let current = true
    const timer = setTimeout(() => {
      findTaskMentions(taskId).then(
        (found) => {
          if (!current) return
          setIds(found)
          setError('')
        },
        (failure) => current && setError(String(failure)),
      )
    }, 300)
    return () => {
      current = false
      clearTimeout(timer)
    }
  }, [taskId, notes])
  const found = (ids ?? [])
    .map((id) => notes.find((note) => note.id === id && !note.trashed))
    .filter((note) => !!note)
  return (
    <>
      <h2 className="mobile-task-heading">
        Mentioned in{found.length > 0 && ` · ${found.length}`}
      </h2>
      {error ? (
        <p role="alert" className="field-error">
          {error}
        </p>
      ) : ids && !found.length ? (
        <p className="mobile-task-hint">Type @ in a note to mention this task.</p>
      ) : (
        found.length > 0 && (
          <div className="mobile-task-props">
            {found.map((note) => (
              <button key={note.id} onClick={() => onOpenNote(note.id)}>
                <FileText aria-hidden="true" />
                <span className="mobile-prop-value">{note.title || 'Untitled note'}</span>
                <ChevronRight aria-hidden="true" className="mobile-prop-chevron" />
              </button>
            ))}
          </div>
        )
      )}
    </>
  )
}

export function TaskPage({
  id,
  projects,
  tasks,
  notes,
  ready,
  disabled,
  scrollRef,
  onOpenNote,
  onSheet,
}: {
  id: string
  projects: Project[]
  tasks: Task[]
  notes: Note[]
  ready: boolean
  disabled: boolean
  scrollRef: Ref<HTMLDivElement>
  onOpenNote: (id: string) => void
  onSheet: (sheet: ProjectSheet) => void
}) {
  const task = tasks.find((t) => t.id === id && t.deletedAt === null)
  if (!task)
    return (
      <div className="mobile-empty">
        <p>{ready ? 'This task is no longer available.' : 'Opening task…'}</p>
      </div>
    )
  return (
    <div className="mobile-project-scroll mobile-task-page" ref={scrollRef}>
      <TaskFields
        key={task.id}
        task={task}
        tasks={tasks}
        projects={projects}
        notes={notes}
        disabled={disabled}
        onOpenNote={onOpenNote}
        onSheet={onSheet}
      />
    </div>
  )
}

function TaskFields({
  task,
  tasks,
  projects,
  notes,
  disabled,
  onOpenNote,
  onSheet,
}: {
  task: Task
  tasks: Task[]
  projects: Project[]
  notes: Note[]
  disabled: boolean
  onOpenNote: (id: string) => void
  onSheet: (sheet: ProjectSheet) => void
}) {
  const title = useDraft(task.title, (next) =>
    next.trim() ? updateTask(task, { title: next.trim() }) : title.reset(),
  )
  const description = useDraft(task.description, (next) => updateTask(task, { description: next }))
  const titleRef = useAutoHeight(title.props.value)
  const descriptionRef = useAutoHeight(description.props.value)
  const { status: permission, snoozes } = useReminderState()
  const step = taskStatusSteps.findIndex((s) => s.id === task.status)
  const next = taskStatusSteps[step + 1]
  const closed = task.status === 'done' || task.status === 'cancelled'
  const priority = priorities.find((p) => p.id === task.priority)!
  const zone = useSyncExternalStore(subscribeDisplayZone, displayZone)
  const when = whenText(task, zone)
  const deadline = separateDeadline(task)
  const due = dueState(task)
  const anchor = reminderAnchor(task, zone)
  const reminders = anchor ? [...taskReminders(task, anchor.kind)].sort((a, b) => a - b) : []
  const snoozed = snoozes.some((s) => s.taskId === task.id && s.until > Date.now())
  const reminderText = snoozed
    ? 'Snoozed'
    : anchor && reminders.length
      ? `${reminderLabel(reminders[0], anchor.kind)}${reminders.length > 1 ? ` +${reminders.length - 1}` : ''}`
      : ''
  const remindersOff =
    reminders.length > 0 && (permission === 'notDetermined' || permission === 'denied')
  const openWhen = (view: WhenView) => onSheet({ kind: 'task-when', id: task.id, view })
  return (
    <>
      <div className="mobile-task-title">
        <TaskCheck task={task} disabled={disabled} />
        <textarea
          ref={titleRef}
          rows={1}
          aria-label="Task title"
          maxLength={500}
          enterKeyHint="done"
          disabled={disabled}
          {...title.props}
          onKeyDown={(event) => {
            if (event.key === 'Enter') {
              event.preventDefault()
              event.currentTarget.blur()
            }
          }}
        />
      </div>
      <div className="mobile-task-fields">
        <label htmlFor="mobile-task-status">
          <Target aria-hidden="true" />
          Status
        </label>
        <span className={`status-split-pill is-${task.status}`}>
          <button
            id="mobile-task-status"
            type="button"
            className="status-split-main"
            aria-label={`Status: ${taskStatusLabel(task.status)}`}
            aria-haspopup="dialog"
            disabled={disabled}
            onClick={() => onSheet({ kind: 'task-status', id: task.id })}
          >
            {taskStatusLabel(task.status)}
          </button>
          {next && (
            <button
              type="button"
              className="status-split-next"
              aria-label={`Next status: ${next.label}`}
              disabled={disabled}
              onClick={() => setTaskStatus(task, next.id)}
            >
              <ArrowRight aria-hidden="true" />
            </button>
          )}
        </span>
        <label htmlFor="mobile-task-priority">
          <Flag aria-hidden="true" />
          Priority
        </label>
        <button
          id="mobile-task-priority"
          type="button"
          className="mobile-task-value"
          data-priority={task.priority}
          aria-label={`Priority: ${priority.label}`}
          aria-haspopup="dialog"
          disabled={disabled}
          onClick={() => onSheet({ kind: 'task-priority', id: task.id })}
        >
          {priority.label}
        </button>
        <label htmlFor="mobile-task-date">
          <Calendar aria-hidden="true" />
          Date
        </label>
        <button
          id="mobile-task-date"
          type="button"
          className={`mobile-task-value ${when ? `is-${due}` : 'is-empty'}`}
          aria-label={when ? `Date: ${when}` : 'Set date'}
          aria-haspopup="dialog"
          disabled={disabled}
          onClick={() => openWhen('main')}
        >
          {when || 'No date'}
        </button>
        {deadline && (
          <button
            type="button"
            className="mobile-task-value is-deadline"
            aria-haspopup="dialog"
            disabled={disabled}
            onClick={() => openWhen('deadline')}
          >
            Deadline {formatDate(deadline)}
          </button>
        )}
        {(!closed || task.repeat) && (
          <>
            <label htmlFor="mobile-task-repeat">
              <Repeat aria-hidden="true" />
              Repeat
            </label>
            <button
              id="mobile-task-repeat"
              type="button"
              className={`mobile-task-value${task.repeat ? '' : ' is-empty'}`}
              aria-label={task.repeat ? `Repeat: ${formatRepeat(task.repeat)}` : 'Set repeat'}
              aria-haspopup="dialog"
              disabled={disabled || closed}
              onClick={() => openWhen('repeat')}
            >
              {repeatShortLabel(task.repeat ?? null) ?? 'Never'}
            </button>
          </>
        )}
        <label htmlFor="mobile-task-reminders">
          <Bell aria-hidden="true" />
          Reminders
        </label>
        <button
          id="mobile-task-reminders"
          type="button"
          className={`mobile-task-value${reminderText && !remindersOff ? '' : ' is-empty'}`}
          aria-label={
            reminderText
              ? `Reminders: ${reminderText}${remindersOff ? ', notifications are off' : ''}`
              : 'Set reminders'
          }
          aria-haspopup="dialog"
          disabled={disabled}
          onClick={() => openWhen('reminders')}
        >
          {remindersOff ? 'Alerts off' : reminderText || 'None'}
        </button>
        <MobileTaskTags task={task} tasks={tasks} disabled={disabled} />
      </div>
      {task.startDate && (
        <p className="mobile-task-start">Starts {formatDate(task.startDate)}</p>
      )}
      <TaskChecklist task={task} disabled={disabled} headingClassName="mobile-task-heading" />
      <label className="mobile-task-heading" htmlFor="mobile-task-description">
        Notes
      </label>
      <textarea
        id="mobile-task-description"
        ref={descriptionRef}
        className="field mobile-task-description"
        placeholder="Add details"
        maxLength={10_000}
        disabled={disabled}
        {...description.props}
      />
      <MentionedIn taskId={task.id} notes={notes} onOpenNote={onOpenNote} />
      <p className="mobile-detail-footer">
        Created {stamp(task.created)} · Edited {stamp(task.updated)}
      </p>
    </>
  )
}
function DateFields({
  fields,
  disabled,
  error,
}: {
  fields: { label: string; value: string | null; set: (value: string | null) => void }[]
  disabled: boolean
  error?: string
}) {
  const [active, setActive] = useState(0)
  const field = fields[active]
  return (
    <div className="mobile-date-fields">
      {fields.map((entry, index) => {
        const text = entry.value ? formatDate(entry.value) : 'No date'
        return (
          <div key={entry.label}>
            <span>{entry.label}</span>
            <button
              type="button"
              className="field date-field"
              aria-label={`${entry.label} date: ${text}`}
              aria-expanded={index === active}
              disabled={disabled}
              onClick={() => setActive(index)}
            >
              <CalendarIcon aria-hidden="true" />
              <span className={entry.value ? undefined : 'date-field-empty'}>{text}</span>
            </button>
            <button
              type="button"
              className="btn btn-plain btn-sm"
              disabled={disabled || !entry.value}
              aria-label={`Clear ${entry.label.toLocaleLowerCase()} date`}
              onClick={() => entry.set(null)}
            >
              Clear
            </button>
          </div>
        )
      })}
      <div
        className="date-picker is-inline"
        role="group"
        aria-label={`${field.label} calendar`}
        inert={disabled || undefined}
      >
        <DateCalendar value={field.value} onChange={field.set} />
        <div className="date-field-footer">
          <button type="button" className="date-today" onClick={() => field.set(today())}>
            Today
          </button>
        </div>
      </div>
      {error && (
        <p role="alert" className="field-error">
          {error}
        </p>
      )}
    </div>
  )
}

function ProjectDates({ project, disabled }: { project: Project; disabled: boolean }) {
  const [start, setStart] = useState(project.startDate)
  const [end, setEnd] = useState(project.endDate)
  const invalid = !!start && !!end && end < start
  useEffect(() => {
    if (!invalid && (start !== project.startDate || end !== project.endDate))
      updateProject(project, { startDate: start, endDate: end })
  }, [start, end, invalid])
  return (
    <DateFields
      disabled={disabled}
      error={invalid ? 'The end date is before the start date.' : undefined}
      fields={[
        { label: 'Start', value: start, set: setStart },
        { label: 'End', value: end, set: setEnd },
      ]}
    />
  )
}

export const projectSheetTitle = (sheet: ProjectSheet, project?: Project, task?: Task) =>
  ({
    'project-actions': project?.name ?? 'Project',
    'project-status': 'Project status',
    'project-dates': 'Project dates',
    'project-notebook': 'Notebook',
    'task-actions': task?.title ?? 'Task',
    'task-status': 'Status',
    'task-priority': 'Priority',
    'task-project': 'Move to project',
    'task-when': whenTitles[sheet.kind === 'task-when' ? sheet.view : 'main'],
  })[sheet.kind]

/** Menu choices and scheduling forms for a project or task. */
export function ProjectSheetBody({
  sheet,
  projects,
  tasks,
  notebooks,
  disabled,
  notify,
  onSheet,
  onClose,
  onEditProject,
  onDeleteProject,
  onOpenNotebook,
  onCopyTaskLink,
  onDeletedTask,
}: {
  sheet: ProjectSheet
  projects: Project[]
  tasks: Task[]
  notebooks: Notebook[]
  disabled: boolean
  notify: Notify
  onSheet: (sheet: ProjectSheet) => void
  onClose: () => void
  onEditProject: (project: Project) => void
  onDeleteProject: (project: Project) => void
  onOpenNotebook: (id: string) => void
  onCopyTaskLink: (id: string) => void
  onDeletedTask: (id: string) => void
}) {
  if (sheet.kind.startsWith('project-')) {
    const project = projects.find((p) => p.id === sheet.id && p.deletedAt === null)
    if (!project) return <p className="mobile-sheet-note">This project is no longer available.</p>
    const notebook = notebooks.find((book) => book.id === project.notebookId)
    switch (sheet.kind) {
      case 'project-actions':
        return (
          <>
            {project.description && <p className="mobile-sheet-note">{project.description}</p>}
            <button disabled={disabled} onClick={() => onEditProject(project)}>
              <Pencil aria-hidden="true" />
              Edit project
            </button>
            <button
              disabled={disabled}
              onClick={() => onSheet({ kind: 'project-status', id: project.id })}
            >
              <CircleCheck aria-hidden="true" />
              Status
              <span className="mobile-sheet-value">{projectStatusLabel(project.status)}</span>
            </button>
            <button
              disabled={disabled}
              onClick={() => onSheet({ kind: 'project-dates', id: project.id })}
            >
              <Calendar aria-hidden="true" />
              Dates
              <span className="mobile-sheet-value">{formatRange(project.startDate, project.endDate) || 'None'}</span>
            </button>
            <button
              disabled={disabled}
              onClick={() => onSheet({ kind: 'project-notebook', id: project.id })}
            >
              <NotebookIcon aria-hidden="true" />
              Notebook
              <span className="mobile-sheet-value">{notebook?.name ?? 'None'}</span>
            </button>
            <button className="danger" disabled={disabled} onClick={() => onDeleteProject(project)}>
              <Trash2 aria-hidden="true" />
              Delete project
            </button>
          </>
        )
      case 'project-status':
        return (
          <>
            {projectStatuses.map((status) => (
              <PopupChoice
                key={status.id}
                selected={project.status === status.id}
                disabled={disabled}
                onClick={() => updateProject(project, { status: status.id })}
              >
                <span className={`status-dot is-${status.id}`} aria-hidden="true" />
                {status.label}
              </PopupChoice>
            ))}
          </>
        )
      case 'project-dates':
        return <ProjectDates project={project} disabled={disabled} />
      case 'project-notebook':
        return (
          <>
            {notebook && (
              <button disabled={disabled} onClick={() => onOpenNotebook(notebook.id)}>
                <NotebookIconGlyph icon={notebook.icon} color={notebook.color} aria-hidden />
                Open {notebook.name}
              </button>
            )}
            <PopupChoice
              selected={!project.notebookId}
              disabled={disabled}
              onClick={() => updateProject(project, { notebookId: null })}
            >
              <X aria-hidden="true" />
              No notebook
            </PopupChoice>
            {notebooks.map((book) => (
              <PopupChoice
                key={book.id}
                selected={project.notebookId === book.id}
                disabled={disabled}
                onClick={() => updateProject(project, { notebookId: book.id })}
              >
                <NotebookIconGlyph icon={book.icon} color={book.color} aria-hidden />
                <span className="truncate">{book.name}</span>
              </PopupChoice>
            ))}
          </>
        )
    }
  }
  const task = tasks.find((t) => t.id === sheet.id && t.deletedAt === null)
  if (!task) return <p className="mobile-sheet-note">This task is no longer available.</p>
  switch (sheet.kind) {
    case 'task-actions': {
      // Moving within the status group, as Alt+Up and Alt+Down do on desktop.
      const siblings = sheet.reorder
        ? liveTasks(tasks)
            .filter((t) => t.projectId === task.projectId && groupOf(t) === groupOf(task))
            .sort(bySort)
        : []
      const at = siblings.findIndex((t) => t.id === task.id)
      return (
        <>
          <button
            disabled={disabled}
            onClick={() => {
              toggleTask(task)
              onClose()
            }}
          >
            <CircleCheck aria-hidden="true" />
            {task.status === 'done' ? 'Reopen' : 'Complete'}
          </button>
          <button disabled={disabled} onClick={() => onSheet({ kind: 'task-status', id: task.id })}>
            <ListTodo aria-hidden="true" />
            Status
          </button>
          <button
            disabled={disabled}
            onClick={() => onSheet({ kind: 'task-priority', id: task.id })}
          >
            <Flag aria-hidden="true" />
            Priority
          </button>
          <button disabled={disabled} onClick={() => onSheet({ kind: 'task-when', id: task.id, view: 'main' })}>
            <Calendar aria-hidden="true" />
            Date & time
          </button>
          <button
            disabled={disabled}
            onClick={() => onSheet({ kind: 'task-project', id: task.id })}
          >
            <FolderInput aria-hidden="true" />
            Move to project
          </button>
          {sheet.reorder && siblings.length > 1 && (
            <>
              <button
                disabled={disabled || at < 1}
                onClick={() => reorderTask(task, siblings[at - 2], siblings[at - 1])}
              >
                <ArrowUp aria-hidden="true" />
                Move up
              </button>
              <button
                disabled={disabled || at < 0 || at >= siblings.length - 1}
                onClick={() => reorderTask(task, siblings[at + 1], siblings[at + 2])}
              >
                <ArrowDown aria-hidden="true" />
                Move down
              </button>
            </>
          )}
          <button
            disabled={disabled}
            onClick={() => {
              onCopyTaskLink(task.id)
              onClose()
            }}
          >
            <Link2 aria-hidden="true" />
            Copy task link
          </button>
          <button
            className="danger"
            disabled={disabled}
            onClick={() => {
              deleteTask(task, notify)
              onClose()
              onDeletedTask(task.id)
            }}
          >
            <Trash2 aria-hidden="true" />
            Delete task
          </button>
        </>
      )
    }
    case 'task-status':
      return (
        <>
          {taskStatusSteps.map((status) => (
            <PopupChoice
              key={status.id}
              selected={task.status === status.id}
              disabled={disabled}
              onClick={() => setTaskStatus(task, status.id)}
            >
              <span className={`status-menu-ring is-${status.id}`} aria-hidden="true" />
              {status.label}
            </PopupChoice>
          ))}
        </>
      )
    case 'task-priority':
      return (
        <>
          {priorities.map((priority) => (
            <PopupChoice
              key={priority.id}
              selected={task.priority === priority.id}
              disabled={disabled}
              onClick={() => updateTask(task, { priority: priority.id as Priority })}
            >
              <Flag aria-hidden="true" filled={priority.id > 0} data-priority={priority.id} />
              {priority.label}
            </PopupChoice>
          ))}
        </>
      )
    case 'task-project':
      return (
        <>
          <PopupChoice
            selected={task.projectId === null}
            disabled={disabled}
            onClick={() => {
              if (task.projectId !== null) moveTask(task, null)
            }}
          >
            <Inbox aria-hidden="true" />
            Inbox
          </PopupChoice>
          {projects
            .filter((p) => p.deletedAt === null)
            .sort(bySort)
            .map((project) => (
              <PopupChoice
                key={project.id}
                selected={task.projectId === project.id}
                disabled={disabled}
                onClick={() => {
                  if (task.projectId !== project.id) moveTask(task, project.id)
                }}
              >
                <ProjectRing project={project} ratio={null} />
                {project.name}
              </PopupChoice>
            ))}
        </>
      )
    case 'task-when':
      return (
        <WhenSheet
          task={task}
          view={sheet.view}
          disabled={disabled}
          onView={(view) => onSheet({ kind: 'task-when', id: task.id, view, inner: view !== 'main' })}
        />
      )
  }
  return null
}
