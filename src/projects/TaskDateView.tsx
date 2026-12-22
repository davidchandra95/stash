import { addDays } from './schedule'
import { useEffect, useRef, useState, type CSSProperties, type KeyboardEvent, type ReactNode } from 'react'
import { useApp, useBlocked } from '../app/context'
import { holdDragCursor } from '../dragCursor'
import { motion, useAnimatedItems } from '../motion'
import { createTaskDragGhost, scrollContainerAtEdge, type TaskDragGhost } from './taskDrag'
import {
  Calendar,
  CalendarClock,
  ChevronDown,
  ChevronRight,
  CircleCheck,
  FileText,
  Hash,
  ListFilter,
  Pencil,
  Trash2,
} from '../icons'
import { describeFilter, filterGroups, filterOf, isFilterView, newTaskDefaults } from './filters'
import AppTooltip from '../components/AppTooltip'
import TabChips from '../components/TabChips'
import {
  deleteTask,
  rescheduleTask,
  restoreTask,
  saveTaskSchedule,
  toggleTask,
  toggleTaskDoing,
  updateTask,
} from './actions'
import {
  CalendarSplitToggle,
  useCalendarSplit,
  type TaskListDropTarget,
} from './CalendarSplit'
import NewTask from './NewTask'
import TaskRow from './TaskRow'
import {
  dayNumber,
  formatDate,
  sortBetween,
  taskViewGroups,
  taskViewMeta,
  taskViews,
  today,
  type DateGroup,
  type SummaryPeriod,
  type Task,
  type TaskListView,
  type TaskView,
} from './model'

export type DateView = `tasks:${TaskView}` | `tag:${string}` | `filter:${string}`
export const taskViewOf = (view: Exclude<DateView, `filter:${string}`>): TaskListView =>
  view.startsWith('tasks:') ? (view.slice('tasks:'.length) as TaskView) : (view as `tag:${string}`)
export const isDateView = (view: string | null): view is DateView =>
  !!view?.startsWith('tag:') ||
  isFilterView(view) ||
  (!!view?.startsWith('tasks:') && view.slice('tasks:'.length) in taskViews)

const viewIcons: Record<TaskView, ReactNode> = {
  today: <Calendar aria-hidden="true" />,
  next7: <CalendarClock aria-hidden="true" />,
  summary: <FileText aria-hidden="true" />,
  completed: <CircleCheck aria-hidden="true" />,
  trash: <Trash2 aria-hidden="true" />,
}

const weekdayFormat = new Intl.DateTimeFormat('en-US', { weekday: 'long', timeZone: 'UTC' })
const upcomingDayLabel = (date: string, current: string) => {
  const tomorrow = addDays(current, 1)
  if (date === current) return 'Today'
  if (date === tomorrow) return 'Tomorrow'
  return `${weekdayFormat.format(new Date(dayNumber(date) * 86_400_000))}, ${formatDate(date, current)}`
}

/**
 * Ensures Next 7 Days shows all 7 day slots (when non-empty) and Today shows a Today slot
 * alongside Overdue, so users can drag tasks onto any day — including empty days.
 */
function expandDraggableDateGroups(
  name: TaskListView | null,
  groups: DateGroup[],
  current: string,
): DateGroup[] {
  if (!groups.length) return groups
  if (name === 'today') {
    if (groups.some((g) => g.id === 'today')) return groups
    return [...groups, { id: 'today', label: 'Today', tasks: [] }]
  }
  if (name === 'next7') {
    const byId = new Map(groups.map((g) => [g.id, g]))
    const result: DateGroup[] = []
    const overdue = byId.get('overdue')
    if (overdue) result.push(overdue)
    for (let offset = 0; offset <= 6; offset++) {
      const date = addDays(current, offset)
      const id = offset === 0 ? 'today' : date
      result.push(byId.get(id) ?? { id, label: upcomingDayLabel(date, current), tasks: [] })
    }
    return result
  }
  return groups
}

type DateDrag = {
  id: string
  sourceGroup: string
  startX: number
  startY: number
  targetGroup: string | null
  index: number
  active: boolean
  overCalendar?: boolean
}

type ExternalDateDrop = {
  taskId: string
  targetGroup: string | null
  index: number
  unschedule: boolean
}

/** The smart lists: tasks from every project and the Inbox, grouped by when they matter. */
export default function TaskDateView({ view }: { view: DateView }) {
  const app = useApp()
  const blocked = useBlocked()
  const splitCtx = useCalendarSplit()
  const listRef = useRef<HTMLDivElement>(null)
  const scrollRef = useRef<HTMLDivElement>(null)
  const unscheduleRef = useRef<HTMLDivElement>(null)
  const current = today()
  const [period, setPeriod] = useState<SummaryPeriod>(7)
  const [priorityFilter, setPriorityFilter] = useState<'all' | 'high'>('all')
  const [collapsed, setCollapsed] = useState<Record<string, boolean>>({})
  const [drag, setDrag] = useState<DateDrag | null>(null)
  const [externalDrop, setExternalDrop] = useState<ExternalDateDrop | null>(null)
  const dragSourceRef = useRef<HTMLElement | null>(null)
  const suppressClick = useRef(false)
  const animateRows = useAnimatedItems(listRef, '[data-motion-key]', view, motion.reorder)
  const filter = filterOf(app.appearance.taskFilters, view)
  const name = isFilterView(view) ? null : taskViewOf(view)
  const meta = filter
    ? {
        label: filter.name,
        description: describeFilter(filter, app.projects.projects),
        empty: 'No tasks match this filter.',
      }
    : taskViewMeta(name ?? 'today')
  const tag = name?.startsWith('tag:') ? name.slice(4) : null
  const isToday = name === 'today'
  const supportsSplit = name !== 'summary' && name !== 'completed' && name !== 'trash'
  const splitOpen = supportsSplit && !!splitCtx?.open
  const canDragDates = (isToday || name === 'next7') && !blocked
  const canDragToCalendar = supportsSplit && !blocked && splitOpen
  const rawGroups = filter
    ? filterGroups(app.projects.tasks, filter, current)
    : name
      ? taskViewGroups(name, app.projects.tasks, period, current)
      : []
  const todayStats = isToday
    ? (() => {
        const allToday = rawGroups.flatMap((g) => g.tasks)
        const overdue = rawGroups.find((g) => g.id === 'overdue')?.tasks.length ?? 0
        const done = allToday.filter((t) => t.status === 'done').length
        const total = allToday.length
        return {
          overdue,
          done,
          remaining: total - done,
          pct: total ? Math.round((done / total) * 100) : 0,
          total,
        }
      })()
    : null
  const filteredGroups =
    isToday && priorityFilter === 'high'
      ? rawGroups
          .map((g) => ({ ...g, tasks: g.tasks.filter((t) => t.priority === 3) }))
          .filter((g) => g.tasks.length > 0)
      : rawGroups
  const groups =
    isToday && priorityFilter === 'high'
      ? filteredGroups
      : expandDraggableDateGroups(name, filteredGroups, current)
  const visible = groups.flatMap((group) => (collapsed[group.id] ? [] : group.tasks))
  const projects = new Map(
    app.projects.projects.filter((p) => p.deletedAt === null).map((p) => [p.id, p]),
  )
  const selectedId = app.selectedTaskId

  const resolveDateDrop = (clientY: number, excludeId: string) => {
    const sections = [
      ...(listRef.current?.querySelectorAll<HTMLElement>('[data-date-group]') ?? []),
    ].filter((el) => el.dataset.dateGroup !== 'overdue')
    if (!sections.length) return { group: null as string | null, index: 0 }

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
    const groupId = matched.dataset.dateGroup ?? null
    if (!groupId) return { group: null, index: 0 }
    const rows = [...matched.querySelectorAll<HTMLElement>('[data-task-id]')].filter(
      (row) => row.dataset.taskId !== excludeId,
    )
    const index = rows.filter((row) => {
      const rect = row.getBoundingClientRect()
      return clientY > rect.top + rect.height / 2
    }).length
    return { group: groupId, index }
  }

  // Register this view as a drop target when the calendar split is open.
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
      if (!box || blocked || !supportsSplit) return false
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
      if (!canDragDates) {
        setExternalDrop(null)
        return
      }
      const { group, index } = resolveDateDrop(y, task.id)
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
      if (blocked) return false
      const zone = unscheduleRef.current?.getBoundingClientRect()
      if (zone && x >= zone.left && x <= zone.right && y >= zone.top && y <= zone.bottom) {
        void saveTaskSchedule(task, null, app.setProjectNotice)
        return true
      }
      if (canDragDates) {
        const { group, index } = resolveDateDrop(y, task.id)
        const targetGroup = group ?? 'today'
        const targetDate = targetGroup === 'today' ? current : targetGroup
        const found = groups.find((g) => g.id === targetGroup)
        const siblings = (found?.tasks ?? []).filter((t) => t.id !== task.id)
        const sort = sortBetween(siblings[index - 1]?.sort, siblings[index]?.sort)
        animateRows()
        rescheduleTask(task, targetDate, sort, app.setProjectNotice)
        return true
      }
      if (tag && !(task.tags ?? []).includes(tag)) {
        const prevTags = task.tags ?? []
        updateTask(task, { tags: [...prevTags, tag] })
        app.setProjectNotice({
          message: `Added #${tag} to`,
          emphasis: task.title,
          undo: () => updateTask(task, { tags: prevTags }),
        })
        return true
      }
      return false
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

  // Pointer drag-and-drop between date groups (Today / Next 7 Days) and onto the calendar split.
  useEffect(() => {
    if (!drag) return
    let ghost: TaskDragGhost | null = null
    let releaseCursor: (() => void) | null = null
    let active = drag.active
    let targetGroup = drag.targetGroup
    let targetIndex = drag.index
    let overCalendar = false
    let cancelled = false
    let lastPoint = { x: drag.startX, y: drag.startY }
    let calScrollFrame = 0
    const draggedTask = app.projects.tasks.find((t) => t.id === drag.id)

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
      if (!canDragDates) {
        targetGroup = null
        setDrag((old) =>
          old && (old.active !== true || old.overCalendar || old.targetGroup !== null)
            ? { ...old, active: true, overCalendar: false, targetGroup: null }
            : old,
        )
        return
      }
      const resolved = resolveDateDrop(event.clientY, drag.id)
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

    const onKeyDown = (event: globalThis.KeyboardEvent) => {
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
        } else if (canDragDates && targetGroup && draggedTask) {
          const targetDate = targetGroup === 'today' ? current : targetGroup
          const group = groups.find((g) => g.id === targetGroup)
          const siblings = (group?.tasks ?? []).filter((t) => t.id !== draggedTask.id)
          const sort = sortBetween(siblings[targetIndex - 1]?.sort, siblings[targetIndex]?.sort)
          animateRows()
          rescheduleTask(draggedTask, targetDate, sort, app.setProjectNotice)
        }
      }
      setDrag(null)
    }

    window.addEventListener('pointermove', move)
    window.addEventListener('pointerup', up)
    window.addEventListener('pointercancel', up)
    window.addEventListener('keydown', onKeyDown, true)
    return () => {
      cleanup()
      window.removeEventListener('pointermove', move)
      window.removeEventListener('pointerup', up)
      window.removeEventListener('pointercancel', up)
      window.removeEventListener('keydown', onKeyDown, true)
    }
  }, [drag?.id])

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
    if (event.key === 'ArrowUp' || event.key === 'ArrowDown') {
      event.preventDefault()
      select(visible[index + (event.key === 'ArrowUp' ? -1 : 1)])
    } else if (event.key === ' ') {
      event.preventDefault()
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
      deleteTask(task, app.setProjectNotice)
      if (selectedId === task.id) app.setSelectedTaskId(next?.id ?? null)
      if (next) focusRow(next.id)
    }
  }

  // A deleted filter: the project pane moves to another page.
  if (isFilterView(view) && !filter) return null
  const defaults = filter && newTaskDefaults(filter)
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
  const showUnscheduleZone =
    !!splitCtx?.externalDragTask &&
    (!!splitCtx.externalDragTask.schedule || !!splitCtx.externalDragTask.dueTime)
  return (
    <>
      <header className={`project-header${splitOpen ? '' : ' is-centered'}`}>
        <div className="project-header-inner">
          <div className="project-title">
          {filter ? (
            <ListFilter aria-hidden="true" />
          ) : tag ? (
            <Hash aria-hidden="true" />
          ) : (
            viewIcons[name as TaskView]
          )}
          <h1>{tag ?? meta.label}</h1>
          {isToday && (
            <>
              <span className="project-header-pill">{formatDate(current, current)}</span>
              {todayStats && todayStats.overdue > 0 && (
                <span className="project-header-pill is-danger tabular">
                  {todayStats.overdue} overdue
                </span>
              )}
              <div className="project-actions">
                <TabChips role="group" aria-label="Filter by priority" activeKey={priorityFilter}>
                  <button
                    aria-pressed={priorityFilter === 'all'}
                    onClick={() => setPriorityFilter('all')}
                  >
                    All
                  </button>
                  <button
                    aria-pressed={priorityFilter === 'high'}
                    onClick={() => setPriorityFilter('high')}
                  >
                    High priority
                  </button>
                </TabChips>
                <CalendarSplitToggle />
              </div>
            </>
          )}
          {filter && (
            <div className="project-actions">
              <AppTooltip instant label="Edit filter">
                <button
                  className="icon-btn"
                  aria-label="Edit filter"
                  disabled={blocked}
                  onClick={() => app.setFilterEditing(filter)}
                >
                  <Pencil aria-hidden="true" />
                </button>
              </AppTooltip>
              <AppTooltip instant label="Delete filter">
                <button
                  className="icon-btn"
                  aria-label="Delete filter"
                  disabled={blocked}
                  onClick={() => app.deleteFilter(filter)}
                >
                  <Trash2 aria-hidden="true" />
                </button>
              </AppTooltip>
              <CalendarSplitToggle />
            </div>
          )}
          {!isToday && !filter && supportsSplit && (
            <div className="project-actions">
              <CalendarSplitToggle />
            </div>
          )}
          {name === 'summary' && (
            <div className="project-actions">
              <TabChips role="group" aria-label="Summary period" activeKey={period}>
                <button aria-pressed={period === 7} onClick={() => setPeriod(7)}>
                  Last 7 days
                </button>
                <button aria-pressed={period === 30} onClick={() => setPeriod(30)}>
                  Last 30 days
                </button>
              </TabChips>
            </div>
          )}
        </div>
        {isToday && todayStats && todayStats.total > 0 ? (
          <div className="today-progress-strip">
            <span className="tabular">
              {todayStats.remaining} remaining · {todayStats.done} completed
            </span>
            <span
              className="progress-track"
              aria-hidden="true"
              style={{ '--done': `${todayStats.pct}%` } as CSSProperties}
            >
              <i />
            </span>
            <span className="tabular">{todayStats.pct}%</span>
          </div>
        ) : (
          <p className="project-description">
            {isToday ? `${formatDate(current, current)} · ${meta.description}` : meta.description}
          </p>
        )}
        </div>
      </header>
      <div className={`task-scroll${splitOpen ? '' : ' is-centered'}`} ref={scrollRef}>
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
        {(isToday || name === 'next7') && <NewTask projectId={null} disabled={blocked} dueToday />}
        {tag && <NewTask key={tag} projectId={null} disabled={blocked} tags={[tag]} />}
        {filter && defaults && filter.status !== 'done' && (
          <NewTask key={filter.id} disabled={blocked} {...defaults} />
        )}
        <div className="task-list" ref={listRef} role="listbox" aria-label="Tasks">
          <div key={`${view}:${period}:${priorityFilter}`} className="panel-reveal">
          {groups.map((group) => {
            const open = !collapsed[group.id]
            const isDropTarget = activeDropGroup === group.id
            const others = group.tasks.filter((t) => t.id !== activeDropTaskId)
            const dropAt = isDropTarget ? activeDropIndex : -1
            return (
              <div
                role="group"
                aria-label={group.label}
                key={group.id}
                data-date-group={group.id}
                className={`task-group${isDropTarget ? ' is-drop-target' : ''}`}
              >
                <button
                  type="button"
                  className={`task-group-header ${group.id === 'overdue' ? 'is-late' : ''}`}
                  aria-expanded={open}
                  onClick={() =>
                    setCollapsed((prev) => ({ ...prev, [group.id]: !prev[group.id] }))
                  }
                >
                  {open ? <ChevronDown aria-hidden="true" /> : <ChevronRight aria-hidden="true" />}
                  <span>{group.label}</span>
                  {group.tasks.length > 0 && (
                    <span className="count group-count">{group.tasks.length}</span>
                  )}
                </button>
                {open &&
                  group.tasks.map((task, position) => {
                    if (name === 'trash')
                      return (
                        <div className="task-row" role="option" aria-selected={false} key={task.id}>
                          <span className="task-title">{task.title}</span>
                          <span className="task-meta">
                            <span className="task-project">
                              {(task.projectId && projects.get(task.projectId)?.name) || 'Inbox'}
                            </span>
                            <button
                              className="btn btn-sm"
                              disabled={blocked}
                              onClick={() => restoreTask(task)}
                            >
                              Restore
                            </button>
                          </span>
                        </div>
                      )
                    const project = task.projectId ? projects.get(task.projectId) : undefined
                    const before = dropAt >= 0 && others.indexOf(task) === dropAt
                    const draggable = (canDragDates || canDragToCalendar) && task.status !== 'done'
                    return (
                      <TaskRow
                        key={task.id}
                        task={task}
                        selected={selectedId === task.id}
                        disabled={blocked}
                        tabIndex={
                          selectedId === task.id ||
                          (!selectedId && position === 0 && group === groups[0])
                            ? 0
                            : -1
                        }
                        dragging={!!(drag?.active && drag.id === task.id)}
                        dropBefore={before}
                        current={current}
                        project={project}
                        showProjectBadge
                        onSelect={() => {
                          if (suppressClick.current) {
                            suppressClick.current = false
                            return
                          }
                          app.setSelectedTaskId(task.id)
                        }}
                        onDragPointerDown={
                          draggable
                            ? (event, rowEl) => {
                                dragSourceRef.current = rowEl
                                setDrag({
                                  id: task.id,
                                  sourceGroup: group.id,
                                  startX: event.clientX,
                                  startY: event.clientY,
                                  targetGroup: group.id === 'overdue' ? null : group.id,
                                  index: position,
                                  active: false,
                                })
                              }
                            : undefined
                        }
                        onKeyDown={(event) => onKeyDown(event, task)}
                      />
                    )
                  })}
                {open && dropAt >= 0 && dropAt === others.length && <div className="drop-end" />}
              </div>
            )
          })}
          {!groups.length && (
            <p className="task-empty">
              {isToday && priorityFilter === 'high' ? 'No high priority tasks for today.' : meta.empty}
            </p>
          )}
          </div>
        </div>
        </div>
      </div>
    </>
  )
}
