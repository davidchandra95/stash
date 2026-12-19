// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import SmartDatePicker from './SmartDatePicker'
import type { TaskRepeat } from './repeat'

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })

let root: Root | undefined
let host: HTMLDivElement | undefined

afterEach(async () => {
  if (root) await act(async () => root!.unmount())
  host?.remove()
  root = undefined
  host = undefined
  vi.useRealTimers()
})

async function renderPicker(
  props: Partial<Parameters<typeof SmartDatePicker>[0]> = {},
) {
  vi.useFakeTimers({ toFake: ['Date'] })
  vi.setSystemTime(new Date(2026, 11, 15, 14, 30)) // Tue Dec 15, 2026 2:30 PM
  host = document.createElement('div')
  document.body.appendChild(host)
  root = createRoot(host)
  const onScheduleChange = vi.fn()
  const onStartDateChange = vi.fn()
  const onRepeatChange = vi.fn()
  const onClose = vi.fn()
  await act(async () => {
    root!.render(
      <SmartDatePicker
        current="2026-12-15"
        dueDate={null}
        dueTime={null}
        endTime={null}
        startDate={null}
        repeat={null}
        showStartTab
        showRepeat
        onScheduleChange={onScheduleChange}
        onStartDateChange={onStartDateChange}
        onRepeatChange={onRepeatChange}
        onClose={onClose}
        {...props}
      />,
    )
  })
  return { onScheduleChange, onStartDateChange, onRepeatChange, onClose }
}

it('renders ClickUp-style two-column layout with Start/Due inputs, 8 presets, Set Recurring, and 6-week calendar', async () => {
  await renderPicker()
  expect(document.querySelector('input[aria-label="Start date"]')).not.toBeNull()
  expect(document.querySelector('input[aria-label="Due date"]')).not.toBeNull()
  const presetLabels = [...document.querySelectorAll('.smart-date-preset-name')].map(
    (el) => el.textContent,
  )
  expect(presetLabels).toEqual([
    'Today',
    'Later',
    'Tomorrow',
    'This weekend',
    'Next week',
    'Next weekend',
    '2 weeks',
    '4 weeks',
    'Set Recurring',
  ])
  expect(document.querySelectorAll('[data-calendar-day]')).toHaveLength(42)
  const weekdays = [...document.querySelectorAll('[role="columnheader"]')].map((e) => e.textContent)
  expect(weekdays).toEqual(['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'])
  expect(document.querySelector('.date-picker-today-text')?.textContent).toBe('Today')
})

it('applies quick presets including Later (today + time) and Start date selection', async () => {
  const { onScheduleChange, onStartDateChange } = await renderPicker()
  const presetBtn = (name: string) =>
    [...document.querySelectorAll<HTMLButtonElement>('.smart-date-preset-row')].find(
      (btn) => btn.querySelector('.smart-date-preset-name')?.textContent === name,
    )!

  await act(async () => presetBtn('Tomorrow').click())
  expect(onScheduleChange).toHaveBeenLastCalledWith({
    date: '2026-12-16',
    time: null,
    endTime: null,
  })

  await act(async () => presetBtn('Later').click())
  expect(onScheduleChange).toHaveBeenLastCalledWith({
    date: '2026-12-15',
    time: '16:30',
    endTime: null,
  })

  await act(async () => presetBtn('2 weeks').click())
  expect(onScheduleChange).toHaveBeenLastCalledWith({
    date: '2026-12-29',
    time: null,
    endTime: null,
  })

  // Switch active field to Start date and pick a calendar day
  const startInput = document.querySelector<HTMLInputElement>('input[aria-label="Start date"]')!
  await act(async () => startInput.focus())
  const dec18 = document.querySelector<HTMLButtonElement>(
    'button[aria-label="Friday, December 18, 2026"]',
  )!
  await act(async () => dec18.click())
  expect(onStartDateChange).toHaveBeenCalledWith('2026-12-18')
})

it('opens Set Recurring panel and applies a repeat preset', async () => {
  const { onRepeatChange, onScheduleChange } = await renderPicker()
  const recurringBtn = document.querySelector<HTMLButtonElement>('.smart-date-recurring-btn')!
  await act(async () => recurringBtn.click())
  const weeklyBtn = [
    ...document.querySelectorAll<HTMLButtonElement>('.smart-date-preset-row'),
  ].find((btn) => btn.textContent?.includes('Weekly'))!
  await act(async () => weeklyBtn.click())
  expect(onRepeatChange).toHaveBeenCalledWith({
    unit: 'week',
    interval: 1,
    from: 'schedule',
  } satisfies TaskRepeat)
  expect(onScheduleChange).toHaveBeenCalledWith({
    date: '2026-12-15',
    time: null,
    endTime: null,
  })
})

it('supports Add time to toggle At time and Range modes', async () => {
  const { onScheduleChange } = await renderPicker({ dueDate: '2026-12-15' })
  const addTimeBtn = document.querySelector<HTMLButtonElement>('.smart-date-add-time-btn')!
  await act(async () => addTimeBtn.click())
  expect(onScheduleChange).toHaveBeenCalledWith({
    date: '2026-12-15',
    time: '09:00',
    endTime: null,
  })
})
