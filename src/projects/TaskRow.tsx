import * as Popover from '@radix-ui/react-popover'
import {
  useEffect,
  useId,
  useRef,
  useState,
  useSyncExternalStore,
  type KeyboardEvent,
  type PointerEvent as ReactPointerEvent,
} from 'react'
import { useApp } from '../app/context'
import AppTooltip from '../components/AppTooltip'
import {
  Ban,
  Calendar,
  CalendarPlus,
  Check,
  Flag,
  Pencil,
  Plus,
  Repeat,
  Tag,
} from '../icons'
import {
  applyTaskScheduleChange,
  setTaskStatus,
  updateTask,
  updateTaskDate,
} from './actions'
import {
  dueState,
  formatTaskTiming,
  priorities,
  today,
  type Priority,
  type Project,
  type Task,
  type TaskStatus,
} from './model'
import { TaskCheckbox, TaskMenu } from './ProjectPane'
import ProjectRing from './ProjectRing'
import {
  clockAt,
  dayAt,
  displayZone,
  effectiveDueDate,
  subscribeDisplayZone,
} from './schedule'
import SmartDatePicker, { repeatShortLabel } from './SmartDatePicker'
import TaskChecklist, { SubtaskMark } from './TaskChecklist'
import { ReminderMark } from './TaskReminders'
import TaskTagsEditor, { TaskTagChips } from './TaskTags'

const PRIORITY_OPTIONS: { id: Priority; label: string; shortcut: string; key: string }[] = [
  { id: 3, label: 'High', shortcut: '⌘1', key: '1' },
  { id: 2, label: 'Medium', shortcut: '⌘2', key: '2' },
  { id: 1, label: 'Low', shortcut: '⌘3', key: '3' },
  { id: 0, label: 'Clear', shortcut: '⌘0', key: '0' },
]

const STATUS_GROUPS: {
  label: string
  items: { id: TaskStatus; label: string }[]
}[] = [
  { label: 'Not started', items: [{ id: 'todo', label: 'To do' }] },
  { label: 'Active', items: [{ id: 'doing', label: 'Doing' }] },
  {
    label: 'Closed',
    items: [
      { id: 'done', label: 'Done' },
      { id: 'cancelled', label: "Won't do" },
    ],
  },
]

const STATUS_LABELS: Record<TaskStatus, string> = {
  todo: 'To do',
  doing: 'Doing',
  done: 'Done',
  cancelled: "Won't do",
}

function PriorityPopoverContent({
  task,
  onClose,
}: {
  task: Task
  onClose: () => void
}) {
  const [query, setQuery] = useState('')
  const [activeIndex, setActiveIndex] = useState(0)
  const filtered = PRIORITY_OPTIONS.filter((opt) =>
    opt.label.toLowerCase().includes(query.trim().toLowerCase()),
  )
  const clampedIndex = Math.min(activeIndex, Math.max(0, filtered.length - 1))

  const choose = (priority: Priority) => {
    updateTask(task, { priority })
    onClose()
  }

  return (
    <div
      className="quick-picker"
      onKeyDown={(event) => {
        if ((event.metaKey || event.ctrlKey) && ['0', '1', '2', '3'].includes(event.key)) {
          event.preventDefault()
          const hit = PRIORITY_OPTIONS.find((opt) => opt.key === event.key)
          if (hit) choose(hit.id)
          return
        }
        if (event.key === 'ArrowDown' && filtered.length) {
          event.preventDefault()
          setActiveIndex((i) => (i + 1) % filtered.length)
        } else if (event.key === 'ArrowUp' && filtered.length) {
          event.preventDefault()
          setActiveIndex((i) => (i - 1 + filtered.length) % filtered.length)
        } else if (event.key === 'Enter' && filtered[clampedIndex]) {
          event.preventDefault()
          choose(filtered[clampedIndex].id)
        }
      }}
    >
      <div className="quick-picker-search-wrap">
        <input
          type="text"
          className="quick-picker-search"
          aria-label="Search priority"
          placeholder="Search..."
          value={query}
          autoFocus
          onChange={(event) => {
            setQuery(event.target.value)
            setActiveIndex(0)
          }}
        />
      </div>
      <div className="quick-picker-section">
        <div className="quick-picker-heading">Priority</div>
        {filtered.length ? (
          filtered.map((opt, idx) => {
            const isSelected = task.priority === opt.id && opt.id !== 0
            return (
              <button
                key={opt.id}
                type="button"
                className={`quick-picker-item${idx === clampedIndex ? ' is-highlighted' : ''}${isSelected ? ' is-selected' : ''}`}
                data-priority={opt.id}
                onMouseEnter={() => setActiveIndex(idx)}
                onClick={() => choose(opt.id)}
              >
                {opt.id === 0 ? (
                  <Ban aria-hidden="true" className="ui-icon quick-picker-clear-icon" />
                ) : (
                  <Flag
                    aria-hidden="true"
                    className="ui-icon quick-picker-flag"
                    data-priority={opt.id}
                    filled
                  />
                )}
                <span className="quick-picker-label">{opt.label}</span>
                <span className="quick-picker-shortcut" aria-hidden="true">
                  {opt.shortcut}
                </span>
              </button>
            )
          })
        ) : (
          <div className="quick-picker-empty">No matching priority</div>
        )}
      </div>
    </div>
  )
}

function StatusPopoverContent({
  task,
  onClose,
}: {
  task: Task
  onClose: () => void
}) {
  const [query, setQuery] = useState('')
  const [activeIndex, setActiveIndex] = useState(0)
  const q = query.trim().toLowerCase()
  const filteredGroups = STATUS_GROUPS.map((group) => ({
    ...group,
    items: group.items.filter(
      (item) =>
        item.label.toLowerCase().includes(q) || group.label.toLowerCase().includes(q),
    ),
  })).filter((group) => group.items.length > 0)
  const flatItems = filteredGroups.flatMap((g) => g.items)
  const clampedIndex = Math.min(activeIndex, Math.max(0, flatItems.length - 1))

  const choose = (status: TaskStatus) => {
    setTaskStatus(task, status)
    onClose()
  }

  return (
    <div
      className="quick-picker"
      onKeyDown={(event) => {
        if (event.key === 'ArrowDown' && flatItems.length) {
          event.preventDefault()
          setActiveIndex((i) => (i + 1) % flatItems.length)
        } else if (event.key === 'ArrowUp' && flatItems.length) {
          event.preventDefault()
          setActiveIndex((i) => (i - 1 + flatItems.length) % flatItems.length)
        } else if (event.key === 'Enter' && flatItems[clampedIndex]) {
          event.preventDefault()
          choose(flatItems[clampedIndex].id)
        }
      }}
    >
      <div className="quick-picker-search-wrap">
        <input
          type="text"
          className="quick-picker-search"
          aria-label="Search status"
          placeholder="Search..."
          value={query}
          autoFocus
          onChange={(event) => {
            setQuery(event.target.value)
            setActiveIndex(0)
          }}
        />
      </div>
      {filteredGroups.length ? (
        filteredGroups.map((group, groupIdx) => (
          <div
            key={group.label}
            className={`quick-picker-section${groupIdx > 0 ? ' has-divider' : ''}`}
          >
            <div className="quick-picker-heading">{group.label}</div>
            {group.items.map((item) => {
              const flatIdx = flatItems.indexOf(item)
              const selected = task.status === item.id
              return (
                <button
                  key={item.id}
                  type="button"
                  className={`quick-picker-item quick-status-item${flatIdx === clampedIndex ? ' is-highlighted' : ''}${selected ? ' is-selected' : ''}`}
                  onMouseEnter={() => setActiveIndex(flatIdx)}
                  onClick={() => choose(item.id)}
                >
                  <span className={`status-menu-ring is-${item.id}`} aria-hidden="true" />
                  <span className="quick-picker-label quick-status-label">{item.label}</span>
                  {selected && <Check aria-hidden="true" className="ui-icon quick-picker-check" />}
                </button>
              )
            })}
          </div>
        ))
      ) : (
        <div className="quick-picker-empty">No matching status</div>
      )}
    </div>
  )
}

export interface TaskRowProps {
  task: Task
  selected: boolean
  disabled: boolean
  tabIndex: number
  dragging?: boolean
  dropBefore?: boolean
  dataGroup?: string
  current?: string
  /** Optional project to show in cross-project views (Today, Next 7 Days, Tags, Filters, etc.). */
  project?: Project
  /** When true and `project` is undefined, shows an "Inbox" badge in cross-project views. */
  showProjectBadge?: boolean
  /** Called ONLY when clicking the `| title {empty space} |` region to open the right sidebar. */
  onSelect: () => void
  /** Pointer down on the draggable row main region (for row drag-and-drop). */
  onDragPointerDown?: (event: ReactPointerEvent<HTMLDivElement>, rowEl: HTMLDivElement) => void
  onKeyDown?: (event: KeyboardEvent<HTMLDivElement>) => void
}

export default function TaskRow({
  task,
  selected,
  disabled,
  tabIndex,
  dragging = false,
  dropBefore = false,
  dataGroup,
  current = today(),
  project,
  showProjectBadge = false,
  onSelect,
  onDragPointerDown,
  onKeyDown,
}: TaskRowProps) {
  const app = useApp()
  const rowRef = useRef<HTMLDivElement>(null)
  const titleInputRef = useRef<HTMLInputElement>(null)
  const tagsInputId = useId()

  const [editingTitle, setEditingTitle] = useState(false)
  const [titleDraft, setTitleDraft] = useState(task.title)
  type ActivePopover = 'subtasks' | 'tags' | 'date' | 'priority' | 'status' | null
  const [activePopover, setActivePopoverState] = useState<ActivePopover>(null)
  const activePopoverRef = useRef<ActivePopover>(null)
  const setActivePopover = (next: ActivePopover) => {
    activePopoverRef.current = next
    setActivePopoverState(next)
  }
  const preventFocusSteal = (event: Event) => {
    if (activePopoverRef.current !== null) event.preventDefault()
  }
  const subtasksOpen = activePopover === 'subtasks'
  const tagsOpen = activePopover === 'tags'
  const dateOpen = activePopover === 'date'
  const priorityOpen = activePopover === 'priority'
  const statusOpen = activePopover === 'status'

  useEffect(() => {
    if (!editingTitle) setTitleDraft(task.title)
  }, [task.title, editingTitle])

  useEffect(() => {
    if (!editingTitle) return
    const el = titleInputRef.current
    if (!el) return
    el.focus()
    const end = el.value.length
    el.setSelectionRange(end, end)
  }, [editingTitle])

  const commitTitle = () => {
    const trimmed = titleDraft.trim()
    setEditingTitle(false)
    if (trimmed && trimmed !== task.title) {
      updateTask(task, { title: trimmed })
    } else {
      setTitleDraft(task.title)
    }
  }

  const cancelTitle = () => {
    setTitleDraft(task.title)
    setEditingTitle(false)
  }

  const zone = useSyncExternalStore(subscribeDisplayZone, displayZone)
  const due = dueState(task, current)
  const effectiveDue = effectiveDueDate(task, zone)
  const timedSchedule = task.schedule && task.schedule.kind !== 'allDay' ? task.schedule : null
  const scheduleTime = timedSchedule ? clockAt(timedSchedule.start, zone) : task.dueTime
  const scheduleEndTime =
    timedSchedule?.kind === 'range' ? clockAt(timedSchedule.end, zone) : null
  const scheduleDate =
    task.schedule?.kind === 'allDay'
      ? task.schedule.start
      : timedSchedule
        ? dayAt(timedSchedule.start, zone)
        : effectiveDue
  const displayDate = scheduleDate ?? effectiveDue
  const hasTiming = !!(effectiveDue || task.schedule)
  const repeatDisabled = disabled || task.status === 'done' || task.status === 'cancelled'
  const anyPopoverOpen = subtasksOpen || tagsOpen || dateOpen || priorityOpen || statusOpen
  const currentPriority = priorities.find((p) => p.id === task.priority) ?? priorities[0]

  return (
    <TaskMenu task={task} disabled={disabled}>
      <div
        ref={rowRef}
        className={[
          'task-row',
          selected && 'is-selected',
          dragging && 'is-dragging',
          dropBefore && 'drop-before',
          anyPopoverOpen && 'has-action-open',
          editingTitle && 'is-editing-title',
        ]
          .filter(Boolean)
          .join(' ')}
        role="option"
        aria-selected={selected}
        tabIndex={tabIndex}
        data-task-id={task.id}
        data-motion-key={task.id}
        data-group={dataGroup}
        onKeyDown={(event) => {
          if (editingTitle || anyPopoverOpen) return
          if (
            event.target instanceof HTMLElement &&
            event.target.closest('input, textarea, select, [role="dialog"]')
          ) {
            return
          }
          onKeyDown?.(event)
        }}
      >
        <TaskCheckbox task={task} disabled={disabled} />

        {/* Clickable main area: | title {empty space} | -> opens right detail sidebar */}
        <div
          className={`task-row-main${editingTitle ? ' is-editing' : ''}`}
          onClick={() => {
            if (editingTitle) return
            onSelect()
          }}
          onPointerDown={(event) => {
            if (editingTitle || disabled || event.button !== 0) return
            if (rowRef.current) onDragPointerDown?.(event, rowRef.current)
          }}
        >
          {editingTitle ? (
            <input
              ref={titleInputRef}
              type="text"
              className="task-title-inline-input"
              aria-label="Edit task title"
              value={titleDraft}
              maxLength={500}
              disabled={disabled}
              onClick={(event) => event.stopPropagation()}
              onPointerDown={(event) => event.stopPropagation()}
              onChange={(event) => setTitleDraft(event.target.value)}
              onBlur={commitTitle}
              onKeyDown={(event) => {
                event.stopPropagation()
                if (event.nativeEvent.isComposing) return
                if (event.key === 'Enter') {
                  event.preventDefault()
                  commitTitle()
                } else if (event.key === 'Escape') {
                  event.preventDefault()
                  cancelTitle()
                }
              }}
            />
          ) : (
            <>
              <span className={`task-title${task.status === 'cancelled' ? ' is-cancelled' : ''}`}>
                {task.title}
              </span>
              <span className="task-row-badges">
                <SubtaskMark task={task} />
                <TaskTagChips task={task} />
                {showProjectBadge && (
                  <span className="task-project">
                    {project ? (
                      <>
                        <ProjectRing project={project} ratio={null} />
                        <span className="truncate">{project.name}</span>
                      </>
                    ) : (
                      'Inbox'
                    )}
                  </span>
                )}
              </span>
            </>
          )}
        </div>

        {/* Inline quick actions: never opens right detail sidebar */}
        <div
          className="task-row-actions"
          onClick={(event) => event.stopPropagation()}
          onPointerDown={(event) => event.stopPropagation()}
        >
          {/* Hover action trio: Add subtask, Edit tags, Inline rename */}
          {!editingTitle && !disabled && (
            <div className="task-hover-actions">
              <Popover.Root
                open={subtasksOpen}
                onOpenChange={(open) => setActivePopover(open ? 'subtasks' : subtasksOpen ? null : activePopoverRef.current)}
              >
                <AppTooltip instant label="Add subtask" suppressed={subtasksOpen}>
                  <Popover.Trigger asChild>
                    <button
                      type="button"
                      className="task-hover-btn"
                      aria-label="Add subtask"
                    >
                      <Plus aria-hidden="true" />
                    </button>
                  </Popover.Trigger>
                </AppTooltip>
                <Popover.Portal>
                  <Popover.Content
                    className="popover task-inline-subtasks-popover"
                    align="end"
                    sideOffset={6}
                    collisionPadding={8}
                    aria-label="Subtasks"
                    onCloseAutoFocus={preventFocusSteal}
                  >
                    <TaskChecklist task={task} disabled={disabled} />
                  </Popover.Content>
                </Popover.Portal>
              </Popover.Root>

              <Popover.Root
                open={tagsOpen}
                onOpenChange={(open) => setActivePopover(open ? 'tags' : tagsOpen ? null : activePopoverRef.current)}
              >
                <AppTooltip instant label="Edit tags" suppressed={tagsOpen}>
                  <Popover.Trigger asChild>
                    <button
                      type="button"
                      className="task-hover-btn"
                      aria-label="Edit tags"
                    >
                      <Tag aria-hidden="true" />
                    </button>
                  </Popover.Trigger>
                </AppTooltip>
                <Popover.Portal>
                  <Popover.Content
                    className="popover detail-tags-popover"
                    align="end"
                    sideOffset={6}
                    collisionPadding={8}
                    aria-label="Edit tags"
                    onCloseAutoFocus={preventFocusSteal}
                  >
                    <TaskTagsEditor id={tagsInputId} task={task} disabled={disabled} />
                  </Popover.Content>
                </Popover.Portal>
              </Popover.Root>

              <AppTooltip instant label="Rename task">
                <button
                  type="button"
                  className="task-hover-btn"
                  aria-label="Rename task"
                  onClick={() => {
                    setTitleDraft(task.title)
                    setEditingTitle(true)
                  }}
                >
                  <Pencil aria-hidden="true" />
                </button>
              </AppTooltip>
            </div>
          )}

          {/* Inline Date Action */}
          <Popover.Root
            open={dateOpen && !disabled}
            onOpenChange={(open) => setActivePopover(open ? 'date' : dateOpen ? null : activePopoverRef.current)}
          >
            <AppTooltip
              instant
              label={
                hasTiming
                  ? `Date: ${formatTaskTiming(task, current)}${task.repeat ? ` · ${repeatShortLabel(task.repeat)}` : ''}`
                  : 'Set due date'
              }
              disabled={disabled}
              suppressed={dateOpen}
            >
              <Popover.Trigger asChild>
                <button
                  type="button"
                  className={`task-action-date${hasTiming ? ` has-date is-${due}` : ''}${dateOpen ? ' is-open' : ''}`}
                  aria-label={
                    hasTiming ? `Due date: ${formatTaskTiming(task, current)}` : 'Set due date'
                  }
                  disabled={disabled}
                >
                  {hasTiming ? (
                    <>
                      <Calendar aria-hidden="true" className="ui-icon" />
                      <span className="truncate">{formatTaskTiming(task, current)}</span>
                      <ReminderMark task={task} />
                      {task.repeat && (
                        <Repeat aria-hidden="true" className="ui-icon task-action-repeat-icon" />
                      )}
                    </>
                  ) : (
                    <CalendarPlus aria-hidden="true" className="ui-icon task-action-placeholder-icon" />
                  )}
                </button>
              </Popover.Trigger>
            </AppTooltip>
            <Popover.Portal>
              <Popover.Content
                className="popover smart-date-popover"
                align="end"
                sideOffset={6}
                collisionPadding={8}
                aria-label="Task date and schedule"
                onCloseAutoFocus={preventFocusSteal}
              >
                <SmartDatePicker
                  current={current}
                  dueDate={displayDate}
                  dueTime={scheduleTime}
                  endTime={scheduleEndTime}
                  startDate={task.startDate}
                  repeat={task.repeat ?? null}
                  showStartTab
                  showRepeat={!repeatDisabled}
                  defaultDuration={app.appearance.defaultTaskDuration}
                  disabled={disabled}
                  onScheduleChange={(next) =>
                    applyTaskScheduleChange(task, next, zone, app.setProjectNotice)
                  }
                  onStartDateChange={(next) =>
                    updateTaskDate(task, 'startDate', next, app.setProjectNotice)
                  }
                  onRepeatChange={(next) => updateTask(task, { repeat: next })}
                  onClose={() => setActivePopover(null)}
                />
              </Popover.Content>
            </Popover.Portal>
          </Popover.Root>

          {/* Inline Priority Action */}
          <Popover.Root
            open={priorityOpen && !disabled}
            onOpenChange={(open) => setActivePopover(open ? 'priority' : priorityOpen ? null : activePopoverRef.current)}
          >
            <AppTooltip
              instant
              label={
                task.priority > 0 ? `${currentPriority.label} priority` : 'Set priority'
              }
              disabled={disabled}
              suppressed={priorityOpen}
            >
              <Popover.Trigger asChild>
                <button
                  type="button"
                  className={`task-action-priority${task.priority > 0 ? ' has-priority' : ''}${priorityOpen ? ' is-open' : ''}`}
                  data-priority={task.priority}
                  aria-label={`Priority: ${currentPriority.label}`}
                  disabled={disabled}
                >
                  <Flag
                    aria-hidden="true"
                    className="ui-icon"
                    filled={task.priority > 0}
                  />
                </button>
              </Popover.Trigger>
            </AppTooltip>
            <Popover.Portal>
              <Popover.Content
                className="popover quick-picker-popover"
                align="end"
                sideOffset={6}
                collisionPadding={8}
                aria-label="Choose priority"
                onCloseAutoFocus={preventFocusSteal}
              >
                <PriorityPopoverContent task={task} onClose={() => setActivePopover(null)} />
              </Popover.Content>
            </Popover.Portal>
          </Popover.Root>

          {/* Inline Status Pill Action */}
          <Popover.Root
            open={statusOpen && !disabled}
            onOpenChange={(open) => setActivePopover(open ? 'status' : statusOpen ? null : activePopoverRef.current)}
          >
            <AppTooltip
              instant
              label={`Status: ${STATUS_LABELS[task.status]}`}
              disabled={disabled}
              suppressed={statusOpen}
            >
              <Popover.Trigger asChild>
                <button
                  type="button"
                  className={`task-action-status is-${task.status}${statusOpen ? ' is-open' : ''}`}
                  aria-label={`Status: ${STATUS_LABELS[task.status]}`}
                  disabled={disabled}
                >
                  <span className={`task-status-pill is-${task.status}`}>
                    <span className={`task-status-pill-icon is-${task.status}`} aria-hidden="true" />
                    <span className="truncate">{STATUS_LABELS[task.status]}</span>
                  </span>
                </button>
              </Popover.Trigger>
            </AppTooltip>
            <Popover.Portal>
              <Popover.Content
                className="popover quick-picker-popover quick-status-popover"
                align="end"
                sideOffset={6}
                collisionPadding={8}
                aria-label="Choose status"
                onCloseAutoFocus={preventFocusSteal}
              >
                <StatusPopoverContent task={task} onClose={() => setActivePopover(null)} />
              </Popover.Content>
            </Popover.Portal>
          </Popover.Root>
        </div>
      </div>
    </TaskMenu>
  )
}
