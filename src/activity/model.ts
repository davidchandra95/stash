import { addDays, dayAt, deviceZone } from '../projects/schedule'
import { daysBetween } from '../projects/model'
import type { Task } from '../projects/model'
import { weekStart, type Habit, type HabitCheckin } from '../habits/model'

/**
 * The Activity page: what was done on each day of the last year, from three places. Days are the
 * device's own calendar days, because the native note log groups them that way too.
 */
export type ActivitySource = 'all' | 'notes' | 'tasks' | 'habits'
export const activitySources: { id: ActivitySource; label: string }[] = [
  { id: 'all', label: 'All' },
  { id: 'notes', label: 'Notes' },
  { id: 'tasks', label: 'Tasks' },
  { id: 'habits', label: 'Habits' },
]
export interface DayActivity {
  /** Distinct notes edited. */
  notes: number
  /** Tasks completed. */
  tasks: number
  /** Habits checked off. */
  habits: number
}
export type ActivityMap = Map<string, DayActivity>
/** A day with edits, as the native store reports it. */
export interface NoteDay {
  date: string
  notes: number
}

/** Days the browser preview can tell apart: it has no edit log, only each note's last update. */
export function previewNoteDays(notes: readonly { updated: number }[], zone = deviceZone()): NoteDay[] {
  const counts = new Map<string, number>()
  for (const { updated } of notes) {
    const date = dayAt(updated, zone)
    counts.set(date, (counts.get(date) ?? 0) + 1)
  }
  return [...counts].sort(([a], [b]) => (a < b ? -1 : 1)).map(([date, notes]) => ({ date, notes }))
}

export const weeksShown = 53
/** Today in the device's time zone, as YYYY-MM-DD. */
export const deviceToday = (now = Date.now()) => dayAt(now, deviceZone())

export function buildActivity(
  noteDays: readonly NoteDay[],
  tasks: readonly Pick<Task, 'completedAt' | 'status' | 'deletedAt'>[],
  habits: readonly Pick<Habit, 'id' | 'deletedAt'>[],
  checkins: readonly Pick<HabitCheckin, 'habitId' | 'date' | 'done'>[],
  zone = deviceZone(),
): ActivityMap {
  const map: ActivityMap = new Map()
  const day = (date: string) => {
    let entry = map.get(date)
    if (!entry) map.set(date, (entry = { notes: 0, tasks: 0, habits: 0 }))
    return entry
  }
  for (const { date, notes } of noteDays) if (notes > 0) day(date).notes += notes
  for (const task of tasks)
    if (task.status === 'done' && task.completedAt !== null && task.deletedAt === null)
      day(dayAt(task.completedAt, zone)).tasks++
  const live = new Set(habits.filter((h) => h.deletedAt === null).map((h) => h.id))
  for (const checkin of checkins) if (checkin.done && live.has(checkin.habitId)) day(checkin.date).habits++
  return map
}

export function countOf(map: ActivityMap, date: string, source: ActivitySource) {
  const day = map.get(date)
  if (!day) return 0
  return source === 'all' ? day.notes + day.tasks + day.habits : day[source]
}

export interface ActivityCell {
  date: string
  count: number
  /** 0 for no activity, then 1–4 from light to heavy. */
  level: 0 | 1 | 2 | 3 | 4
  /** After today; drawn as nothing. */
  future: boolean
}
export interface ActivityGrid {
  /** Seven cells per week, Monday first, oldest week first. */
  weeks: ActivityCell[][]
  /** Month names with the week they start in. */
  months: { week: number; label: string }[]
}

const monthName = new Intl.DateTimeFormat('en-US', { month: 'short', timeZone: 'UTC' })
const monthOf = (date: string) => monthName.format(new Date(`${date}T00:00:00Z`))

/**
 * Levels split the busy days of the shown weeks into quarters, so one heavy day doesn't wash out
 * the rest, and the busiest day is always the darkest.
 */
function levelFor(count: number, cuts: readonly number[], max: number): ActivityCell['level'] {
  if (count <= 0) return 0
  if (count >= max) return 4
  return (1 + cuts.filter((cut) => count > cut).length) as ActivityCell['level']
}
/** The top of each of the first three quarters of the active days' counts. */
export function quartileCuts(counts: number[]) {
  const sorted = counts.filter((n) => n > 0).sort((a, b) => a - b)
  if (!sorted.length) return [0, 0, 0]
  const at = (p: number) => sorted[Math.max(0, Math.ceil(p * sorted.length) - 1)]
  return [at(0.25), at(0.5), at(0.75)]
}

export function activityGrid(map: ActivityMap, source: ActivitySource, current: string): ActivityGrid {
  const first = weekStart(addDays(current, -(weeksShown - 1) * 7))
  const dates = Array.from({ length: weeksShown * 7 }, (_, i) => addDays(first, i))
  const counts = dates.filter((d) => d <= current).map((d) => countOf(map, d, source))
  const cuts = quartileCuts(counts)
  const max = Math.max(0, ...counts)
  const weeks: ActivityCell[][] = []
  const months: ActivityGrid['months'] = []
  dates.forEach((date, i) => {
    const week = Math.floor(i / 7)
    const count = date > current ? 0 : countOf(map, date, source)
    ;(weeks[week] ??= []).push({ date, count, level: levelFor(count, cuts, max), future: date > current })
  })
  weeks.forEach((cells, week) => {
    const label = monthOf(cells[0].date)
    if (!week || label !== monthOf(weeks[week - 1][0].date)) months.push({ week, label })
  })
  // A month that starts in the last two weeks of the first column has no room for its label.
  if (months.length > 1 && months[1].week < 3) months.shift()
  return { weeks, months }
}

export interface ActivityStats {
  /** Consecutive active days ending today, or yesterday while today is still open. */
  current: number
  /** Longest run of active days in all recorded history. */
  longest: number
  /** Active days among the shown weeks, up to today. */
  activeDays: number
  total: number
  busiest: { date: string; count: number } | null
}

export function activityStats(map: ActivityMap, source: ActivitySource, current: string): ActivityStats {
  const active = [...map.keys()]
    .filter((date) => date <= current && countOf(map, date, source) > 0)
    .sort()
  const set = new Set(active)
  let longest = 0
  let run = 0
  let previous = ''
  for (const date of active) {
    run = previous && daysBetween(previous, date) === 1 ? run + 1 : 1
    longest = Math.max(longest, run)
    previous = date
  }
  // Today extends a streak once something is done but never breaks it while there's still time.
  let cursor = set.has(current) ? current : addDays(current, -1)
  let streak = 0
  while (set.has(cursor)) {
    streak++
    cursor = addDays(cursor, -1)
  }
  const first = weekStart(addDays(current, -(weeksShown - 1) * 7))
  let activeDays = 0
  let total = 0
  let busiest: ActivityStats['busiest'] = null
  for (const date of active) {
    if (date < first) continue
    const count = countOf(map, date, source)
    activeDays++
    total += count
    if (!busiest || count > busiest.count) busiest = { date, count }
  }
  return { current: streak, longest, activeDays, total, busiest }
}

/** "3 notes edited, 2 tasks completed", for one day, limited to the source shown. */
export function describeDay(map: ActivityMap, date: string, source: ActivitySource) {
  const day = map.get(date)
  const parts: string[] = []
  const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`
  if (day?.notes && (source === 'all' || source === 'notes'))
    parts.push(`${plural(day.notes, 'note', 'notes')} edited`)
  if (day?.tasks && (source === 'all' || source === 'tasks'))
    parts.push(`${plural(day.tasks, 'task', 'tasks')} completed`)
  if (day?.habits && (source === 'all' || source === 'habits'))
    parts.push(`${plural(day.habits, 'habit', 'habits')} checked`)
  return parts.length ? parts.join(', ') : 'No activity'
}
