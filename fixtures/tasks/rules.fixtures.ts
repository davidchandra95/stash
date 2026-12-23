import { it } from 'vitest'
import { writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import {
  describeFilter,
  filterGroups,
  newTaskDefaults,
  openFilterCount,
  type FilterDate,
  type FilterStatus,
  type TaskFilter,
} from '../../src/projects/filters'
import type { Priority, Project, Task, TaskStatus } from '../../src/projects/model'
import {
  hasUpcomingReminder,
  isCurrentSnooze,
  parseSnooze,
  recentReminders,
  reminderAnchor,
  reminderChoices,
  reminderEntries,
  reminderTime,
  setDefaultReminderOffsets,
  staleOverdue,
} from '../../src/projects/reminders'
import { formatRepeat, nextOccurrence, type TaskRepeat } from '../../src/projects/repeat'
import { addDays } from '../../src/projects/schedule'

/**
 * Records what the current app does with made-up repeats, saved filters and reminders.
 * STASH_RULES_CASES, STASH_RULES_SEED and STASH_RULES_OUT (a folder) produce a larger private run.
 */
const cases = Number(process.env.STASH_RULES_CASES ?? 200)
const seed = Number(process.env.STASH_RULES_SEED ?? 20261223)
const out = process.env.STASH_RULES_OUT ?? resolve('fixtures/tasks')

let state = seed >>> 0
const int = (n: number) => {
  state = (state + 0x6d2b79f5) >>> 0
  let t = state
  t = Math.imul(t ^ (t >>> 15), t | 1)
  t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
  return Math.floor((((t ^ (t >>> 14)) >>> 0) / 4294967296) * n)
}
const pick = <T>(list: readonly T[]) => list[int(list.length)]
const some = <T>(list: readonly T[], one = 3) => list.filter(() => !int(one))
const write = (name: string, list: unknown[]) =>
  writeFileSync(resolve(out, name), '[\n' + list.map((item) => JSON.stringify(item)).join(',\n') + '\n]\n')
const references = ['2026-11-03', '2026-12-31', '2028-02-29', '2027-01-31', '2026-02-28', '2027-03-01']

it('writes repeats.json', () => {
  write(
    'repeats.json',
    Array.from({ length: cases * 3 }, () => {
      const unit = pick(['day', 'week', 'month', 'year'] as const)
      const from = int(4) ? 'schedule' : 'completion'
      const repeat: TaskRepeat = { unit, interval: int(4) ? 1 + int(4) : 1 + int(99), from }
      if (unit === 'week' && from === 'schedule' && int(3)) repeat.weekdays = some([1, 2, 3, 4, 5, 6, 7])
      if ((unit === 'month' || unit === 'year') && !int(3)) repeat.monthDay = 28 + int(4)
      const day = addDays(pick(references), int(9) - 4)
      const today = addDays(day, int(3) ? int(9) - 4 : int(800) - 100)
      const next = nextOccurrence(repeat, day, today)
      return { repeat, day, today, next: next.date, monthDay: next.repeat.monthDay ?? null, label: formatRepeat(repeat) }
    }),
  )
})

it('writes filters.json', () => {
  write(
    'filters.json',
    Array.from({ length: cases }, () => {
      const today = pick(references)
      const tags = ['work', 'home', 'café']
      const tasks = Array.from({ length: int(16) }, (_, i) => {
        const status = pick<TaskStatus>(['todo', 'todo', 'doing', 'done', 'cancelled'])
        return {
          id: `t${i}`,
          title: '',
          status,
          projectId: pick([null, 'p0', 'p1', 'p2']),
          priority: int(4) as Priority,
          dueDate: int(4) ? addDays(today, int(14) - 4) : null,
          tags: some(tags),
          sort: int(4),
          created: int(5),
          completedAt: status === 'done' ? int(5) : null,
          deletedAt: int(8) ? null : 1,
        } as unknown as Task
      })
      const projects = ['p0', 'p1', 'p2'].map(
        (id, i) => ({ id, name: ['Launch', 'Garden', 'Zine'][i], deletedAt: int(4) ? null : 1 }) as unknown as Project,
      )
      const filter: TaskFilter = {
        id: 'f',
        name: 'Filter',
        projects: int(2) ? some(['inbox', 'p0', 'p1', 'p2']) : [],
        tags: int(2) ? some(tags) : [],
        priorities: int(2) ? some([3, 2, 1, 0] as const, 2) : [],
        dates: int(2) ? some<FilterDate>(['overdue', 'today', 'tomorrow', 'next7', 'later', 'none']) : [],
        status: pick<FilterStatus>(['open', 'open', 'done', 'all']),
      }
      return {
        today,
        filter,
        tasks,
        projects,
        groups: filterGroups(tasks, filter, today).map((group) => [group.label, group.tasks.map((task) => task.id)]),
        open: openFilterCount(tasks, filter, today),
        description: describeFilter(filter, projects),
        newTask: newTaskDefaults(filter),
      }
    }),
  )
})

it('writes reminders.json', () => {
  const zones = ['Asia/Jakarta', 'America/New_York', 'Australia/Lord_Howe', 'UTC', 'Asia/Kathmandu']
  // Around the days that clocks change, where New York skips 02:30 and later repeats 01:30.
  const days = ['2026-03-08', '2026-11-01', '2026-04-05', '2026-10-04', '2026-12-31']
  const minutes = [0, 5, 15, 30, 60, 90, 120, 1440, 2880, 10080]
  write(
    'reminders.json',
    Array.from({ length: cases }, () => {
      const zone = pick(zones)
      const day = pick(days)
      const now = Date.parse(`${day}T00:00:00Z`) + int(2880) * 60_000
      const defaults = [pick([0, 15, null]), pick([0, 1440, null])]
      setDefaultReminderOffsets(defaults[0], defaults[1])
      const tasks = Array.from({ length: int(8) }, (_, i) => {
        const start = now + (int(4000) - 2000) * 60_000
        const date = addDays(day, int(9) - 4)
        const kind = int(5)
        return {
          id: `t${i}`,
          title: `Task ${i}`,
          status: pick<TaskStatus>(['todo', 'doing', 'todo', 'done', 'cancelled']),
          deletedAt: int(8) ? null : 1,
          dueDate: kind < 3 ? date : null,
          dueTime: kind < 2 ? pick(['01:30', '02:00', '02:30', '09:00', '23:45']) : null,
          schedule: kind === 3 ? { kind: 'point', start, timeZone: zone } : null,
          reminders: int(3) ? some(minutes, 4) : null,
        } as unknown as Task
      })
      const anchors = tasks.map((task) => reminderAnchor(task, zone))
      const ids = tasks.flatMap((task, i) => {
        const at = (anchors[i]?.at ?? now) + (int(4) ? 0 : 60_000)
        return [`stash.task.${task.id}.${pick(minutes)}.${at}`, `stash.snooze.${task.id}.${at}.${now + 600_000}`]
      })
      ids.push('stash.snooze.t1.x.y', 'other', `stash.task.gone.0.${now - 1}`, `stash.snooze.gone.${now}.${now}`)
      const recorded = {
        zone,
        now,
        defaults,
        tasks,
        anchors: anchors.map((anchor) => anchor && [anchor.at, anchor.kind]),
        upcoming: tasks.map((task) => hasUpcomingReminder(task, now, zone)),
        choices: tasks.map((task) => reminderChoices(task, zone)),
        entries: reminderEntries(tasks, now, 6, zone).map((entry) => [entry.id, entry.title, entry.body, entry.fireAt]),
        recent: recentReminders(tasks, now, zone).map((item) => [item.id, item.taskId, item.title, item.at, item.label]),
        times: anchors.flatMap((anchor) => (anchor ? [reminderTime(anchor.at, now, zone)] : [])),
        ids,
        stale: staleOverdue(ids, tasks, now, zone),
        snoozed: ids.filter((id) => {
          const snooze = parseSnooze(id)
          return snooze && isCurrentSnooze(snooze, tasks, zone)
        }),
      }
      setDefaultReminderOffsets(0, 0)
      return recorded
    }),
  )
})
