import RepeatEditor from '../projects/RepeatEditor'
import { useTaskToggle } from '../projects/useTaskToggle'
import { formatRepeat } from '../projects/repeat'
import ScheduleEditor from '../projects/ScheduleEditor'
import TaskReminders, { ReminderMark } from '../projects/TaskReminders'
import { effectiveDueDate, schedulePatch } from '../projects/schedule'
import { projectStore } from '../projects/store'
import {
  useEffect,
  useRef,
  useState,
  type CSSProperties,
  type HTMLAttributes,
  type KeyboardEvent,
  type ReactNode,
  type Ref,
} from 'react'
import { useBoardDrag } from './useBoardDrag'
import { useTouchReorder } from './useTouchReorder'
import { NewTaskForm } from '../projects/NewTask'
import TabChips from '../components/TabChips'
import { describeFilter, filterGroups, filterOf, isFilterView, newTaskDefaults } from '../projects/filters'
import type { TaskDateView } from './navigation'
import ProjectsTimeline from '../projects/ProjectsTimeline'
import { DateCalendar } from '../components/DateField'
import { when } from '../projects/stamp'
import {
  ArrowDown,
  ArrowUp,
  Calendar,
  Calendar as CalendarIcon,
  Check,
  ChevronDown,
  ChevronRight,
  CircleCheck,
  FileText,
  Flag,
  FolderInput,
  GripVertical,
  Inbox,
  Link2,
  ListTodo,
  MoreVertical,
  Notebook as NotebookIcon,
  Pencil,
  Trash2,
} from '../icons'
import type { Appearance, Note, Notebook } from '../model'
import { notebookColorValue } from '../notebookColors'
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
import TaskTagsEditor from '../projects/TaskTags'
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
  formatTaskTiming,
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
  taskStatuses,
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
      kind: 'task-actions' | 'task-status' | 'task-priority' | 'task-project' | 'task-dates'
      id: string
      /** Opened from a project's list or board, where the order is the person's own. */
      reorder?: boolean
    }

const liveTasks = (tasks: Task[]) => tasks.filter((t) => t.deletedAt === null)
export const projectName = (id: string | null, projects: Project[]) =>
  id === null || id === 'inbox' ? 'Inbox' : (projects.find((p) => p.id === id)?.name ?? 'Project')
/** Tasks that still need doing, for drawer and list counts. */
export const openCount = (tasks: Task[], projectId: string | null) =>
  liveTasks(tasks).filter(
    (t) => t.projectId === projectId && (t.status === 'todo' || t.status === 'doing'),
  ).length

function TaskCheck({ task, disabled }: { task: Task; disabled: boolean }) {
  const { status, ticking, toggle } = useTaskToggle(task)
  const done = status === 'done'
  return (
    <button
      type="button"
      className={`task-check is-${status}${ticking ? ' is-ticking' : ''}`}
      role="checkbox"
      aria-checked={done ? true : status === 'doing' ? 'mixed' : false}
      aria-label={done ? `Reopen “${task.title}”` : `Complete “${task.title}”`}
      disabled={disabled}
      onClick={(event) => toggle(event.shiftKey)}
    >
      {done && <Check aria-hidden="true" />}
    </button>
  )
}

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
  onLayout,
  onOpen,
}: {
  projects: Project[]
  tasks: Task[]
  ready: boolean
  showCounts: boolean
  layout: 'list' | 'timeline'
  scrollRef: Ref<HTMLDivElement>
  onLayout: (layout: 'list' | 'timeline') => void
  onOpen: (id: string) => void
}) {
  const [otherOpen, setOtherOpen] = useState(false)
  const rows = summarize(projects, tasks).sort((a, b) => bySort(a.project, b.project))
  const open = rows.filter((row) => isOpenProject(row.project))
  const other = rows.filter((row) => !isOpenProject(row.project))
  const inbox = openCount(tasks, null)
  return (
    <div className="mobile-project-scroll" ref={scrollRef}>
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
          {ready && !rows.length && (
            <div className="mobile-empty">
              <ListTodo aria-hidden="true" className="mobile-empty-icon" />
              <h2>No projects yet</h2>
              <p>Tap the plus to start one. Tasks without a project go in the Inbox.</p>
            </div>
          )}
          {other.length > 0 && (
            <>
              <button
                className="mobile-task-group"
                aria-expanded={otherOpen}
                onClick={() => setOtherOpen((value) => !value)}
              >
                {otherOpen ? (
                  <ChevronDown aria-hidden="true" />
                ) : (
                  <ChevronRight aria-hidden="true" />
                )}
                Other projects · {other.length}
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
    </div>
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

function TaskRow({
  task,
  disabled,
  project,
  onOpen,
  onActions,
  className = '',
  style,
  grip,
  press,
}: {
  task: Task
  disabled: boolean
  project?: string
  onOpen: (id: string) => void
  onActions: (id: string) => void
  className?: string
  style?: CSSProperties
  /** The reorder grip, last in the row. */
  grip?: ReactNode
  /** Handlers that lift the whole row on a long press (board cards). */
  press?: HTMLAttributes<HTMLDivElement>
}) {
  const priority = priorities.find((p) => p.id === task.priority)
  return (
    <div className={`mobile-task-row ${className}`} data-task-id={task.id} style={style} {...press}>
      <TaskCheck task={task} disabled={disabled} />
      <button className="mobile-task-label" onClick={() => onOpen(task.id)}>
        <span className={`mobile-row-title is-${task.status}`}>{task.title}</span>
        {(effectiveDueDate(task) ||
          task.schedule ||
          task.repeat ||
          task.priority > 0 ||
          task.tags?.length ||
          task.checklist?.length ||
          project) && (
          <span className="mobile-row-meta">
            {(effectiveDueDate(task) || task.schedule) && (
              <span className={`is-${dueState(task)}`}>
                {formatTaskTiming(task)}
                <ReminderMark task={task} />
              </span>
            )}
            {task.repeat && <span>{formatRepeat(task.repeat)}</span>}
            {!!task.checklist?.length && (
              <span aria-label={`${checklistProgress(task).done} of ${task.checklist.length} subtasks done`}>
                {checklistProgress(task).done}/{task.checklist.length}
              </span>
            )}
            {task.priority > 0 && <span>{priority?.label}</span>}
            {task.tags?.map((tag) => (
              <span key={tag}>#{tag}</span>
            ))}
            {project && <span>{project}</span>}
          </span>
        )}
      </button>
      <button
        className="icon-btn"
        aria-label={`Actions for ${task.title}`}
        disabled={disabled}
        onClick={() => onActions(task.id)}
      >
        <MoreVertical aria-hidden="true" />
      </button>
      {grip}
    </div>
  )
}

/**
 * One status group's rows. With two or more, each has a grip: drag it to reorder, or press
 * Up and Down on it. The grip alone captures touches, so the list still scrolls.
 */
function TaskGroupRows({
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
  const list = useRef<HTMLDivElement>(null)
  const reorder = useTouchReorder(
    () => [...(list.current?.querySelectorAll<HTMLElement>('[data-task-id]') ?? [])],
    (id, index) => {
      const task = tasks.find((t) => t.id === id)
      const others = tasks.filter((t) => t.id !== id)
      if (task && index !== tasks.indexOf(task)) reorderTask(task, others[index - 1], others[index])
    },
  )
  const others = tasks.filter((t) => t.id !== reorder.id)
  const focusGrip = (id: string) =>
    requestAnimationFrame(() =>
      list.current?.querySelector<HTMLElement>(`[data-task-id="${id}"] .mobile-drag-handle`)?.focus(),
    )
  return (
    <div ref={list}>
      {tasks.map((task, at) => {
        const dragging = reorder.id === task.id
        const slot = others.indexOf(task)
        const drop =
          reorder.id === null || dragging
            ? ''
            : slot === reorder.index
              ? 'drop-before'
              : slot === others.length - 1 && reorder.index === others.length
                ? 'drop-after'
                : ''
        const nudge = (event: KeyboardEvent<HTMLButtonElement>) => {
          const to = event.key === 'ArrowUp' ? at - 1 : event.key === 'ArrowDown' ? at + 1 : at
          if (to === at || to < 0 || to >= tasks.length) return
          event.preventDefault()
          const rest = tasks.filter((t) => t.id !== task.id)
          reorderTask(task, rest[to - 1], rest[to])
          focusGrip(task.id)
        }
        return (
          <TaskRow
            key={task.id}
            task={task}
            disabled={disabled}
            onOpen={onOpen}
            onActions={onActions}
            className={dragging ? 'is-dragging' : drop}
            style={dragging ? { transform: `translateY(${reorder.offset}px)` } : undefined}
            grip={
              tasks.length > 1 && (
                <button
                  className="icon-btn mobile-drag-handle"
                  aria-label={`Reorder ${task.title}`}
                  aria-description="Drag, or press Up or Down arrow, to move"
                  disabled={disabled}
                  onKeyDown={nudge}
                  {...reorder.handle(task.id)}
                >
                  <GripVertical aria-hidden="true" />
                </button>
              )
            }
          />
        )
      })}
    </div>
  )
}

/**
 * A project's board: one snap-scrolling column per status. Hold a card to lift it, then drag it
 * within or across columns; the Status and Move sheets stay as the route without dragging.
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
              {col.label} · {cards.length}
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

function ProjectHeader({
  project,
  tasks,
  notebook,
  disabled,
  onSheet,
}: {
  project: Project
  tasks: Task[]
  notebook?: Notebook
  disabled: boolean
  onSheet: (sheet: ProjectSheet) => void
}) {
  const stats = progress(tasks)
  const state = health(project, tasks)
  const time = elapsed(project)
  const range = formatRange(project.startDate, project.endDate)
  return (
    <div className="mobile-project-head">
      <h1>{project.name}</h1>
      {project.description && <p>{project.description}</p>}
      <div className="mobile-project-pills">
        <button
          className="mobile-pill"
          disabled={disabled}
          onClick={() => onSheet({ kind: 'project-status', id: project.id })}
        >
          <span className={`status-dot is-${project.status}`} aria-hidden="true" />
          {projectStatusLabel(project.status)}
        </button>
        <button
          className="mobile-pill"
          disabled={disabled}
          onClick={() => onSheet({ kind: 'project-dates', id: project.id })}
        >
          <Calendar aria-hidden="true" />
          {range || 'Add dates'}
        </button>
        <button
          className="mobile-pill"
          disabled={disabled}
          onClick={() => onSheet({ kind: 'project-notebook', id: project.id })}
        >
          <NotebookIcon
            aria-hidden="true"
            style={notebook ? { color: notebookColorValue(notebook.color) } : undefined}
          />
          {notebook?.name ?? 'Notebook'}
        </button>
      </div>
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
      <div className="mobile-project-progress">
        <span>
          <strong>
            {stats.done} of {stats.total}
          </strong>{' '}
          done
        </span>
        {state && (
          <span className={`project-health is-${state}`}>
            <span className={`health-dot is-${state}`} aria-hidden="true" />
            {healthLabel[state]}
          </span>
        )}
      </div>
    </div>
  )
}

export function ProjectPage({
  id,
  projects,
  tasks,
  notebooks,
  appearance,
  ready,
  disabled,
  collapsed,
  layout,
  scrollRef,
  onAppearance,
  onCollapsed,
  onLayout,
  onOpenTask,
  onSheet,
}: {
  id: string
  projects: Project[]
  tasks: Task[]
  notebooks: Notebook[]
  appearance: Appearance
  ready: boolean
  disabled: boolean
  collapsed: TaskGroup[]
  layout: 'list' | 'board'
  scrollRef: Ref<HTMLDivElement>
  onAppearance: (appearance: Appearance) => void
  onCollapsed: (collapsed: TaskGroup[]) => void
  onLayout: (layout: 'list' | 'board') => void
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
    <div className="mobile-project-scroll" ref={scrollRef}>
      {project ? (
        <ProjectHeader
          project={project}
          tasks={own}
          notebook={notebooks.find((book) => book.id === project.notebookId)}
          disabled={disabled}
          onSheet={onSheet}
        />
      ) : (
        <div className="mobile-project-head">
          <h1>Inbox</h1>
        </div>
      )}
      <LayoutSwitch
        label="Task layout"
        value={layout}
        options={[
          { id: 'list', label: 'List' },
          { id: 'board', label: 'Board' },
        ]}
        onChange={onLayout}
      />
      <NewTaskForm
        projectId={projectId}
        disabled={disabled}
        appearance={appearance}
        onAppearance={onAppearance}
      />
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
                {closed ? <ChevronRight aria-hidden="true" /> : <ChevronDown aria-hidden="true" />}
                {group.label} · {group.tasks.length}
              </button>
              {!closed && (
                <TaskGroupRows
                  tasks={group.tasks}
                  disabled={disabled}
                  onOpen={onOpenTask}
                  onActions={(taskId) => onSheet({ kind: 'task-actions', id: taskId, reorder: true })}
                />
              )}
            </section>
          )
        })}
      {ready && !own.length && (
        <p className="mobile-sheet-note mobile-project-empty">No tasks yet.</p>
      )}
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
  onAppearance,
  onOpenTask,
  onSheet,
}: {
  view: TaskDateView
  projects: Project[]
  tasks: Task[]
  appearance: Appearance
  disabled: boolean
  scrollRef: Ref<HTMLDivElement>
  onAppearance: (appearance: Appearance) => void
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
  const defaults = filter && newTaskDefaults(filter)
  return (
    <div className="mobile-project-scroll" ref={scrollRef}>
      {filter && <p className="mobile-filter-description">{describeFilter(filter, projects)}</p>}
      {filter && defaults && filter.status !== 'done' && (
        <NewTaskForm
          key={filter.id}
          projectId={defaults.projectId}
          disabled={disabled}
          dueToday={defaults.dueToday}
          tags={defaults.tags}
          appearance={appearance}
          onAppearance={onAppearance}
        />
      )}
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
      {view.startsWith('tag:') && (
        <NewTaskForm
          key={view}
          projectId={null}
          disabled={disabled}
          tags={[view.slice(4)]}
          appearance={appearance}
          onAppearance={onAppearance}
        />
      )}
      {(view === 'today' || view === 'next7') && (
        <NewTaskForm
          projectId={null}
          disabled={disabled}
          dueToday
          appearance={appearance}
          onAppearance={onAppearance}
        />
      )}
      {groups.map((group) => (
        <section key={group.id} aria-label={group.label}>
          <h2 className={`mobile-task-group ${group.id === 'overdue' ? 'is-late' : ''}`}>
            {group.label} · {group.tasks.length}
          </h2>
          {group.tasks.map((task) =>
            view === 'trash' ? (
              <div className="mobile-task-row" key={task.id}>
                <span className="mobile-task-label">
                  <span className="mobile-row-title">{task.title}</span>
                  <span className="mobile-row-meta">
                    <span>{projectName(task.projectId, projects)}</span>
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
                onOpen={onOpenTask}
                onActions={(taskId) => onSheet({ kind: 'task-actions', id: taskId })}
              />
            ),
          )}
        </section>
      ))}
      {!groups.length && (
        <p className="mobile-sheet-note mobile-project-empty">
          {filter
            ? 'No tasks match this filter.'
            : listView
              ? taskViewMeta(listView).empty
              : 'This filter is no longer available.'}
        </p>
      )}
    </div>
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
  projects,
  notes,
  disabled,
  onOpenNote,
  onSheet,
}: {
  task: Task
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
  const due = dueState(task)
  const prop = (label: string, value: ReactNode, kind: ProjectSheet['kind']) => (
    <button disabled={disabled} onClick={() => onSheet({ kind, id: task.id } as ProjectSheet)}>
      <span className="mobile-prop-key">{label}</span>
      <span className="mobile-prop-value">{value}</span>
      <ChevronRight aria-hidden="true" className="mobile-prop-chevron" />
    </button>
  )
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
      <div className="mobile-task-props">
        {prop(
          'Status',
          <>
            <span className={`status-dot is-${statusDot(task)}`} aria-hidden="true" />
            {taskStatusLabel(task.status)}
          </>,
          'task-status',
        )}
        {prop('Priority', priorities.find((p) => p.id === task.priority)?.label, 'task-priority')}
        {prop('Project', projectName(task.projectId, projects), 'task-project')}
        {task.startDate && prop('Start', formatDate(task.startDate), 'task-dates')}
        {prop(
          'Due',
          effectiveDueDate(task) ? <span className={`is-${due}`}>{dueLabel(task)}</span> : 'None',
          'task-dates',
        )}
      </div>
      {task.dueTime && (
        <div className="mobile-legacy-time">
          <label htmlFor="mobile-task-due-time">Legacy due time</label>
          <input
            id="mobile-task-due-time"
            type="time"
            className="field"
            value={task.dueTime}
            disabled={disabled || !task.dueDate}
            onChange={(event) => updateTask(task, { dueTime: event.target.value || null })}
          />
        </div>
      )}
      <h3 className="mobile-task-heading">Tags</h3>
      <TaskTagsEditor id="mobile-task-tags" task={task} disabled={disabled} />
      <TaskChecklist task={task} disabled={disabled} headingClassName="mobile-task-heading" />
      <h3 className="mobile-task-heading">Repeat</h3>
      <RepeatEditor
        task={task}
        disabled={disabled || task.status === 'done' || task.status === 'cancelled'}
      />
      <h3 className="mobile-task-heading">Work schedule</h3>
      <ScheduleEditor
        schedule={task.schedule}
        disabled={disabled}
        onSave={async (schedule) => {
          const current =
            projectStore.getSnapshot().tasks.find((entry) => entry.id === task.id) ?? task
          await projectStore.save({ tasks: [{ ...current, ...schedulePatch(current, schedule) }] })
        }}
      />
      {task.schedule && (
        <label className="schedule-link">
          <input
            type="checkbox"
            checked={!!task.dueLinked}
            disabled={disabled}
            onChange={(event) =>
              updateTask(
                task,
                event.target.checked
                  ? { dueLinked: true, dueDate: null, dueTime: null }
                  : { dueLinked: false, dueDate: effectiveDueDate(task) },
              )
            }
          />
          Due day follows schedule
        </label>
      )}
      <h3 className="mobile-task-heading">Reminders</h3>
      <TaskReminders task={task} disabled={disabled} />
      <label className="mobile-task-heading" htmlFor="mobile-task-description">
        Description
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
        Created {when(task.created)} · Edited {when(task.updated)}
      </p>
    </>
  )
}
const statusDot = (task: Task) =>
  task.status === 'doing' ? 'active' : task.status === 'todo' ? 'planned' : task.status
function dueLabel(task: Task) {
  const days = daysBetween(today(), effectiveDueDate(task)!)
  const when =
    days === 0
      ? 'today'
      : days === 1
        ? 'tomorrow'
        : days > 0
          ? `in ${days} days`
          : `${-days} ${days === -1 ? 'day' : 'days'} late`
  return task.status === 'done' || task.status === 'cancelled'
    ? formatDate(effectiveDueDate(task)!)
    : `${formatDate(effectiveDueDate(task)!)} · ${when}`
}

function Choice({
  selected,
  disabled,
  onClick,
  children,
}: {
  selected: boolean
  disabled: boolean
  onClick: () => void
  children: ReactNode
}) {
  return (
    <button aria-pressed={selected} className="mobile-choice" disabled={disabled} onClick={onClick}>
      {children}
      {selected && <Check aria-hidden="true" className="mobile-choice-check" />}
    </button>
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
    'task-dates': 'Dates',
  })[sheet.kind]

/** The contents of a project or task bottom sheet. */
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
            </button>
            <button
              disabled={disabled}
              onClick={() => onSheet({ kind: 'project-dates', id: project.id })}
            >
              <Calendar aria-hidden="true" />
              Dates
            </button>
            <button
              disabled={disabled}
              onClick={() => onSheet({ kind: 'project-notebook', id: project.id })}
            >
              <NotebookIcon aria-hidden="true" />
              Notebook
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
              <Choice
                key={status.id}
                selected={project.status === status.id}
                disabled={disabled}
                onClick={() => {
                  updateProject(project, { status: status.id })
                  onClose()
                }}
              >
                <span className={`status-dot is-${status.id}`} aria-hidden="true" />
                {status.label}
              </Choice>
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
                <NotebookIcon aria-hidden="true" />
                Open {notebook.name}
              </button>
            )}
            <Choice
              selected={!project.notebookId}
              disabled={disabled}
              onClick={() => {
                updateProject(project, { notebookId: null })
                onClose()
              }}
            >
              No notebook
            </Choice>
            {notebooks.map((book) => (
              <Choice
                key={book.id}
                selected={project.notebookId === book.id}
                disabled={disabled}
                onClick={() => {
                  updateProject(project, { notebookId: book.id })
                  onClose()
                }}
              >
                {book.name}
              </Choice>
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
          <button disabled={disabled} onClick={() => onSheet({ kind: 'task-dates', id: task.id })}>
            <Calendar aria-hidden="true" />
            Dates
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
          {taskStatuses.map((status) => (
            <Choice
              key={status.id}
              selected={task.status === status.id}
              disabled={disabled}
              onClick={() => {
                setTaskStatus(task, status.id)
                onClose()
              }}
            >
              {status.label}
            </Choice>
          ))}
        </>
      )
    case 'task-priority':
      return (
        <>
          {priorities.map((priority) => (
            <Choice
              key={priority.id}
              selected={task.priority === priority.id}
              disabled={disabled}
              onClick={() => {
                updateTask(task, { priority: priority.id as Priority })
                onClose()
              }}
            >
              {priority.label}
            </Choice>
          ))}
        </>
      )
    case 'task-project':
      return (
        <>
          <Choice
            selected={task.projectId === null}
            disabled={disabled}
            onClick={() => {
              if (task.projectId !== null) moveTask(task, null)
              onClose()
            }}
          >
            Inbox
          </Choice>
          {projects
            .filter((p) => p.deletedAt === null)
            .sort(bySort)
            .map((project) => (
              <Choice
                key={project.id}
                selected={task.projectId === project.id}
                disabled={disabled}
                onClick={() => {
                  if (task.projectId !== project.id) moveTask(task, project.id)
                  onClose()
                }}
              >
                {project.name}
              </Choice>
            ))}
        </>
      )
    case 'task-dates':
      return (
        <DateFields
          disabled={disabled}
          fields={[
            {
              label: 'Due',
              value: effectiveDueDate(task),
              set: (dueDate) => updateTask(task, { dueDate }),
            },
            {
              label: 'Start',
              value: task.startDate,
              set: (startDate) => updateTask(task, { startDate }),
            },
          ]}
        />
      )
  }
  return null
}
