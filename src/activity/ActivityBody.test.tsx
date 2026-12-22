// @vitest-environment jsdom
import { afterEach, expect, it } from 'vitest'
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import ActivityBody from './ActivityBody'
import { deviceToday } from './model'
import { addDays } from '../projects/schedule'

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
let root: Root | undefined
let host: HTMLDivElement | undefined
afterEach(async () => {
  if (root) await act(async () => root!.unmount())
  host?.remove()
  root = undefined
  host = undefined
})

const today = deviceToday()
// Local noon, so the task lands on that day in the device's own zone wherever the tests run.
const noon = (date: string) => {
  const [year, month, day] = date.split('-').map(Number)
  return new Date(year, month - 1, day, 12).getTime()
}
const task = (daysAgo: number) => ({ completedAt: noon(addDays(today, -daysAgo)), status: 'done' as const, deletedAt: null })
async function show(props: Partial<Parameters<typeof ActivityBody>[0]> = {}) {
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
  await act(async () =>
    root!.render(
      <ActivityBody
        noteDays={[{ date: addDays(today, -1), notes: 2 }]}
        error=""
        tasks={[]}
        habits={[]}
        checkins={[]}
        {...props}
      />,
    ),
  )
  return host
}
const stats = (el: HTMLElement) => [...el.querySelectorAll('.activity-stat dd')].map((d) => d.textContent)
const readout = (el: HTMLElement) => el.querySelector('#activity-readout')!.textContent

it('shows streaks and a Monday-first grid of 53 weeks', async () => {
  const el = await show()
  // Yesterday alone keeps a streak open through today.
  expect(stats(el)[0]).toBe('1 day')
  expect(el.querySelectorAll('.activity-grid .activity-cell')).toHaveLength(53 * 7)
  expect(el.querySelector('.is-today')).not.toBeNull()
  expect(el.querySelectorAll('.activity-grid [data-date][data-future]').length).toBeLessThan(7)
  expect(readout(el)).toContain('No activity')
})

it('limits everything to the chosen source', async () => {
  const el = await show({ tasks: [task(0), task(2)] })
  expect(stats(el)[2]).toBe('3')
  const press = async (label: string) =>
    act(async () => [...el.querySelectorAll<HTMLButtonElement>('.tab-chips button')].find((b) => b.textContent === label)!.click())
  await press('Tasks')
  expect(stats(el)[2]).toBe('2')
  expect(el.querySelector('[aria-pressed="true"]')!.textContent).toBe('Tasks')
  await press('Habits')
  expect(stats(el)).toEqual(['0 days', '0 days', '0', 'None yet'])
})

it('reads a day out with the arrow keys and stops at today and the first week', async () => {
  const el = await show()
  const map = el.querySelector<HTMLElement>('.activity-map')!
  const press = async (key: string) =>
    act(async () => map.dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true })))
  await press('ArrowUp')
  expect(readout(el)).toContain('2 notes edited')
  expect(el.querySelector('.is-picked')!.getAttribute('data-date')).toBe(addDays(today, -1))
  await press('ArrowDown')
  await press('ArrowDown')
  expect(el.querySelector('.is-picked')!.getAttribute('data-date')).toBe(today)
  for (let i = 0; i < 60; i++) await press('ArrowLeft')
  expect(el.querySelector('.is-picked')!.getAttribute('data-date')! >= el.querySelector('.activity-grid')!.firstElementChild!.getAttribute('data-date')!).toBe(true)
})

it('shows a read error without hiding the rest', async () => {
  const el = await show({ error: 'Note activity could not be read. disk' })
  expect(el.querySelector('[role="alert"]')!.textContent).toContain('could not be read')
  expect(el.querySelector('.activity-grid')).not.toBeNull()
})
