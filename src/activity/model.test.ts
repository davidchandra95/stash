import { expect, it } from 'vitest'
import {
  activityGrid,
  activityStats,
  buildActivity,
  countOf,
  describeDay,
  previewNoteDays,
  quartileCuts,
  weeksShown,
  type ActivityMap,
} from './model'

const zone = 'UTC'
// 2026-11-08 is a Sunday, so the current week is Mon 11-02 to Sun 11-08.
const current = '2026-11-08'
const at = (date: string, time = '12:00') => Date.parse(`${date}T${time}:00Z`)
const task = (date: string | null, fields: Record<string, unknown> = {}) => ({
  completedAt: date ? at(date) : null,
  status: 'done' as const,
  deletedAt: null,
  ...fields,
})
const map = (days: Record<string, [number, number, number]>): ActivityMap =>
  new Map(Object.entries(days).map(([date, [notes, tasks, habits]]) => [date, { notes, tasks, habits }]))

it('combines notes, completed tasks and habit check-ins by day', () => {
  const activity = buildActivity(
    [
      { date: '2026-11-05', notes: 3 },
      { date: '2026-11-06', notes: 0 },
    ],
    [
      task('2026-11-05'),
      task('2026-11-05', { deletedAt: 1 }),
      task('2026-11-05', { status: 'todo' }),
      task('2026-11-04', { status: 'cancelled' }),
      task(null),
    ],
    [
      { id: 'h', deletedAt: null },
      { id: 'gone', deletedAt: 5 },
    ],
    [
      { habitId: 'h', date: '2026-11-05', done: true },
      { habitId: 'h', date: '2026-11-04', done: false },
      { habitId: 'gone', date: '2026-11-05', done: true },
    ],
    zone,
  )
  expect([...activity.keys()].sort()).toEqual(['2026-11-05'])
  expect(activity.get('2026-11-05')).toEqual({ notes: 3, tasks: 1, habits: 1 })
  expect(countOf(activity, '2026-11-05', 'all')).toBe(5)
  expect(countOf(activity, '2026-11-05', 'tasks')).toBe(1)
  expect(countOf(activity, '2026-11-01', 'all')).toBe(0)
})

it('puts a task completed late in the evening on the zone\'s own day', () => {
  const late = [task(null, { completedAt: Date.parse('2026-11-05T23:30:00Z') })]
  expect(buildActivity([], late, [], [], 'UTC').has('2026-11-05')).toBe(true)
  expect(buildActivity([], late, [], [], 'Asia/Jakarta').has('2026-11-06')).toBe(true)
})

it('lays out 53 Monday-first weeks ending with the current one', () => {
  const grid = activityGrid(map({ '2026-11-08': [1, 0, 0], '2026-11-09': [4, 0, 0] }), 'all', current)
  expect(grid.weeks).toHaveLength(weeksShown)
  expect(grid.weeks.every((week) => week.length === 7)).toBe(true)
  const last = grid.weeks.at(-1)!
  expect(last[0].date).toBe('2026-11-02')
  expect(last[6].date).toBe('2026-11-08')
  expect(grid.weeks[0][0].date).toBe('2025-11-03')
  expect(last[6]).toMatchObject({ count: 1, future: false })
})

it('never draws activity after today', () => {
  // A mid-week "today": later days of the week are future cells, even if data exists for them.
  const grid = activityGrid(map({ '2026-11-05': [2, 0, 0], '2026-11-06': [9, 0, 0] }), 'all', '2026-11-04')
  const last = grid.weeks.at(-1)!
  expect(last.map((cell) => cell.future)).toEqual([false, false, false, true, true, true, true])
  expect(last[3]).toMatchObject({ count: 0, level: 0 })
})

it('limits the grid to one source', () => {
  const activity = map({ '2026-11-08': [2, 5, 1] })
  const cell = (source: Parameters<typeof activityGrid>[1]) =>
    activityGrid(activity, source, current).weeks.at(-1)![6].count
  expect([cell('all'), cell('notes'), cell('tasks'), cell('habits')]).toEqual([8, 2, 5, 1])
})

it('labels the month each column starts', () => {
  const { months } = activityGrid(new Map(), 'all', current)
  expect(months.at(-1)).toEqual({ week: 52, label: 'Nov' })
  expect(months.map((m) => m.label)).toEqual(
    expect.arrayContaining(['Dec', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov']),
  )
  // The first column starts in November 2025 but the next month follows within two weeks.
  expect(months[0].label).not.toBe(months[1].label)
  expect(months.every((m, i) => !i || m.week - months[i - 1].week >= 3)).toBe(true)
})

it('shades days by quarter of the busy days, with level 0 only for none', () => {
  expect(quartileCuts([0, 0, 0])).toEqual([0, 0, 0])
  expect(quartileCuts([1, 2, 3, 4, 5, 6, 7, 8])).toEqual([2, 4, 6])
  const days: Record<string, [number, number, number]> = {}
  ;[1, 2, 3, 4, 5, 6, 7, 8].forEach((n, i) => (days[`2026-11-0${i + 1}`] = [n, 0, 0]))
  const levels = activityGrid(map(days), 'all', current)
    .weeks.flat()
    .filter((cell) => cell.count)
    .map((cell) => cell.level)
  expect(levels).toEqual([1, 1, 2, 2, 3, 3, 4, 4])
  const level = (days: Record<string, [number, number, number]>, date: string) =>
    activityGrid(map(days), 'all', current).weeks.flat().find((cell) => cell.date === date)!.level
  // A day alone, or days that all match, are the busiest there is, not an empty-looking cell.
  expect(level({ '2026-11-08': [1, 0, 0] }, '2026-11-08')).toBe(4)
  expect(level({ '2026-11-07': [1, 0, 0], '2026-11-08': [1, 0, 0] }, '2026-11-07')).toBe(4)
  // The busiest day is always the darkest; a quiet day beside it keeps the lightest.
  expect(level({ '2026-11-07': [1, 0, 0], '2026-11-08': [5, 0, 0] }, '2026-11-07')).toBe(1)
  expect(level({ '2026-11-07': [1, 0, 0], '2026-11-08': [5, 0, 0] }, '2026-11-08')).toBe(4)
})

it('counts a streak ending today, or yesterday while today is still open', () => {
  const run = (...dates: string[]) => map(Object.fromEntries(dates.map((d) => [d, [1, 0, 0] as [number, number, number]])))
  expect(activityStats(run('2026-11-06', '2026-11-07', '2026-11-08'), 'all', current).current).toBe(3)
  expect(activityStats(run('2026-11-06', '2026-11-07'), 'all', current).current).toBe(2)
  // Two quiet days break it.
  expect(activityStats(run('2026-11-05', '2026-11-06'), 'all', current).current).toBe(0)
  expect(activityStats(new Map(), 'all', current)).toMatchObject({ current: 0, longest: 0, activeDays: 0, total: 0, busiest: null })
})

it('finds the longest run across all history and ignores the future', () => {
  const dates = ['2024-01-01', '2024-01-02', '2024-01-03', '2024-01-04', '2026-11-07', '2026-11-08', '2026-11-20']
  const stats = activityStats(map(Object.fromEntries(dates.map((d) => [d, [2, 0, 0]]))), 'all', current)
  expect(stats.longest).toBe(4)
  expect(stats.current).toBe(2)
  // Only the shown weeks count toward the year's totals.
  expect(stats.activeDays).toBe(2)
  expect(stats.total).toBe(4)
})

it('streaks follow the chosen source', () => {
  const activity = map({ '2026-11-07': [1, 0, 0], '2026-11-08': [0, 1, 0] })
  expect(activityStats(activity, 'all', current).current).toBe(2)
  // Yesterday's note keeps a notes streak open through today.
  expect(activityStats(activity, 'notes', current).current).toBe(1)
  expect(activityStats(activity, 'notes', '2026-11-09').current).toBe(0)
  expect(activityStats(activity, 'tasks', current).current).toBe(1)
})

it('reports the busiest day, preferring the earlier on a tie', () => {
  const stats = activityStats(map({ '2026-11-03': [2, 0, 1], '2026-11-04': [3, 0, 0], '2026-11-05': [1, 0, 0] }), 'all', current)
  expect(stats.busiest).toEqual({ date: '2026-11-03', count: 3 })
})

it('describes a day with the parts the source shows', () => {
  const activity = map({ '2026-11-08': [1, 2, 3] })
  expect(describeDay(activity, '2026-11-08', 'all')).toBe('1 note edited, 2 tasks completed, 3 habits checked')
  expect(describeDay(activity, '2026-11-08', 'tasks')).toBe('2 tasks completed')
  expect(describeDay(activity, '2026-11-07', 'all')).toBe('No activity')
})

it('shows the preview one day per note, from its last update', () => {
  expect(
    previewNoteDays(
      [{ updated: at('2026-11-05') }, { updated: at('2026-11-05', '03:00') }, { updated: at('2026-10-30') }],
      zone,
    ),
  ).toEqual([
    { date: '2026-10-30', notes: 1 },
    { date: '2026-11-05', notes: 2 },
  ])
})
