import { it } from 'vitest'
import { writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import {
  calendarItems,
  dragTop,
  movedStart,
  resizedSchedule,
  shiftedDate,
  viewDays,
} from '../../src/projects/calendarLayout'
import {
  sortSummaries,
  summarize,
  timelineRange,
  type Project,
  type ProjectStatus,
  type Task,
  type TaskStatus,
} from '../../src/projects/model'
import { addDays, clockAt, dayAt, resolveWallTime, type TaskSchedule } from '../../src/projects/schedule'

/**
 * Records how the current app lays out made-up tasks and judges made-up projects.
 * STASH_CALENDAR_CASES, STASH_CALENDAR_SEED and STASH_CALENDAR_OUT produce a larger private run.
 */
const cases = Number(process.env.STASH_CALENDAR_CASES ?? 200)
const seed = Number(process.env.STASH_CALENDAR_SEED ?? 20261223)
const out = process.env.STASH_CALENDAR_OUT ?? resolve('fixtures/tasks/calendar.json')
const zone = 'UTC'

let state = seed >>> 0
const int = (n: number) => {
  state = (state + 0x6d2b79f5) >>> 0
  let t = state
  t = Math.imul(t ^ (t >>> 15), t | 1)
  t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
  return Math.floor((((t ^ (t >>> 14)) >>> 0) / 4294967296) * n)
}
const pick = <T>(list: T[]) => list[int(list.length)]
const clock = (minute: number) =>
  `${String(Math.floor(minute / 60)).padStart(2, '0')}:${String(minute % 60).padStart(2, '0')}`
const references = ['2026-11-03', '2026-12-31', '2028-02-29', '2027-01-31', '2026-02-28', '2027-03-01']

it('writes calendar.json', () => {
  const recorded = Array.from({ length: cases }, () => {
    const today = pick(references)
    const firstDay = int(2)
    const near = () => addDays(today, int(9) - 4)
    const tasks = Array.from({ length: int(14) }, (_, i) => {
      const day = near()
      const start = int(4) ? int(96) * 15 : int(1440)
      const length = [null, 15, 5, 30, 60, 95, 240, 1440][int(8)]
      const timed = int(5) > 0
      const from = timed ? resolveWallTime(day, clock(start), zone) : 0
      const schedule: TaskSchedule | null = !timed
        ? null
        : length === null
          ? { kind: 'point', start: from, timeZone: zone }
          : { kind: 'range', start: from, end: from + length * 60_000, timeZone: zone }
      return {
        id: `t${String(i).padStart(2, '0')}`,
        status: pick<TaskStatus>(['todo', 'todo', 'doing', 'done']),
        projectId: pick(['p0', 'p1', 'p2', 'p3', null]),
        deletedAt: null,
        schedule,
        dueLinked: timed,
        dueDate: timed ? null : day,
        dueTime: null,
      } as unknown as Task
    })
    const days = viewDays('week', today, firstDay, { days: 3, weeks: 2 })
    const minimum = pick([15, 24])
    const { allDay, timed } = calendarItems(tasks, days, zone, true, minimum)
    const time = (task: Task) => {
      const s = task.schedule
      if (!s || s.kind === 'allDay') return [task.dueDate, null, null]
      return [dayAt(s.start, zone), clockAt(s.start, zone), s.kind === 'range' ? clockAt(s.end, zone) : null]
    }
    const projects = Array.from({ length: 4 }, (_, i) => {
      const start = int(4) ? addDays(today, int(60) - 50) : null
      const end = int(4) ? addDays(start ?? today, int(60) - (start ? 0 : 20)) : null
      return {
        id: `p${i}`,
        name: pick(['Alpha', 'beta', 'Gamma', 'délta', 'Epsilon']),
        status: pick<ProjectStatus>(['planned', 'active', 'active', 'active', 'on_hold', 'done', 'cancelled']),
        startDate: start,
        endDate: end,
        deletedAt: null,
      } as unknown as Project
    })
    const rows = summarize(projects, tasks, today)
    const range = timelineRange(projects, today)
    const moving = tasks.filter((task) => task.schedule && task.schedule.kind !== 'allDay')
    const moves = moving.slice(0, 4).map((task) => {
      const schedule = task.schedule as Extract<TaskSchedule, { kind: 'point' | 'range' }>
      // Grabbed on the day it starts or, past midnight, on the next one.
      const later = schedule.kind === 'range' && dayAt(schedule.end - 1, zone) > dayAt(schedule.start, zone) && int(2)
      const day = addDays(dayAt(schedule.start, zone), later ? 1 : 0)
      const minute = Number(clockAt(schedule.start, zone).slice(0, 2)) * 60 + Number(clockAt(schedule.start, zone).slice(3))
      const top = later ? 0 : minute
      const grab = int(60)
      const pointer = int(3) ? int(1440) : top + grab + int(16) - 8
      const target = near()
      const landed = dragTop(top, grab, pointer, 0, 1440)
      const moved = movedStart(schedule, { day, top }, { day: target, top: landed }, zone)
      const edge = int(97) * 15
      const resized = resizedSchedule(schedule, 'end', day, edge, zone)
      return {
        id: task.id, day, top, grab, pointer, target, landed,
        start: [moved.day, moved.minute],
        edge,
        length: resized.kind === 'range' ? (resized.end - resized.start) / 60_000 : null,
      }
    })
    const spans = { days: 3, weeks: 2 }
    const ends = (list: string[]) => [list[0], list.at(-1), list.length]
    return {
      today,
      firstDay,
      minimum,
      tasks: tasks.map((task) => [task.id, ...time(task), task.status, task.projectId]),
      allDay: allDay.map((item) => [item.task.id, item.day]),
      timed: timed.map((item) => [item.task.id, item.day, item.start, item.end, item.lane, item.lanes]),
      moves,
      views: (['day', 'week', 'month'] as const).map((view) => [
        ends(viewDays(view, today, firstDay, spans)),
        shiftedDate(view, today, firstDay, spans, 1),
        shiftedDate(view, today, firstDay, spans, -1),
      ]),
      projects: projects.map((p) => [p.id, p.name, p.status, p.startDate, p.endDate]),
      summaries: rows.map((row) => [row.project.id, row.progress.done, row.progress.total, row.health, row.open]),
      sorted: (['health', 'name', 'status', 'end', 'progress'] as const).map((key) => [
        key,
        sortSummaries(rows, key).map((row) => row.project.id),
        sortSummaries(rows, key, true).map((row) => row.project.id),
      ]),
      range: range && [range.start, range.end, range.months.length],
    }
  })
  writeFileSync(out, '[\n' + recorded.map((c) => JSON.stringify(c)).join(',\n') + '\n]\n')
})
