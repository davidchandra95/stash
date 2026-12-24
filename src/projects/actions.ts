import { nextOccurrence, repeatAnchor, shiftSchedule } from './repeat'
import { reopenChecklist, type ChecklistItem } from './checklist'
import {
  addDays,
  dayAt,
  effectiveDueDate,
  resolveWallTime,
  schedulePatch,
  type TaskSchedule,
} from './schedule'
import { newId, projectStore } from './store'
import {
  bySort,
  dayNumber,
  daysBetween,
  formatDate,
  sortBetween,
  today,
  type Project,
  type Task,
  type TaskStatus,
} from './model'

export interface ProjectNotice {
  message: string
  /** Optional highlighted segment (e.g. target date) rendered with underline emphasis. */
  emphasis?: string
  undo?: () => void
}

/** Shows an undo notice; the app supplies it. */
export type Notify = (notice: ProjectNotice | null) => void

const weekdayLong = new Intl.DateTimeFormat('en-US', { weekday: 'long', timeZone: 'UTC' })

/** Formats a YYYY-MM-DD date naturally for timeline toasts ("Today", "Tomorrow", "Saturday", or "Dec 15"). */
export function formatTimelineDay(date: string, current = today()): string {
  const diff = daysBetween(current, date)
  if (diff === 0) return 'Today'
  if (diff === 1) return 'Tomorrow'
  if (diff === -1) return 'Yesterday'
  if (diff >= 2 && diff <= 6) {
    return weekdayLong.format(new Date(dayNumber(date) * 86_400_000))
  }
  return formatDate(date, current)
}

// Failures are shown from the store's saveError, so callers don't handle them.
const save = (changes: Parameters<typeof projectStore.save>[0]) =>
  void projectStore.save(changes).catch(() => {})
const live = () => {
  const { projects, tasks } = projectStore.getSnapshot()
  return {
    projects: projects.filter((p) => p.deletedAt === null),
    tasks: tasks.filter((t) => t.deletedAt === null),
  }
}
const latest = (task: Task) =>
  projectStore.getSnapshot().tasks.find((t) => t.id === task.id) ?? task

// Completion happens from places with no notice of their own, such as a note's task mention.
let repeatNotify: Notify = () => {}
/** The app supplies the notice that offers to undo completing a repeating task. */
export function setRepeatNotify(notify: Notify) {
  repeatNotify = notify
}

/**
 * The task keeps its ID and moves to its next date, so note mentions follow the routine. The
 * finished occurrence stays behind as an ordinary done task. Both save in one transaction.
 */
function completeOccurrence(original: Task, next: Task) {
  const repeat = next.repeat!
  const zone = next.schedule && next.schedule.kind !== 'allDay' ? next.schedule.timeZone : undefined
  const current = dayAt(Date.now(), zone)
  const anchor = repeatAnchor(next) ?? current
  const occurrence = nextOccurrence(repeat, anchor, current)
  // Beyond year 9999 there is no date to store, so the series ends here.
  if (occurrence.date.length !== 10) return save({ tasks: [next] })
  const days = daysBetween(anchor, occurrence.date)
  const shift = (date: string | null) => (date ? addDays(date, days) : null)
  const dated = !next.schedule || next.dueDate
  const upcoming: Task = {
    ...next,
    status: 'todo',
    completedAt: null,
    startDate: shift(next.startDate),
    // A dateless task gets its first date here, which is what it returned to.
    dueDate: dated ? (shift(next.dueDate) ?? occurrence.date) : null,
    schedule: next.schedule ? shiftSchedule(next.schedule, days) : next.schedule,
    repeat: occurrence.repeat,
    checklist: reopenChecklist(next.checklist),
  }
  const history: Task = {
    ...next,
    id: newId(),
    repeat: null,
    completedAt: null,
    created: Date.now(),
    updated: Date.now(),
    revision: 0,
  }
  save({ tasks: [upcoming, history] })
  repeatNotify({
    message: `Completed “${next.title}”. Next: ${formatDate(occurrence.date, current)}`,
    undo: () => {
      const moved = latest(upcoming)
      const finished = latest(history)
      save({
        tasks: [
          {
            ...moved,
            status: original.status,
            startDate: original.startDate,
            dueDate: original.dueDate,
            schedule: original.schedule ?? null,
            repeat: original.repeat,
            checklist: original.checklist,
          },
          { ...finished, deletedAt: Date.now() },
        ],
      })
    },
  })
}

export function updateTask(task: Task, patch: Partial<Task>) {
  const original = latest(task)
  const next = { ...original, ...patch }
  if ('dueDate' in patch && !('dueLinked' in patch)) next.dueLinked = false
  if (!next.dueDate) next.dueTime = null
  if (next.status === 'done' && original.status !== 'done' && next.repeat)
    completeOccurrence(original, next)
  else save({ tasks: [next] })
}
/** Edits the subtasks of the latest version of a task, so quick edits don't overwrite each other. */
export function editChecklist(task: Task, change: (list: ChecklistItem[]) => ChecklistItem[]) {
  const current = latest(task)
  const list = current.checklist ?? []
  const next = change(list)
  if (next !== list) save({ tasks: [{ ...current, checklist: next }] })
}
export function setTaskStatus(task: Task, status: TaskStatus) {
  updateTask(task, { status })
}
/** The checkbox: done tasks reopen as to do; anything else completes. */
export function toggleTask(task: Task) {
  setTaskStatus(task, latest(task).status === 'done' ? 'todo' : 'done')
}
/** Shift-click on the checkbox: doing tasks reset to to do; anything else becomes doing. */
export function toggleTaskDoing(task: Task) {
  setTaskStatus(task, latest(task).status === 'doing' ? 'todo' : 'doing')
}
/** New tasks go to the top of To do. */
export function buildTask(
  projectId: string | null,
  title: string,
  fields: Partial<
    Pick<
      Task,
      | 'description'
      | 'status'
      | 'priority'
      | 'dueDate'
      | 'dueTime'
      | 'schedule'
      | 'dueLinked'
      | 'repeat'
      | 'tags'
    >
  > = {},
): Task {
  const siblings = live().tasks.filter((t) => t.projectId === projectId && t.status === 'todo')
  const first = siblings.sort(bySort)[0]
  const at = Date.now()
  const task: Task = {
    id: newId(),
    title: title.trim(),
    description: '',
    status: 'todo',
    projectId,
    priority: 0,
    startDate: null,
    dueDate: null,
    dueTime: null,
    schedule: null,
    dueLinked: false,
    repeat: null,
    completedAt: null,
    sort: sortBetween(undefined, first?.sort),
    deletedAt: null,
    created: at,
    updated: at,
    revision: 0,
    ...fields,
  }
  return task
}
export function createTask(...args: Parameters<typeof buildTask>): Task {
  const task = buildTask(...args)
  save({ tasks: [task] })
  return task
}
/** Creates Inbox tasks in one save, keeping their order at the top of To do. */
export function createInboxTasks(rows: { title: string; done: boolean; doing?: boolean }[]): Task[] {
  const first = live().tasks.filter((t) => t.projectId === null && t.status === 'todo').sort(bySort)[0]
  let previous: number | undefined
  const tasks = rows.map(({ title, done, doing }) => {
    previous = sortBetween(previous, first?.sort)
    const status: TaskStatus = done ? 'done' : doing ? 'doing' : 'todo'
    return { ...buildTask(null, title, { status }), sort: previous }
  })
  save({ tasks })
  return tasks
}
/** Creates multiple structured tasks (e.g. from Ramble) in one save, preserving order per project. */
export function createRambleTasks(
  rows: {
    title: string
    description?: string
    projectId: string | null
    dueDate?: string | null
    dueTime?: string | null
    priority?: Task['priority']
    tags?: string[]
  }[],
  notify?: Notify,
): Task[] {
  const valid = rows.filter((row) => row.title.trim())
  if (!valid.length) return []
  const existing = live().tasks
  const firstByProject = new Map<string | null, number | undefined>()
  const prevByProject = new Map<string | null, number | undefined>()
  const tasks = valid.map((row) => {
    const pid = row.projectId ?? null
    if (!firstByProject.has(pid)) {
      const first = existing.filter((t) => t.projectId === pid && t.status === 'todo').sort(bySort)[0]
      firstByProject.set(pid, first?.sort)
    }
    const sort = sortBetween(prevByProject.get(pid), firstByProject.get(pid))
    prevByProject.set(pid, sort)
    const dueDate = row.dueDate ?? null
    const dueTime = dueDate ? (row.dueTime ?? null) : null
    return {
      ...buildTask(pid, row.title, {
        description: row.description?.trim() ?? '',
        dueDate,
        dueTime,
        priority: row.priority ?? 0,
        tags: row.tags?.length ? row.tags : undefined,
      }),
      sort,
    }
  })
  save({ tasks })
  notify?.({
    message: tasks.length === 1 ? `Added “${tasks[0].title}”` : `Added ${tasks.length} tasks`,
    undo: () => {
      const at = Date.now()
      save({ tasks: tasks.map((task) => ({ ...latest(task), deletedAt: at })) })
    },
  })
  return tasks
}
export async function createTaskConfirmed(...args: Parameters<typeof buildTask>): Promise<Task> {
  const task = buildTask(...args)
  await projectStore.save({ tasks: [task] })
  return latest(task)
}
export function moveTask(task: Task, projectId: string | null) {
  const last = live()
    .tasks.filter((t) => t.projectId === projectId)
    .sort(bySort)
    .at(-1)
  updateTask(task, { projectId, notebookId: null, sort: sortBetween(last?.sort) })
}
/** Places `task` between two neighbours in its group. */
export function reorderTask(task: Task, before?: Task, after?: Task) {
  updateTask(task, { sort: sortBetween(before?.sort, after?.sort) })
}

/** Updates a task's start or due date manually and emits a timeline toast with Undo. */
export function updateTaskDate(
  task: Task,
  field: 'startDate' | 'dueDate',
  nextDate: string | null,
  notify?: Notify,
) {
  const original = latest(task)
  const prevValue = field === 'dueDate' ? effectiveDueDate(original) : original[field]
  if (prevValue === nextDate) return
  updateTask(original, { [field]: nextDate })
  const label =
    field === 'startDate'
      ? nextDate
        ? 'Start date updated to'
        : 'Start date cleared'
      : nextDate
        ? 'Date updated to'
        : 'Date cleared'
  notify?.({
    message: label,
    emphasis: nextDate ? formatTimelineDay(nextDate) : undefined,
    undo: () => {
      const current = latest(original)
      save({
        tasks: [
          {
            ...current,
            startDate: original.startDate,
            dueDate: original.dueDate,
            dueTime: original.dueTime,
            dueLinked: original.dueLinked ?? false,
          },
        ],
      })
    },
  })
}

/** Applies a SmartDatePicker date/time/range selection to a task in the given IANA zone. */
export function applyTaskScheduleChange(
  task: Task,
  next: { date: string | null; time: string | null; endTime?: string | null },
  zone: string,
  notify?: Notify,
) {
  if (!next.date) {
    if (task.schedule || task.dueTime) {
      updateTask(task, {
        schedule: null,
        dueDate: null,
        dueTime: null,
        dueLinked: false,
      })
      notify?.({ message: 'Date cleared' })
    } else {
      updateTaskDate(task, 'dueDate', null, notify)
    }
    return
  }
  if (next.time) {
    try {
      const start = resolveWallTime(next.date, next.time, zone)
      let schedule: TaskSchedule
      if (next.endTime) {
        const endDate = next.endTime <= next.time ? addDays(next.date, 1) : next.date
        schedule = {
          kind: 'range',
          start,
          end: resolveWallTime(endDate, next.endTime, zone),
          timeZone: zone,
        }
      } else {
        schedule = { kind: 'point', start, timeZone: zone }
      }
      updateTask(task, {
        schedule,
        dueLinked: true,
        dueDate: null,
        dueTime: null,
      })
    } catch {
      updateTask(task, { dueDate: next.date, dueTime: next.time, schedule: null, dueLinked: false })
    }
    return
  }
  // Date only (All day)
  if (task.schedule || task.dueTime) {
    updateTask(task, {
      schedule: null,
      dueLinked: false,
      dueDate: next.date,
      dueTime: null,
    })
  } else {
    updateTaskDate(task, 'dueDate', next.date, notify)
  }
}

/** Reschedules a task to a target day (e.g. via drag-and-drop in Today / Next 7 Days) with Undo. */
export function rescheduleTask(
  task: Task,
  nextDate: string,
  sort?: number,
  notify?: Notify,
) {
  const original = latest(task)
  const prevDue = effectiveDueDate(original)
  const patch: Partial<Task> = {}
  if (sort !== undefined) patch.sort = sort
  if (prevDue !== nextDate) {
    if (original.schedule && original.dueLinked) {
      const delta = prevDue ? daysBetween(prevDue, nextDate) : 0
      patch.schedule = shiftSchedule(original.schedule, delta)
    } else {
      patch.dueDate = nextDate
      patch.dueLinked = false
    }
  }
  updateTask(original, patch)
  if (prevDue !== nextDate) {
    notify?.({
      message: 'Date updated to',
      emphasis: formatTimelineDay(nextDate),
      undo: () => {
        const current = latest(original)
        save({
          tasks: [
            {
              ...current,
              dueDate: original.dueDate,
              dueTime: original.dueTime,
              dueLinked: original.dueLinked ?? false,
              schedule: original.schedule ?? null,
              sort: original.sort,
            },
          ],
        })
      },
    })
  }
}
export function deleteTask(task: Task, notify: Notify) {
  const original = latest(task)
  save({ tasks: [{ ...original, deletedAt: Date.now() }] })
  notify({
    message: `Deleted “${original.title}”`,
    undo: () => save({ tasks: [{ ...original, deletedAt: null }] }),
  })
}

/** Brings a task back from Trash. Its project may have gone since, which leaves the Inbox. */
export function restoreTask(task: Task) {
  const original = latest(task)
  const project = live().projects.some((p) => p.id === original.projectId)
    ? original.projectId
    : null
  save({ tasks: [{ ...original, projectId: project, deletedAt: null }] })
}

export type ProjectFields = Pick<
  Project,
  'name' | 'description' | 'status' | 'startDate' | 'endDate' | 'notebookId' | 'color'
>
export function createProject(fields: ProjectFields): Project {
  const last = live().projects.sort(bySort).at(-1)
  const at = Date.now()
  const project: Project = {
    ...fields,
    id: newId(),
    completedAt: null,
    sort: sortBetween(last?.sort),
    deletedAt: null,
    created: at,
    updated: at,
    revision: 0,
  }
  save({ projects: [project] })
  return project
}
export function updateProject(project: Project, patch: Partial<Project>) {
  const current = projectStore.getSnapshot().projects.find((p) => p.id === project.id) ?? project
  save({ projects: [{ ...current, ...patch }] })
}
/** Deletes a project and either moves its tasks to the Inbox or deletes them too. */
export function deleteProject(project: Project, deleteTasks: boolean, notify: Notify) {
  const at = Date.now()
  const original = projectStore.getSnapshot().projects.find((p) => p.id === project.id) ?? project
  const tasks = live().tasks.filter((t) => t.projectId === project.id)
  const inboxEnd = live()
    .tasks.filter((t) => t.projectId === null)
    .sort(bySort)
    .at(-1)?.sort
  let sort = inboxEnd
  save({
    projects: [{ ...original, deletedAt: at }],
    tasks: tasks.map((t) =>
      deleteTasks
        ? { ...t, deletedAt: at }
        : { ...t, projectId: null, sort: (sort = sortBetween(sort)) },
    ),
  })
  notify({
    message: deleteTasks
      ? `Deleted “${original.name}” and its tasks`
      : `Deleted “${original.name}”. Its tasks moved to the Inbox.`,
    undo: () => save({ projects: [{ ...original, deletedAt: null }], tasks }),
  })
}

/** Calendar writes wait for confirmation; undo changes only scheduling fields. */
export async function saveTaskSchedule(task: Task, schedule: TaskSchedule | null, notify?: Notify) {
  const original = latest(task)
  const patch = schedulePatch(original, schedule)
  await projectStore.save({ tasks: [{ ...original, ...patch }] })
  const saved = latest(task)
  if (JSON.stringify(saved.schedule) !== JSON.stringify(patch.schedule)) return
  const day =
    schedule?.kind === 'allDay'
      ? schedule.start
      : schedule
        ? dayAt(schedule.start, schedule.timeZone)
        : null
  notify?.({
    message: day ? 'Schedule updated to' : 'Schedule cleared',
    emphasis: day ? formatTimelineDay(day) : undefined,
    undo: () => {
      const current = latest(task)
      if (
        JSON.stringify(current.schedule) !== JSON.stringify(patch.schedule) ||
        current.dueLinked !== patch.dueLinked ||
        current.dueDate !== patch.dueDate ||
        current.dueTime !== patch.dueTime
      ) {
        notify({ message: 'The schedule changed again. Open task details to edit it.' })
        return
      }
      save({
        tasks: [
          {
            ...current,
            schedule: original.schedule ?? null,
            dueLinked: original.dueLinked ?? false,
            dueDate: original.dueDate,
            dueTime: original.dueTime,
          },
        ],
      })
    },
  })
}

export async function moveDueMarker(task: Task, date: string, notify?: Notify) {
  const original = latest(task)
  await projectStore.save({ tasks: [{ ...original, dueDate: date, dueLinked: false }] })
  notify?.({
    message: 'Date updated to',
    emphasis: formatTimelineDay(date),
    undo: () => {
      const current = latest(task)
      if (current.dueDate !== date || current.dueLinked) return
      save({
        tasks: [{ ...current, dueDate: effectiveDueDate(original), dueTime: original.dueTime }],
      })
    },
  })
}
