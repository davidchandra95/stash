import HabitsPane from '../habits/HabitsPane'
import ActivityPane from '../activity/ActivityPane'
import {
  useEffect,
  useRef,
  useState,
  type CSSProperties,
  type KeyboardEvent,
  type ReactNode,
} from 'react'
import * as Dropdown from '@radix-ui/react-dropdown-menu'
import * as Context from '@radix-ui/react-context-menu'
import AppTooltip from '../components/AppTooltip'
import TabChips from '../components/TabChips'
import { motion, useAnimatedItems } from '../motion'
import { TaskRowsMotion, useTaskToggle } from './useTaskToggle'
import { trackApp, useApp, useBlocked } from '../app/context'
import { holdDragCursor } from '../dragCursor'
import { createTaskDragGhost, scrollContainerAtEdge, type TaskDragGhost } from './taskDrag'
import { notebookColorValue } from '../notebookColors'
import {
  Calendar,
  Check,
  ChevronDown,
  ChevronRight,
  CircleCheck,
  Ellipsis,
  FileText,
  FolderInput,
  Inbox,
  Link2,
  Notebook,
  Pencil,
  Trash2,
} from '../icons'
import ProjectRing from './ProjectRing'
import {
  CalendarSplitProvider,
  CalendarSplitToggle,
  ResizableCalendarSplit,
  useCalendarSplit,
  type TaskListDropTarget,
} from './CalendarSplit'
import ResizableTaskDetail from './ResizableTaskDetail'
import TaskCalendar from './TaskCalendar'
import TaskBoard from './TaskBoard'
import ProjectsOverview from './ProjectsOverview'
import TaskDateView, { isDateView, taskViewOf } from './TaskDateView'
import { filterOf, isFilterView } from './filters'
import NewTask from './NewTask'
import TaskRow from './TaskRow'
import {
  boardColumns,
  bySort,
  formatRange,
  groupOf,
  health,
  healthLabel,
  priorities,
  progress,
  projectStatuses,
  sortBetween,
  taskStatuses,
  today,
  type Project,
  type Task,
  type TaskGroup,
  taskViewMeta,
} from './model'
import {
  deleteTask,
  moveTask,
  reorderTask,
  saveTaskSchedule,
  setTaskStatus,
  toggleTask,
  toggleTaskDoing,
  updateProject,
  updateTask,
} from './actions'

const groups: { id: TaskGroup; label: string }[] = [
  { id: 'doing', label: 'Doing' },
  { id: 'todo', label: 'To do' },
  { id: 'done', label: 'Done' },
]

export function TaskCheckbox({ task, disabled }: { task: Task; disabled?: boolean }) {
  const { status, ticking, toggle } = useTaskToggle(task)
  const done = status === 'done'
  return (
    <button
      type="button"
      className={`task-check is-${status}${ticking ? ' is-ticking' : ''}`}
      data-priority={task.priority}
      role="checkbox"
      aria-checked={done ? true : status === 'doing' ? 'mixed' : false}
      aria-label={done ? `Reopen “${task.title}”` : `Complete “${task.title}”`}
      disabled={disabled}
      onClick={(event) => {
        event.stopPropagation()
        toggle(event.shiftKey)
      }}
      onPointerDown={(event) => event.stopPropagation()}
    >
      {done && <Check aria-hidden="true" />}
    </button>
  )
}

export function PriorityBars({ priority }: { priority: number }) {
  return (
    <span className="priority-bars" data-priority={priority} aria-hidden="true">
      <i />
      <i />
      <i />
    </span>
  )
}

export default trackApp(function ProjectPane() {
  const app = useApp()
  const blocked = useBlocked()
  const { projects, tasks } = app.projects
  const overview = app.projectView === 'all'
  const inbox = app.projectView === 'inbox'
  const calendar = app.projectView === 'tasks:calendar'
  const habits = app.projectView === 'habits'
  const activity = app.projectView === 'activity'
  const project =
    inbox || overview
      ? undefined
      : projects.find((p) => p.id === app.projectView && p.deletedAt === null)
  const dateView = isDateView(app.projectView) ? app.projectView : null
  const filter = filterOf(app.appearance.taskFilters, app.projectView)
  const dateViewName = dateView && !isFilterView(dateView) ? taskViewOf(dateView) : null
  const supportsSplit =
    !calendar &&
    !habits &&
    !activity &&
    !overview &&
    dateViewName !== 'summary' &&
    dateViewName !== 'completed' &&
    dateViewName !== 'trash'
  const splitOpen = supportsSplit && app.calendarSplit
  const missing =
    (!inbox && !overview && !dateView && !calendar && !habits && !activity && !project) ||
    (isFilterView(app.projectView) && !filter)

  useEffect(() => {
    // The project was deleted (here or by undoing its creation): fall back to the Inbox.
    if (missing && app.projects.ready) app.setProjectView('inbox')
  }, [missing, app.projects.ready])

  const projectId = project?.id ?? null
  const own = tasks.filter((t) => t.deletedAt === null && t.projectId === projectId).sort(bySort)
  const selected = (
    dateView || calendar || splitOpen ? tasks.filter((t) => t.deletedAt === null) : own
  ).find((t) => t.id === app.selectedTaskId)

  const splitCalendar = splitOpen ? (
    <TaskCalendar
      tasks={tasks}
      projects={projects}
      disabled={blocked}
      selectedId={app.selectedTaskId}
      onSelect={app.setSelectedTaskId}
      notify={app.setProjectNotice}
      split
      onCloseSplit={() => app.setCalendarSplit(false)}
    />
  ) : null

  const actions = (
    <div className="project-actions">
      <TabChips role="group" aria-label="Task layout" activeKey={app.projectLayout}>
        <button
          aria-pressed={app.projectLayout === 'list'}
          onClick={() => app.setProjectLayout('list')}
        >
          List
        </button>
        <button
          aria-pressed={app.projectLayout === 'board'}
          onClick={() => app.setProjectLayout('board')}
        >
          Board
        </button>
      </TabChips>
      <CalendarSplitToggle />
      {project && <ProjectMenu project={project} />}
    </div>
  )
  if (habits) return <HabitsPane />
  if (activity) return <ActivityPane />
  if (calendar)
    return (
      <section
        className={`project-pane ${selected ? 'has-detail' : ''}`}
        aria-label="Calendar"
        data-pane="project"
      >
        <div className="project-main">
          <TaskCalendar
            tasks={tasks}
            projects={projects}
            disabled={blocked}
            selectedId={app.selectedTaskId}
            onSelect={app.setSelectedTaskId}
            notify={app.setProjectNotice}
          />
        </div>
        <ResizableTaskDetail task={selected} />
      </section>
    )
  if (dateView)
    return (
      <CalendarSplitProvider open={splitOpen} setOpen={app.setCalendarSplit}>
        <section
          className={`project-pane${splitOpen ? ' has-calendar-split' : ''}${selected ? ' has-detail' : ''}`}
          aria-label={
            isFilterView(dateView)
              ? (filter?.name ?? 'Filter')
              : taskViewMeta(taskViewOf(dateView)).label
          }
          data-pane="project"
        >
          <div className="project-main">
            <TaskDateView view={dateView} />
          </div>
          {supportsSplit && (
            <ResizableCalendarSplit open={splitOpen}>{splitCalendar}</ResizableCalendarSplit>
          )}
          <ResizableTaskDetail task={selected} />
        </section>
      </CalendarSplitProvider>
    )
  if (overview)
    return (
      <section className="project-pane" aria-label="Projects" data-pane="project">
        <div className="project-main">
          <ProjectsOverview />
        </div>
      </section>
    )
  return (
    <CalendarSplitProvider open={splitOpen} setOpen={app.setCalendarSplit}>
      <section
        className={`project-pane${splitOpen ? ' has-calendar-split' : ''}${selected ? ' has-detail' : ''}`}
        aria-label={project ? project.name : 'Inbox'}
        data-pane="project"
      >
        <div className="project-main">
          {project ? (
            <ProjectHeader
              project={project}
              tasks={own}
              actions={actions}
              centered={app.projectLayout === 'list' && !splitOpen}
            />
          ) : (
            <InboxHeader
              openCount={own.filter((t) => t.status === 'todo' || t.status === 'doing').length}
              actions={actions}
              centered={app.projectLayout === 'list' && !splitOpen}
            />
          )}
          {app.projectLayout === 'board' ? (
            <div key={`board-wrap-${projectId ?? 'inbox'}`} className="task-scroll board-scroll panel-reveal">
              <NewTask key={`new-${projectId ?? 'inbox'}`} projectId={projectId} disabled={blocked} />
              <TaskBoard key={`board-${projectId ?? 'inbox'}`} tasks={own} disabled={blocked} />
            </div>
          ) : (
            <TaskList
              key={projectId ?? 'inbox'}
              projectId={projectId}
              tasks={own}
              disabled={blocked}
              centered={!splitOpen}
            />
          )}
        </div>
        <ResizableCalendarSplit open={splitOpen}>{splitCalendar}</ResizableCalendarSplit>
        <ResizableTaskDetail task={selected} />
      </section>
    </CalendarSplitProvider>
  )
})

function InboxHeader({
  openCount,
  actions,
  centered,
}: {
  openCount: number
  actions: ReactNode
  centered: boolean
}) {
  return (
    <header className={`project-header${centered ? ' is-centered' : ''}`}>
      <div className="project-header-inner">
        <div className="project-title">
          <Inbox aria-hidden="true" />
          <h1>Inbox</h1>
          <span className="project-header-pill tabular">{openCount} open</span>
          {actions}
        </div>
        <p className="project-description">Tasks that don’t belong to a project yet.</p>
      </div>
    </header>
  )
}

function ProjectHeader({
  project,
  tasks,
  actions,
  centered,
}: {
  project: Project
  tasks: Task[]
  actions: ReactNode
  centered: boolean
}) {
  const app = useApp()
  const blocked = useBlocked()
  const current = today()
  const stats = progress(tasks)
  const projectHealth = health(project, tasks, current)
  const notebook = app.notebooks.find((book) => book.id === project.notebookId)
  const range = formatRange(project.startDate, project.endDate, current)
  const color = notebookColorValue(project.color)
  return (
    <header className={`project-header${centered ? ' is-centered' : ''}`}>
      <div className="project-header-inner">
        <div className="project-title">
        <ProjectRing project={project} ratio={stats.ratio} className="is-large" />
        <h1>{project.name}</h1>
        {projectHealth ? (
          <span className={`health-badge is-${projectHealth}`}>
            <span className={`health-dot is-${projectHealth}`} aria-hidden="true" />
            {healthLabel[projectHealth]}
          </span>
        ) : project.status === 'planned' ? (
          <span className="health-badge is-planned">Planned</span>
        ) : null}
        {actions}
      </div>
      {project.description && <p className="project-description">{project.description}</p>}
      <div className="project-props">
        <Dropdown.Root>
          <Dropdown.Trigger asChild>
            <button className="project-pill" disabled={blocked} aria-label="Project status">
              <span className={`status-dot is-${project.status}`} aria-hidden="true" />
              {projectStatuses.find((s) => s.id === project.status)?.label}
              <ChevronDown aria-hidden="true" className="ui-icon project-pill-chevron" />
            </button>
          </Dropdown.Trigger>
          <Dropdown.Portal>
            <Dropdown.Content className="menu" align="start" sideOffset={4} collisionPadding={8}>
              <Dropdown.RadioGroup
                value={project.status}
                onValueChange={(status) =>
                  updateProject(project, { status: status as Project['status'] })
                }
              >
                {projectStatuses.map((status) => (
                  <Dropdown.RadioItem key={status.id} value={status.id} className="menu-item">
                    <span className="menu-check">
                      <Dropdown.ItemIndicator>
                        <Check aria-hidden="true" />
                      </Dropdown.ItemIndicator>
                    </span>
                    <span className="menu-text">{status.label}</span>
                  </Dropdown.RadioItem>
                ))}
              </Dropdown.RadioGroup>
            </Dropdown.Content>
          </Dropdown.Portal>
        </Dropdown.Root>
        <button
          className="project-pill"
          disabled={blocked}
          onClick={() => app.setProjectEditing(project)}
        >
          <Calendar aria-hidden="true" />
          {range || <span className="project-pill-empty">Add dates</span>}
        </button>
        {notebook && (
          <button
            className="project-pill is-link"
            disabled={blocked}
            style={{ '--link-color': notebookColorValue(notebook.color) } as CSSProperties}
            onClick={() => {
              app.setNoteList(true)
              app.navigate(`book:${notebook.id}`)
            }}
          >
            <Notebook aria-hidden="true" />
            {notebook.name}
          </button>
        )}
        {stats.total > 0 && (
          <span
            className="project-pill project-progress-pill"
            aria-label={`${stats.done} of ${stats.total} tasks done`}
          >
            <span
              className="progress-track"
              aria-hidden="true"
              style={
                {
                  '--done': `${(stats.ratio ?? 0) * 100}%`,
                  '--track-color': color,
                } as CSSProperties
              }
            >
              <i />
            </span>
            <span className="tabular">
              {stats.done}/{stats.total} done
            </span>
          </span>
        )}
      </div>
      </div>
    </header>
  )
}

function ProjectMenu({ project }: { project: Project }) {
  const app = useApp()
  const blocked = useBlocked()
  return (
    <Dropdown.Root>
      <AppTooltip instant label="Project actions" disabled={blocked}>
        <Dropdown.Trigger asChild>
          <button className="icon-btn" aria-label="Project actions" disabled={blocked}>
            <Ellipsis aria-hidden="true" />
          </button>
        </Dropdown.Trigger>
      </AppTooltip>
      <Dropdown.Portal>
        <Dropdown.Content className="menu" align="end" sideOffset={4} collisionPadding={8}>
          <Dropdown.Item className="menu-item" onSelect={() => app.setProjectEditing(project)}>
            <Pencil aria-hidden="true" className="ui-icon menu-icon" />
            <span className="menu-text">Edit project…</span>
          </Dropdown.Item>
          <Dropdown.Separator className="menu-separator" />
          <Dropdown.Item
            className="menu-item is-danger"
            onSelect={() => app.setProjectToDelete(project)}
          >
            <Trash2 aria-hidden="true" className="ui-icon menu-icon" />
            <span className="menu-text">Delete project…</span>
          </Dropdown.Item>
        </Dropdown.Content>
      </Dropdown.Portal>
    </Dropdown.Root>
  )
}

type Drag = {
  id: string
  sourceGroup: TaskGroup
  targetGroup: TaskGroup | null
  startX: number
  startY: number
  index: number
  active: boolean
  overCalendar?: boolean
}

type ExternalDrop = {
  taskId: string
  targetGroup: TaskGroup | null
  index: number
  unschedule: boolean
}

function TaskList({
  projectId,
  tasks,
  disabled,
  centered = true,
}: {
  projectId: string | null
  tasks: Task[]
  disabled: boolean
  centered?: boolean
}) {
  const app = useApp()
  const splitCtx = useCalendarSplit()
  const [collapsed, setCollapsed] = useState<Record<TaskGroup, boolean>>({
    doing: false,
    todo: false,
    done: true,
  })
  const [drag, setDrag] = useState<Drag | null>(null)
  const [externalDrop, setExternalDrop] = useState<ExternalDrop | null>(null)
  const dragSourceRef = useRef<HTMLElement | null>(null)
  const listRef = useRef<HTMLDivElement>(null)
  const scrollRef = useRef<HTMLDivElement>(null)
  const unscheduleRef = useRef<HTMLDivElement>(null)
  const animateRows = useAnimatedItems(
    listRef,
    '[data-motion-key]',
    projectId ?? '',
    motion.reorder,
  )
  const beforeChange = () => animateRows()
  const suppressClick = useRef(false)
  const byGroup = (group: TaskGroup) => tasks.filter((t) => groupOf(t) === group)
  const visible = groups.flatMap((g) => (collapsed[g.id] ? [] : byGroup(g.id)))
  const selectedId = app.selectedTaskId

  const focusRow = (id: string) =>
    requestAnimationFrame(() =>
      listRef.current?.querySelector<HTMLElement>(`[data-task-id="${id}"]`)?.focus(),
    )
  const select = (task: Task | undefined) => {
    if (!task) return
    app.setSelectedTaskId(task.id)
    focusRow(task.id)
  }
  const onKeyDown = (event: KeyboardEvent<HTMLDivElement>, task: Task) => {
    const index = visible.findIndex((t) => t.id === task.id)
    const siblings = byGroup(groupOf(task))
    const at = siblings.findIndex((t) => t.id === task.id)
    if (event.altKey && (event.key === 'ArrowUp' || event.key === 'ArrowDown')) {
      event.preventDefault()
      if (event.key === 'ArrowUp' && at > 0) {
        animateRows()
        reorderTask(task, siblings[at - 2], siblings[at - 1])
      }
      if (event.key === 'ArrowDown' && at < siblings.length - 1) {
        animateRows()
        reorderTask(task, siblings[at + 1], siblings[at + 2])
      }
      focusRow(task.id)
    } else if (event.key === 'ArrowUp') {
      event.preventDefault()
      select(visible[index - 1])
    } else if (event.key === 'ArrowDown') {
      event.preventDefault()
      select(visible[index + 1])
    } else if (event.key === ' ') {
      event.preventDefault()
      animateRows()
      if (event.shiftKey) toggleTaskDoing(task)
      else toggleTask(task)
    } else if (event.key === 'Enter') {
      event.preventDefault()
      app.setSelectedTaskId(task.id)
    } else if (event.key === 'Escape') {
      app.setSelectedTaskId(null)
    } else if (event.key === 'Backspace' || event.key === 'Delete') {
      event.preventDefault()
      const next = visible[index + 1] ?? visible[index - 1]
      animateRows()
      deleteTask(task, app.setProjectNotice)
      if (selectedId === task.id) app.setSelectedTaskId(next?.id ?? null)
      if (next) focusRow(next.id)
    }
  }

  const resolveGroupDrop = (clientY: number, excludeId: string) => {
    const sections = [
      ...(listRef.current?.querySelectorAll<HTMLElement>('[data-status-group]') ?? []),
    ]
    if (!sections.length) return { group: 'todo' as TaskGroup, index: 0 }

    let matched = sections.find((el) => {
      const rect = el.getBoundingClientRect()
      return clientY >= rect.top && clientY <= rect.bottom
    })
    if (!matched) {
      const firstRect = sections[0].getBoundingClientRect()
      const lastRect = sections[sections.length - 1].getBoundingClientRect()
      if (clientY < firstRect.top) matched = sections[0]
      else if (clientY > lastRect.bottom) matched = sections[sections.length - 1]
      else {
        matched = sections.reduce((best, el) => {
          const bestDist = Math.abs(best.getBoundingClientRect().top - clientY)
          const elDist = Math.abs(el.getBoundingClientRect().top - clientY)
          return elDist < bestDist ? el : best
        })
      }
    }
    const group = (matched.dataset.statusGroup as TaskGroup) ?? 'todo'
    const others = [...matched.querySelectorAll<HTMLElement>('[data-task-id]')].filter(
      (row) => row.dataset.taskId !== excludeId,
    )
    const index = others.filter((row) => {
      const rect = row.getBoundingClientRect()
      return clientY > rect.top + rect.height / 2
    }).length
    return { group, index }
  }

  // Register this list as a drop target when the calendar split is open.
  const listDropHandlers = useRef<TaskListDropTarget>({
    contains: () => false,
    preview: () => {},
    clear: () => {},
    drop: () => false,
    edgeScroll: () => false,
  })
  listDropHandlers.current = {
    contains: (x, y) => {
      const box = scrollRef.current?.getBoundingClientRect()
      if (!box || disabled) return false
      return x >= box.left && x <= box.right && y >= box.top && y <= box.bottom
    },
    preview: (task, x, y) => {
      const zone = unscheduleRef.current?.getBoundingClientRect()
      if (zone && x >= zone.left && x <= zone.right && y >= zone.top && y <= zone.bottom) {
        setExternalDrop((old) =>
          old?.taskId === task.id && old.unschedule
            ? old
            : { taskId: task.id, targetGroup: null, index: 0, unschedule: true },
        )
        return
      }
      const { group, index } = resolveGroupDrop(y, task.id)
      setExternalDrop((old) =>
        old?.taskId === task.id &&
        !old.unschedule &&
        old.targetGroup === group &&
        old.index === index
          ? old
          : { taskId: task.id, targetGroup: group, index, unschedule: false },
      )
    },
    clear: () => setExternalDrop(null),
    drop: (task, x, y) => {
      setExternalDrop(null)
      if (disabled) return false
      const zone = unscheduleRef.current?.getBoundingClientRect()
      if (zone && x >= zone.left && x <= zone.right && y >= zone.top && y <= zone.bottom) {
        void saveTaskSchedule(task, null, app.setProjectNotice)
        return true
      }
      const { group, index } = resolveGroupDrop(y, task.id)
      const status = boardColumns.find((c) => c.id === group)!.status
      const siblings = byGroup(group).filter((t) => t.id !== task.id)
      const sort = sortBetween(siblings[index - 1]?.sort, siblings[index]?.sort)
      const movedProject = task.projectId !== projectId
      animateRows()
      if (movedProject) {
        const previousProjectId = task.projectId
        const previousStatus = task.status
        const previousSort = task.sort
        const targetName =
          (projectId && app.projects.projects.find((p) => p.id === projectId)?.name) || 'Inbox'
        updateTask(task, { projectId, status, sort })
        app.setProjectNotice({
          message: `Moved “${task.title}” to`,
          emphasis: targetName,
          undo: () =>
            updateTask(task, {
              projectId: previousProjectId,
              status: previousStatus,
              sort: previousSort,
            }),
        })
      } else if (group === groupOf(task)) {
        reorderTask(task, siblings[index - 1], siblings[index])
      } else {
        updateTask(task, { status, sort })
      }
      return true
    },
    edgeScroll: (x, y) => scrollContainerAtEdge(scrollRef.current, x, y, 'y'),
  }
  useEffect(() => {
    if (!splitCtx) return
    const target = {
      contains: (x: number, y: number) => listDropHandlers.current.contains(x, y),
      preview: (task: Task, x: number, y: number) => listDropHandlers.current.preview(task, x, y),
      clear: () => listDropHandlers.current.clear(),
      drop: (task: Task, x: number, y: number) => listDropHandlers.current.drop(task, x, y),
      edgeScroll: (x: number, y: number) => listDropHandlers.current.edgeScroll(x, y),
    }
    splitCtx.listRef.current = target
    return () => {
      if (splitCtx.listRef.current === target) splitCtx.listRef.current = null
    }
  }, [splitCtx])

  // Dragging reorders within a group, moves across status groups, or schedules onto the calendar split.
  useEffect(() => {
    if (!drag) return
    let ghost: TaskDragGhost | null = null
    let releaseCursor: (() => void) | null = null
    let active = drag.active
    let targetGroup: TaskGroup | null = drag.targetGroup
    let targetIndex = drag.index
    let overCalendar = false
    let cancelled = false
    let lastPoint = { x: drag.startX, y: drag.startY }
    let calScrollFrame = 0
    const draggedTask = tasks.find((t) => t.id === drag.id)

    const stopCalScroll = () => {
      if (calScrollFrame) {
        cancelAnimationFrame(calScrollFrame)
        calScrollFrame = 0
      }
    }

    const tickCalScroll = () => {
      const calDrop = splitCtx?.calendarRef.current
      if (overCalendar && calDrop && draggedTask) {
        if (calDrop.edgeScroll(lastPoint.y)) {
          calDrop.preview(draggedTask, lastPoint.x, lastPoint.y)
        }
        calScrollFrame = requestAnimationFrame(tickCalScroll)
      } else {
        calScrollFrame = 0
      }
    }

    const cleanup = () => {
      stopCalScroll()
      splitCtx?.calendarRef.current?.clear()
      ghost?.remove()
      ghost = null
      releaseCursor?.()
      releaseCursor = null
    }

    const move = (event: PointerEvent) => {
      lastPoint = { x: event.clientX, y: event.clientY }
      if (!active) {
        if (Math.hypot(event.clientX - drag.startX, event.clientY - drag.startY) < 6) return
        active = true
        releaseCursor = holdDragCursor()
        if (dragSourceRef.current) {
          ghost = createTaskDragGhost(
            dragSourceRef.current,
            event.clientX,
            event.clientY,
            'row',
            drag.startX,
            drag.startY,
          )
        }
      }
      ghost?.move(event.clientX, event.clientY)
      const calDrop = splitCtx?.calendarRef.current
      const inCal = !!(draggedTask && calDrop?.contains(event.clientX, event.clientY))
      if (inCal && calDrop && draggedTask) {
        if (!overCalendar) {
          overCalendar = true
          ghost?.setOverTarget?.(true)
          if (!calScrollFrame) calScrollFrame = requestAnimationFrame(tickCalScroll)
        }
        calDrop.preview(draggedTask, event.clientX, event.clientY)
        targetGroup = null
        setDrag((old) =>
          old && (old.active !== true || !old.overCalendar || old.targetGroup !== null)
            ? { ...old, active: true, overCalendar: true, targetGroup: null }
            : old,
        )
        return
      }
      if (overCalendar) {
        overCalendar = false
        stopCalScroll()
        calDrop?.clear()
        ghost?.setOverTarget?.(false)
      }
      scrollContainerAtEdge(scrollRef.current, event.clientX, event.clientY, 'y')
      const resolved = resolveGroupDrop(event.clientY, drag.id)
      targetGroup = resolved.group
      targetIndex = resolved.index
      setDrag((old) =>
        old &&
        (old.active !== true ||
          old.overCalendar ||
          old.targetGroup !== targetGroup ||
          old.index !== targetIndex)
          ? { ...old, active: true, overCalendar: false, targetGroup, index: targetIndex }
          : old,
      )
    }

    const onKey = (event: globalThis.KeyboardEvent) => {
      if (event.key !== 'Escape') return
      event.preventDefault()
      cancelled = true
      cleanup()
      setDrag(null)
    }

    const up = (event: PointerEvent) => {
      const calDrop = splitCtx?.calendarRef.current
      const dropInCalendar =
        active &&
        !cancelled &&
        !!draggedTask &&
        !!calDrop?.contains(event.clientX, event.clientY)
      cleanup()
      if (active && !cancelled) {
        suppressClick.current = true
        if (dropInCalendar && calDrop && draggedTask) {
          calDrop.drop(draggedTask, event.clientX, event.clientY)
        } else if (targetGroup) {
          const siblings = byGroup(targetGroup).filter((t) => t.id !== drag.id)
          if (draggedTask) {
            animateRows()
            if (targetGroup === drag.sourceGroup) {
              reorderTask(draggedTask, siblings[targetIndex - 1], siblings[targetIndex])
            } else {
              const status = boardColumns.find((c) => c.id === targetGroup)!.status
              updateTask(draggedTask, {
                status,
                sort: sortBetween(siblings[targetIndex - 1]?.sort, siblings[targetIndex]?.sort),
              })
            }
          }
        }
      }
      setDrag(null)
    }

    window.addEventListener('pointermove', move)
    window.addEventListener('pointerup', up)
    window.addEventListener('pointercancel', up)
    window.addEventListener('keydown', onKey, true)
    return () => {
      cleanup()
      window.removeEventListener('pointermove', move)
      window.removeEventListener('pointerup', up)
      window.removeEventListener('pointercancel', up)
      window.removeEventListener('keydown', onKey, true)
    }
  }, [drag?.id])

  const activeDropGroup =
    drag?.active && !drag.overCalendar
      ? drag.targetGroup
      : externalDrop && !externalDrop.unschedule
        ? externalDrop.targetGroup
        : null
  const activeDropIndex =
    drag?.active && !drag.overCalendar
      ? drag.index
      : externalDrop && !externalDrop.unschedule
        ? externalDrop.index
        : -1
  const activeDropTaskId =
    drag?.active && !drag.overCalendar ? drag.id : (externalDrop?.taskId ?? null)

  const row = (task: Task, position: number) => {
    const group = groupOf(task)
    const indicator =
      activeDropGroup === group && activeDropTaskId !== task.id
        ? byGroup(group)
            .filter((t) => t.id !== activeDropTaskId)
            .findIndex((t) => t.id === task.id) === activeDropIndex
        : false
    return (
      <TaskRow
        key={task.id}
        task={task}
        selected={selectedId === task.id}
        disabled={disabled}
        tabIndex={selectedId === task.id || (!selectedId && position === 0) ? 0 : -1}
        dragging={!!(drag?.active && drag.id === task.id)}
        dropBefore={indicator}
        dataGroup={group}
        onSelect={() => {
          if (suppressClick.current) {
            suppressClick.current = false
            return
          }
          app.setSelectedTaskId(task.id)
        }}
        onDragPointerDown={(event, rowEl) => {
          dragSourceRef.current = rowEl
          setDrag({
            id: task.id,
            sourceGroup: group,
            targetGroup: group,
            startX: event.clientX,
            startY: event.clientY,
            index: 0,
            active: false,
          })
        }}
        onKeyDown={(event) => onKeyDown(event, task)}
      />
    )
  }

  const endIndicator = (group: TaskGroup) =>
    activeDropGroup === group &&
    activeDropIndex === byGroup(group).filter((t) => t.id !== activeDropTaskId).length

  const showUnscheduleZone =
    !!splitCtx?.externalDragTask &&
    (!!splitCtx.externalDragTask.schedule || !!splitCtx.externalDragTask.dueTime)

  return (
    <TaskRowsMotion.Provider value={beforeChange}>
      <div className={`task-scroll${centered ? ' is-centered' : ''} panel-reveal`} ref={scrollRef}>
        <div className="task-scroll-inner">
        {showUnscheduleZone && (
          <div
            ref={unscheduleRef}
            className={`task-unschedule-zone${externalDrop?.unschedule ? ' is-active' : ''}`}
            role="status"
          >
            Drop here to unschedule
          </div>
        )}
        <NewTask projectId={projectId} disabled={disabled} />
        <div className="task-list" ref={listRef} role="listbox" aria-label="Tasks">
          {groups.map((group) => {
            const items = byGroup(group.id)
            if (!items.length && activeDropGroup !== group.id) return null
            const open = !collapsed[group.id]
            const isDropTarget = activeDropGroup === group.id
            return (
              <div
                role="group"
                aria-label={group.label}
                key={group.id}
                data-status-group={group.id}
                className={`task-group${isDropTarget ? ' is-drop-target' : ''}`}
              >
                <button
                  type="button"
                  className={`task-group-header is-${group.id}`}
                  aria-expanded={open}
                  onClick={() =>
                    setCollapsed((prev) => ({ ...prev, [group.id]: !prev[group.id] }))
                  }
                >
                  {open ? <ChevronDown aria-hidden="true" /> : <ChevronRight aria-hidden="true" />}
                  <span>{group.label}</span>
                  <span className="count group-count">{items.length}</span>
                </button>
                {open && items.map((task) => row(task, visible.indexOf(task)))}
                {open && endIndicator(group.id) && <div className="drop-end" />}
              </div>
            )
          })}
          {!tasks.length && (
            <p className="task-empty">
              {projectId ? 'No tasks yet. Add the first one above.' : 'Nothing in the Inbox.'}
            </p>
          )}
        </div>
        </div>
      </div>
    </TaskRowsMotion.Provider>
  )
}

export function TaskMenu({
  task,
  disabled,
  children,
}: {
  task: Task
  disabled: boolean
  children: React.ReactElement
}) {
  const app = useApp()
  const projects = app.projects.projects.filter(
    (p) => p.deletedAt === null && p.id !== task.projectId,
  )
  return (
    <Context.Root>
      <Context.Trigger asChild disabled={disabled}>
        {children}
      </Context.Trigger>
      <Context.Portal>
        <Context.Content className="menu" collisionPadding={8}>
          <Context.Item className="menu-item" onSelect={() => toggleTask(task)}>
            <CircleCheck aria-hidden="true" className="ui-icon menu-icon" />
            <span className="menu-text">{task.status === 'done' ? 'Reopen' : 'Complete'}</span>
            <span className="menu-shortcut">Space</span>
          </Context.Item>
          <Context.Sub>
            <Context.SubTrigger className="menu-item">
              <span className="ui-icon menu-icon" aria-hidden="true" />
              <span className="menu-text">Status</span>
              <ChevronRight aria-hidden="true" className="ui-icon menu-submenu-icon" />
            </Context.SubTrigger>
            <Context.Portal>
              <Context.SubContent className="menu" sideOffset={4}>
                <Context.RadioGroup
                  value={task.status}
                  onValueChange={(status) => setTaskStatus(task, status as Task['status'])}
                >
                  {taskStatuses.map((status) => (
                    <Context.RadioItem key={status.id} value={status.id} className="menu-item">
                      <span className="menu-check">
                        <Context.ItemIndicator>
                          <Check aria-hidden="true" />
                        </Context.ItemIndicator>
                      </span>
                      <span className="menu-text">{status.label}</span>
                    </Context.RadioItem>
                  ))}
                </Context.RadioGroup>
              </Context.SubContent>
            </Context.Portal>
          </Context.Sub>
          <Context.Sub>
            <Context.SubTrigger className="menu-item">
              <span className="ui-icon menu-icon" aria-hidden="true">
                <PriorityBars priority={task.priority} />
              </span>
              <span className="menu-text">Priority</span>
              <ChevronRight aria-hidden="true" className="ui-icon menu-submenu-icon" />
            </Context.SubTrigger>
            <Context.Portal>
              <Context.SubContent className="menu" sideOffset={4}>
                <Context.RadioGroup
                  value={String(task.priority)}
                  onValueChange={(value) =>
                    updateTask(task, { priority: Number(value) as Task['priority'] })
                  }
                >
                  {priorities.map((priority) => (
                    <Context.RadioItem
                      key={priority.id}
                      value={String(priority.id)}
                      className="menu-item"
                    >
                      <span className="menu-check">
                        <Context.ItemIndicator>
                          <Check aria-hidden="true" />
                        </Context.ItemIndicator>
                      </span>
                      <span className="menu-text">{priority.label}</span>
                    </Context.RadioItem>
                  ))}
                </Context.RadioGroup>
              </Context.SubContent>
            </Context.Portal>
          </Context.Sub>
          <Context.Item className="menu-item" onSelect={() => app.setSelectedTaskId(task.id)}>
            <FileText aria-hidden="true" className="ui-icon menu-icon" />
            <span className="menu-text">Open details</span>
            <span className="menu-shortcut">↵</span>
          </Context.Item>
          <Context.Sub>
            <Context.SubTrigger className="menu-item">
              <FolderInput aria-hidden="true" className="ui-icon menu-icon" />
              <span className="menu-text">Move to</span>
              <ChevronRight aria-hidden="true" className="ui-icon menu-submenu-icon" />
            </Context.SubTrigger>
            <Context.Portal>
              <Context.SubContent className="menu" sideOffset={4}>
                {task.projectId !== null && (
                  <Context.Item className="menu-item" onSelect={() => moveTask(task, null)}>
                    <Inbox aria-hidden="true" className="ui-icon menu-icon" />
                    <span className="menu-text">Inbox</span>
                  </Context.Item>
                )}
                {projects.map((project) => (
                  <Context.Item
                    key={project.id}
                    className="menu-item"
                    onSelect={() => moveTask(task, project.id)}
                  >
                    <span className="menu-icon" aria-hidden="true">
                      <ProjectRing project={project} ratio={null} />
                    </span>
                    <span className="menu-text">{project.name}</span>
                  </Context.Item>
                ))}
              </Context.SubContent>
            </Context.Portal>
          </Context.Sub>
          <Context.Separator className="menu-separator" />
          <Context.Item className="menu-item" onSelect={() => app.copyTaskLink(task.id)}>
            <Link2 aria-hidden="true" className="ui-icon menu-icon" />
            <span className="menu-text">Copy task link</span>
          </Context.Item>
          <Context.Separator className="menu-separator" />
          <Context.Item
            className="menu-item is-danger"
            onSelect={() => {
              if (app.selectedTaskId === task.id) app.setSelectedTaskId(null)
              deleteTask(task, app.setProjectNotice)
            }}
          >
            <Trash2 aria-hidden="true" className="ui-icon menu-icon" />
            <span className="menu-text">Delete</span>
            <span className="menu-shortcut">⌫</span>
          </Context.Item>
        </Context.Content>
      </Context.Portal>
    </Context.Root>
  )
}
