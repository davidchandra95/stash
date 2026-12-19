import * as Popover from '@radix-ui/react-popover'
import { useEffect, useState, useSyncExternalStore, type CSSProperties } from 'react'
import { useApp, useBlocked } from '../app/context'
import AppTooltip from '../components/AppTooltip'
import {
  Bell,
  Calendar,
  CalendarClock,
  Check,
  ChevronDown,
  FileText,
  Flag,
  Hash,
  Inbox,
  Plus,
  Repeat,
  Trash2,
  Undo2,
  X,
} from '../icons'
import { notebookColorValue } from '../notebookColors'
import { tagTone } from '../tags'
import {
  applyTaskScheduleChange,
  deleteTask,
  moveTask,
  setTaskStatus,
  updateTask,
  updateTaskDate,
} from './actions'
import { findTaskMentions } from './mentions'
import {
  dueState,
  formatDate,
  priorities,
  today,
  type Priority,
  type Task,
  type TaskStatus,
} from './model'
import { TaskCheckbox } from './ProjectPane'
import ProjectRing from './ProjectRing'
import {
  maxReminders,
  reminderAnchor,
  reminderChoices,
  reminderLabel,
  taskReminders,
} from './reminders'
import {
  cancelSnooze,
  openReminderSettings,
  requestReminderPermission,
  useReminderState,
} from './reminderService'
import RepeatEditor from './RepeatEditor'
import {
  clockAt,
  dayAt,
  displayZone,
  effectiveDueDate,
  subscribeDisplayZone,
} from './schedule'
import SmartDatePicker, { formatTime12, repeatShortLabel } from './SmartDatePicker'
import { when } from './stamp'
import TaskChecklist from './TaskChecklist'
import TaskTagsEditor from './TaskTags'

/** Fixed stepper order: Won't do -> To do -> Doing -> Done. */
const STATUS_STEP_ORDER: { id: TaskStatus; label: string }[] = [
  { id: 'cancelled', label: "Won't do" },
  { id: 'todo', label: 'To do' },
  { id: 'doing', label: 'Doing' },
  { id: 'done', label: 'Done' },
]

/** Text fields keep a draft and save on blur or Return; everything else saves at once. */
function useDraft(value: string, commit: (next: string) => void) {
  const [draft, setDraft] = useState(value)
  useEffect(() => setDraft(value), [value])
  const reset = () => setDraft(value)
  const props = {
    value: draft,
    onChange: (event: { target: { value: string } }) => setDraft(event.target.value),
    onBlur: () => {
      if (draft !== value) commit(draft)
    },
  }
  return { props, reset }
}

/** Compact mentions trigger in the inspector footer that opens a popover list. */
function MentionsButton({ taskId }: { taskId: string }) {
  const app = useApp()
  const notes = app.notes
  const [ids, setIds] = useState<string[] | null>(null)
  const [error, setError] = useState('')
  const [open, setOpen] = useState(false)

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

  useEffect(() => setIds(null), [taskId])

  const found = (ids ?? [])
    .map((id) => notes.find((note) => note.id === id && !note.trashed))
    .filter((note) => !!note)

  return (
    <Popover.Root open={open} onOpenChange={setOpen}>
      <AppTooltip instant label={found.length ? `Mentioned in ${found.length} note${found.length === 1 ? '' : 's'}` : 'Mentioned in notes'}>
        <Popover.Trigger asChild>
          <button
            type="button"
            className={`task-mentions-trigger${found.length > 0 ? ' has-mentions' : ''}`}
            aria-label={`Mentioned in ${found.length} notes`}
          >
            <FileText aria-hidden="true" />
            <span>{found.length}</span>
          </button>
        </Popover.Trigger>
      </AppTooltip>
      <Popover.Portal>
        <Popover.Content
          className="popover detail-menu-popover detail-mentions-popover"
          side="top"
          align="end"
          sideOffset={6}
          collisionPadding={8}
          aria-label="Mentioned in notes"
        >
          <div className="detail-popover-title">Mentioned in</div>
          {error ? (
            <p role="alert" className="field-error">
              {error}
            </p>
          ) : !found.length ? (
            <p className="task-mentions-empty">Type @ in a note to mention this task.</p>
          ) : (
            <ul className="task-mentions">
              {found.map((note) => (
                <li key={note.id}>
                  <button
                    type="button"
                    className="task-mention-row"
                    onClick={() => {
                      setOpen(false)
                      app.workspace.open(note.id, false, { view: 'all', query: '' })
                    }}
                  >
                    <FileText aria-hidden="true" />
                    <span className="truncate">{note.title || 'Untitled note'}</span>
                    <span className="task-mention-notebook">{app.notebookLabel(note)}</span>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </Popover.Content>
      </Popover.Portal>
    </Popover.Root>
  )
}

export default function TaskDetail({ task }: { task: Task }) {
  const app = useApp()
  const blocked = useBlocked()
  const [statusOpen, setStatusOpen] = useState(false)
  const [priorityOpen, setPriorityOpen] = useState(false)
  const [tagsOpen, setTagsOpen] = useState(false)
  const [whenOpen, setWhenOpen] = useState(false)
  const [repeatOpen, setRepeatOpen] = useState(false)
  const [reminderOpen, setReminderOpen] = useState(false)

  const title = useDraft(task.title, (next) =>
    next.trim() ? updateTask(task, { title: next.trim() }) : title.reset(),
  )
  const description = useDraft(task.description, (next) => updateTask(task, { description: next }))

  const projects = app.projects.projects.filter(
    (p) => p.deletedAt === null || p.id === task.projectId,
  )
  const currentProject = task.projectId
    ? projects.find((p) => p.id === task.projectId)
    : undefined

  const zone = useSyncExternalStore(subscribeDisplayZone, displayZone)
  const currentDay = today()
  const due = dueState(task)
  const effectiveDue = effectiveDueDate(task, zone)

  // Derive schedule display in system time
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

  // Status stepper state
  const statusIdx = Math.max(
    0,
    STATUS_STEP_ORDER.findIndex((s) => s.id === task.status),
  )
  const currentStatus = STATUS_STEP_ORDER[statusIdx] ?? STATUS_STEP_ORDER[1]
  const nextStatus = STATUS_STEP_ORDER[statusIdx + 1]

  // Priority state
  const currentPriority = priorities.find((p) => p.id === task.priority) ?? priorities[0]

  // Tags state
  const tags = task.tags ?? []

  // Repeat state
  const repeatDisabled = blocked || task.status === 'done' || task.status === 'cancelled'
  const repeatText = repeatShortLabel(task.repeat ?? null)

  // Reminders state
  const { status: notifStatus, snoozes } = useReminderState()
  const anchor = reminderAnchor(task)
  const chosenReminders = [...taskReminders(task, anchor?.kind)].sort((a, b) => a - b)
  const availableReminders = anchor
    ? reminderChoices(task).filter((minutes) => !chosenReminders.includes(minutes))
    : []
  const now = Date.now()
  const activeSnoozes = snoozes.filter((s) => s.taskId === task.id && s.until > now)

  const handleScheduleChange = (next: {
    date: string | null
    time: string | null
    endTime?: string | null
  }) => applyTaskScheduleChange(task, next, zone, app.setProjectNotice)

  const whenTimeText = scheduleTime
    ? scheduleEndTime
      ? `${formatTime12(scheduleTime)} – ${formatTime12(scheduleEndTime)}`
      : formatTime12(scheduleTime)
    : task.schedule?.kind === 'allDay'
      ? 'All day'
      : ''

  const isClosed = task.status === 'done' || task.status === 'cancelled'
  const whenToneClass =
    displayDate && !isClosed && (due === 'late' || due === 'soon') ? ` is-${due}` : ''

  return (
    <aside className="task-detail" aria-label="Task details" data-pane="task">
      <div className="pane-bar" data-tauri-drag-region>
        <div
          className={`task-detail-project-pill${currentProject ? ' has-project' : ''}`}
          style={
            currentProject
              ? ({ '--prop-color': notebookColorValue(currentProject.color) } as CSSProperties)
              : undefined
          }
        >
          {currentProject ? (
            <ProjectRing project={currentProject} ratio={null} />
          ) : (
            <Inbox aria-hidden="true" className="ui-icon" />
          )}
          <select
            id="task-project"
            className="task-detail-project-select"
            aria-label="Project"
            value={task.projectId ?? ''}
            disabled={blocked}
            onChange={(event) => moveTask(task, event.target.value || null)}
          >
            <option value="">Inbox</option>
            {projects.map((project) => (
              <option key={project.id} value={project.id}>
                {project.name}
              </option>
            ))}
          </select>
          <ChevronDown aria-hidden="true" className="ui-icon task-detail-project-chevron" />
        </div>
        <span className="pane-spacer" data-tauri-drag-region />
        <AppTooltip instant label="Delete task" disabled={blocked}>
          <button
            className="icon-btn"
            aria-label="Delete task"
            disabled={blocked}
            onClick={() => {
              app.setSelectedTaskId(null)
              deleteTask(task, app.setProjectNotice)
            }}
          >
            <Trash2 aria-hidden="true" />
          </button>
        </AppTooltip>
        <AppTooltip instant label="Close" shortcut="Esc">
          <button
            className="icon-btn"
            aria-label="Close task details"
            onClick={() => app.setSelectedTaskId(null)}
          >
            <X aria-hidden="true" />
          </button>
        </AppTooltip>
      </div>

      <div
        className="task-detail-body"
        onKeyDown={(event) => {
          if (event.key === 'Escape') app.setSelectedTaskId(null)
        }}
      >
        {/* Title */}
        <div className="task-detail-title">
          <TaskCheckbox task={task} disabled={blocked} />
          <textarea
            className={`task-title-input${isClosed ? ' is-closed' : ''}`}
            aria-label="Task title"
            rows={1}
            maxLength={500}
            disabled={blocked}
            {...title.props}
            onKeyDown={(event) => {
              if (event.key === 'Enter') {
                event.preventDefault()
                event.currentTarget.blur()
              }
              if (event.key === 'Escape') title.reset()
            }}
          />
        </div>

        {/* Metadata Pill Strip: ClickUp-style Status Split Pill + Quick Done + Priority */}
        <div className="task-detail-chips">
          <div className="status-control-group">
            <div className={`status-split-pill is-${task.status}`}>
              <Popover.Root open={statusOpen && !blocked} onOpenChange={setStatusOpen}>
                <Popover.Trigger asChild>
                  <button
                    type="button"
                    className="status-split-main"
                    aria-label={`Status: ${currentStatus.label}`}
                    disabled={blocked}
                  >
                    <span className="truncate">{currentStatus.label}</span>
                  </button>
                </Popover.Trigger>
                <Popover.Portal>
                  <Popover.Content
                    className="popover detail-menu-popover status-menu-popover"
                    align="start"
                    sideOffset={6}
                    collisionPadding={8}
                    aria-label="Choose status"
                  >
                    {STATUS_STEP_ORDER.map((status) => (
                      <button
                        key={status.id}
                        type="button"
                        className={`detail-menu-item status-menu-item${task.status === status.id ? ' is-selected' : ''}`}
                        onClick={() => {
                          setTaskStatus(task, status.id)
                          setStatusOpen(false)
                        }}
                      >
                        <span className={`status-menu-ring is-${status.id}`} aria-hidden="true" />
                        <span className="detail-menu-item-label status-menu-text">
                          {status.label}
                        </span>
                        {task.status === status.id && <Check aria-hidden="true" className="ui-icon" />}
                      </button>
                    ))}
                  </Popover.Content>
                </Popover.Portal>
              </Popover.Root>

              {nextStatus && (
                <AppTooltip
                  instant
                  label={`Next status [${nextStatus.label.toUpperCase()}]`}
                  disabled={blocked}
                >
                  <button
                    type="button"
                    className="status-split-next"
                    aria-label={`Next status: ${nextStatus.label}`}
                    disabled={blocked}
                    onClick={() => setTaskStatus(task, nextStatus.id)}
                  >
                    <svg viewBox="0 0 12 12" className="status-play-caret" aria-hidden="true">
                      <path d="M4 2.5 8.5 6 4 9.5Z" fill="currentColor" />
                    </svg>
                  </button>
                </AppTooltip>
              )}
            </div>

            <AppTooltip
              instant
              label={task.status === 'done' ? 'Reopen task' : 'Mark as Done'}
              disabled={blocked}
            >
              <button
                type="button"
                className={`status-done-btn${task.status === 'done' ? ' is-reopen' : ''}`}
                aria-label={task.status === 'done' ? 'Reopen task' : 'Mark as Done'}
                disabled={blocked}
                onClick={() => setTaskStatus(task, task.status === 'done' ? 'todo' : 'done')}
              >
                {task.status === 'done' ? (
                  <Undo2 aria-hidden="true" className="ui-icon" />
                ) : (
                  <Check aria-hidden="true" className="ui-icon" />
                )}
              </button>
            </AppTooltip>
          </div>

          {/* Priority Chip */}
          <Popover.Root open={priorityOpen && !blocked} onOpenChange={setPriorityOpen}>
            <Popover.Trigger asChild>
              <button
                type="button"
                className="detail-chip is-priority"
                data-priority={task.priority}
                aria-label={`Priority: ${currentPriority.label}`}
                disabled={blocked}
              >
                <Flag aria-hidden="true" className="ui-icon" />
                <span>{task.priority === 0 ? 'Priority' : currentPriority.label}</span>
              </button>
            </Popover.Trigger>
            <Popover.Portal>
              <Popover.Content
                className="popover detail-menu-popover"
                align="start"
                sideOffset={5}
                collisionPadding={8}
                aria-label="Choose priority"
              >
                {priorities.map((priority) => (
                  <button
                    key={priority.id}
                    type="button"
                    className={`detail-menu-item is-priority-opt${task.priority === priority.id ? ' is-selected' : ''}`}
                    data-priority={priority.id}
                    onClick={() => {
                      updateTask(task, { priority: priority.id as Priority })
                      setPriorityOpen(false)
                    }}
                  >
                    <Flag aria-hidden="true" className="ui-icon" />
                    <span className="detail-menu-item-label">{priority.label}</span>
                    {task.priority === priority.id && <Check aria-hidden="true" className="ui-icon" />}
                  </button>
                ))}
              </Popover.Content>
            </Popover.Portal>
          </Popover.Root>
        </div>

        {/* Unified "When" Card: Date & Time + Repeat + Reminders */}
        <div className="task-when-card">
          <div className="task-when-top">
            <Popover.Root open={whenOpen && !blocked} onOpenChange={setWhenOpen}>
              <Popover.Trigger asChild>
                <button
                  type="button"
                  className={`task-when-trigger${displayDate ? ' has-date' : ''}${whenToneClass}`}
                  disabled={blocked}
                >
                  <Calendar aria-hidden="true" className="ui-icon" />
                  <span className="task-when-date">
                    {displayDate ? formatDate(displayDate, currentDay) : 'Set date & time'}
                  </span>
                  {whenTimeText && (
                    <>
                      <span className="task-when-sep" aria-hidden="true">
                        ·
                      </span>
                      <span className="task-when-time">
                        <CalendarClock aria-hidden="true" className="ui-icon" />
                        {whenTimeText}
                      </span>
                    </>
                  )}
                </button>
              </Popover.Trigger>
              <Popover.Portal>
                <Popover.Content
                  className="popover smart-date-popover"
                  align="start"
                  sideOffset={6}
                  collisionPadding={8}
                  aria-label="Task date and schedule"
                >
                  <SmartDatePicker
                    current={currentDay}
                    dueDate={displayDate}
                    dueTime={scheduleTime}
                    endTime={scheduleEndTime}
                    startDate={task.startDate}
                    repeat={task.repeat ?? null}
                    showStartTab
                    showRepeat={!repeatDisabled}
                    defaultDuration={app.appearance.defaultTaskDuration}
                    disabled={blocked}
                    onScheduleChange={handleScheduleChange}
                    onStartDateChange={(next) =>
                      updateTaskDate(task, 'startDate', next, app.setProjectNotice)
                    }
                    onRepeatChange={(next) => updateTask(task, { repeat: next })}
                    onClose={() => setWhenOpen(false)}
                  />
                </Popover.Content>
              </Popover.Portal>
            </Popover.Root>
            {task.startDate && (
              <span className="task-when-start">
                Start {formatDate(task.startDate, currentDay)}
              </span>
            )}
          </div>

          <div className="task-when-meta">
            {/* Repeat Popover Chip */}
            <Popover.Root open={repeatOpen && !repeatDisabled} onOpenChange={setRepeatOpen}>
              <Popover.Trigger asChild>
                <button
                  type="button"
                  className={`when-mini-chip${repeatText ? ' is-active' : ''}`}
                  disabled={repeatDisabled}
                  aria-label={repeatText ? `Repeat: ${repeatText}` : 'Set repeat'}
                >
                  <Repeat aria-hidden="true" className="ui-icon" />
                  <span>{repeatText ?? 'Repeat'}</span>
                </button>
              </Popover.Trigger>
              <Popover.Portal>
                <Popover.Content
                  className="popover detail-repeat-popover"
                  align="start"
                  sideOffset={5}
                  collisionPadding={8}
                  aria-label="Repeat settings"
                >
                  <RepeatEditor task={task} disabled={repeatDisabled} />
                </Popover.Content>
              </Popover.Portal>
            </Popover.Root>

            {/* Active Reminders */}
            {anchor &&
              chosenReminders.map((minutes) => {
                const label = reminderLabel(minutes, anchor.kind)
                return (
                  <span key={minutes} className="when-mini-chip is-set">
                    <Bell aria-hidden="true" className="ui-icon" />
                    <span className="truncate">{label}</span>
                    <button
                      type="button"
                      className="when-mini-remove"
                      aria-label={`Remove reminder ${label}`}
                      disabled={blocked}
                      onClick={() =>
                        updateTask(task, {
                          reminders: chosenReminders.filter((v) => v !== minutes),
                        })
                      }
                    >
                      <X aria-hidden="true" />
                    </button>
                  </span>
                )
              })}

            {activeSnoozes.map((snooze) => (
              <span key={snooze.id} className="when-mini-chip is-set">
                <Bell aria-hidden="true" className="ui-icon" />
                <span>Snoozed</span>
                <button
                  type="button"
                  className="when-mini-remove"
                  aria-label="Cancel snooze"
                  disabled={blocked}
                  onClick={() => void cancelSnooze(snooze.id)}
                >
                  <X aria-hidden="true" />
                </button>
              </span>
            ))}

            {/* Add Reminder Trigger */}
            {anchor && chosenReminders.length < maxReminders && availableReminders.length > 0 && (
              <Popover.Root open={reminderOpen && !blocked} onOpenChange={setReminderOpen}>
                <Popover.Trigger asChild>
                  <button
                    type="button"
                    className="when-mini-chip"
                    aria-label="Add reminder"
                    disabled={blocked}
                  >
                    {chosenReminders.length > 0 ? (
                      <Plus aria-hidden="true" className="ui-icon" />
                    ) : (
                      <>
                        <Bell aria-hidden="true" className="ui-icon" />
                        <span>Remind</span>
                      </>
                    )}
                  </button>
                </Popover.Trigger>
                <Popover.Portal>
                  <Popover.Content
                    className="popover detail-menu-popover"
                    align="start"
                    sideOffset={5}
                    collisionPadding={8}
                    aria-label="Add reminder"
                  >
                    {availableReminders.map((minutes) => (
                      <button
                        key={minutes}
                        type="button"
                        className="detail-menu-item"
                        onClick={() => {
                          updateTask(task, {
                            reminders: [...chosenReminders, minutes].sort((a, b) => a - b),
                          })
                          if (notifStatus === 'notDetermined') void requestReminderPermission()
                          setReminderOpen(false)
                        }}
                      >
                        <Bell aria-hidden="true" className="ui-icon" />
                        <span className="detail-menu-item-label">
                          {reminderLabel(minutes, anchor.kind)}
                        </span>
                      </button>
                    ))}
                  </Popover.Content>
                </Popover.Portal>
              </Popover.Root>
            )}

            {/* Compact Notification-Off Action */}
            {anchor && chosenReminders.length > 0 && (notifStatus === 'notDetermined' || notifStatus === 'denied') && (
              <AppTooltip
                instant
                label={
                  notifStatus === 'notDetermined'
                    ? 'Notifications are off — click to enable'
                    : 'Notifications blocked — open system settings'
                }
              >
                <button
                  type="button"
                  className="when-mini-chip is-warning when-notif-btn"
                  onClick={() =>
                    void (notifStatus === 'notDetermined'
                      ? requestReminderPermission()
                      : openReminderSettings())
                  }
                >
                  <Bell aria-hidden="true" className="ui-icon" />
                  <span>{notifStatus === 'notDetermined' ? 'Enable' : 'Settings'}</span>
                </button>
              </AppTooltip>
            )}
          </div>
        </div>

        {/* Description */}
        <textarea
          id="task-description"
          className="field task-detail-desc"
          aria-label="Description"
          placeholder="Add notes or details…"
          rows={3}
          maxLength={10_000}
          disabled={blocked}
          {...description.props}
        />

        {/* Subtasks */}
        <div className="task-detail-subtasks">
          <TaskChecklist task={task} disabled={blocked} />
        </div>
      </div>

      {/* Dedicated Tags Section (above footer) */}
      <div className="task-detail-tags-bar" aria-label="Tags">
        {tags.map((tag) => (
          <span className="chip detail-tag-chip" data-tone={tagTone(tag)} data-tag={tag} key={tag}>
            #{tag}
            <button
              type="button"
              className="task-tag-remove"
              aria-label={`Remove tag ${tag}`}
              disabled={blocked}
              onClick={() => updateTask(task, { tags: tags.filter((item) => item !== tag) })}
            >
              <X aria-hidden="true" />
            </button>
          </span>
        ))}

        <Popover.Root open={tagsOpen && !blocked} onOpenChange={setTagsOpen}>
          <Popover.Trigger asChild>
            <button
              type="button"
              className="detail-tag-add-btn"
              aria-label="Add tag"
              disabled={blocked}
            >
              <Hash aria-hidden="true" className="ui-icon" />
              <span>{tags.length ? 'Add' : 'Add tag'}</span>
            </button>
          </Popover.Trigger>
          <Popover.Portal>
            <Popover.Content
              className="popover detail-tags-popover"
              side="top"
              align="start"
              sideOffset={6}
              collisionPadding={8}
              aria-label="Edit tags"
            >
              <TaskTagsEditor id="task-tags" task={task} disabled={blocked} />
            </Popover.Content>
          </Popover.Portal>
        </Popover.Root>
      </div>

      <div className="task-detail-footer">
        <span>
          Created {when(task.created)} · Edited {when(task.updated)}
        </span>
        <MentionsButton taskId={task.id} />
      </div>
    </aside>
  )
}
