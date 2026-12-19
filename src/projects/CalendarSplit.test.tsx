// @vitest-environment jsdom
import * as Tooltip from '@radix-ui/react-tooltip'
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { AppContext, AppStore } from '../app/context'
import type { AppController } from '../app/useAppController'
import { calendarSplitLimits, normalizeContentsWidth } from '../contentsWidth'
import { CalendarSplitProvider, CalendarSplitToggle, useCalendarSplit } from './CalendarSplit'
import { CalendarBoard, type CalendarBoardGhost } from './CalendarViews'
import type { Task } from './model'
import { projectStore } from './store'
import TaskCalendar from './TaskCalendar'
import { createTaskDragGhost } from './taskDrag'
import { today } from './model'

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })

if (typeof globalThis.ResizeObserver === 'undefined') {
  globalThis.ResizeObserver = class {
    observe() {}
    unobserve() {}
    disconnect() {}
  }
}

let root: Root | undefined
let host: HTMLDivElement | undefined

beforeEach(() => {
  localStorage.clear()
})

afterEach(async () => {
  if (root) await act(async () => root!.unmount())
  host?.remove()
  root = undefined
  host = undefined
  vi.restoreAllMocks()
})

function makeTask(overrides: Partial<Task> = {}): Task {
  return {
    id: 'task-1',
    title: 'Check LRU cache',
    description: '',
    status: 'todo',
    projectId: null,
    priority: 0,
    startDate: null,
    dueDate: null,
    dueTime: null,
    schedule: null,
    dueLinked: false,
    repeat: null,
    completedAt: null,
    sort: 1,
    deletedAt: null,
    created: 1,
    updated: 1,
    revision: 1,
    ...overrides,
  }
}

it('validates calendarSplitLimits widths', () => {
  expect(normalizeContentsWidth(460, calendarSplitLimits)).toBe(460)
  expect(normalizeContentsWidth(200, calendarSplitLimits)).toBeUndefined()
  expect(normalizeContentsWidth(1200, calendarSplitLimits)).toBeUndefined()
  expect(normalizeContentsWidth(520.5, calendarSplitLimits)).toBeUndefined()
})

it('toggles calendar split state from header button', async () => {
  const setCalendarSplit = vi.fn()
  const mockApp = {
    calendarSplit: false,
    setCalendarSplit,
  } as unknown as AppController

  host = document.createElement('div')
  document.body.appendChild(host)
  root = createRoot(host)

  await act(async () => {
    root!.render(
      <AppContext.Provider value={new AppStore(mockApp)}>
        <Tooltip.Provider>
          <CalendarSplitToggle />
        </Tooltip.Provider>
      </AppContext.Provider>,
    )
  })

  const button = host.querySelector('button.calendar-split-toggle') as HTMLButtonElement
  expect(button).toBeTruthy()
  expect(button.getAttribute('aria-pressed')).toBe('false')
  expect(button.getAttribute('aria-label')).toBe('Show calendar')

  await act(async () => {
    button.click()
  })
  expect(setCalendarSplit).toHaveBeenCalledWith(true)
})

it('renders split TaskCalendar in compact Day mode with its own storage key and registers drop target', async () => {
  const task = makeTask()
  const saveSpy = vi.spyOn(projectStore, 'save').mockResolvedValue()
  vi.spyOn(projectStore, 'getSnapshot').mockReturnValue({
    projects: [],
    tasks: [task],
    ready: true,
    error: '',
    saveError: '',
  })
  const notify = vi.fn()
  const bridgeRef: { current: ReturnType<typeof useCalendarSplit> } = { current: null }

  function Probe() {
    bridgeRef.current = useCalendarSplit()
    return null
  }

  host = document.createElement('div')
  document.body.appendChild(host)
  root = createRoot(host)

  await act(async () => {
    root!.render(
      <Tooltip.Provider>
        <CalendarSplitProvider open setOpen={vi.fn()}>
          <Probe />
          <TaskCalendar
            tasks={[task]}
            projects={[]}
            disabled={false}
            selectedId={null}
            onSelect={vi.fn()}
            notify={notify}
            split
            onCloseSplit={vi.fn()}
          />
        </CalendarSplitProvider>
      </Tooltip.Provider>,
    )
  })

  const cal = host.querySelector('.task-calendar.is-split.is-single-day')
  expect(cal).toBeTruthy()
  expect(host.querySelector('.calendar-toolbar.is-compact')).toBeTruthy()
  expect(host.querySelector('.calendar-view-trigger')?.textContent).toContain('Day')
  expect(localStorage.getItem('stash-calendar-view-split')).toBe('day')
  expect(localStorage.getItem('stash-calendar-view')).toBeNull()
  expect(bridgeRef.current?.calendarRef.current).toBeTruthy()

  // Dropping onto the all-day cell schedules the task for today with an Undo toast.
  const scroll = host.querySelector('.calendar-scroll') as HTMLElement
  const allDayCell = host.querySelector('.calendar-all-day-cell') as HTMLElement
  const timeGrid = host.querySelector('.calendar-time-grid') as HTMLElement
  vi.spyOn(scroll, 'getBoundingClientRect').mockReturnValue({
    left: 500,
    top: 50,
    right: 900,
    bottom: 650,
    width: 400,
    height: 600,
    x: 500,
    y: 50,
    toJSON: () => {},
  })
  vi.spyOn(timeGrid, 'getBoundingClientRect').mockReturnValue({
    left: 500,
    top: 120,
    right: 900,
    bottom: 1200,
    width: 400,
    height: 1080,
    x: 500,
    y: 120,
    toJSON: () => {},
  })
  vi.spyOn(allDayCell, 'getBoundingClientRect').mockReturnValue({
    left: 552,
    top: 80,
    right: 900,
    bottom: 118,
    width: 348,
    height: 38,
    x: 552,
    y: 80,
    toJSON: () => {},
  })

  expect(bridgeRef.current!.calendarRef.current!.contains(600, 95)).toBe(true)
  await act(async () => {
    bridgeRef.current!.calendarRef.current!.preview(task, 600, 95)
  })
  expect(host.querySelector('.calendar-ghost.is-all-day')).toBeTruthy()

  await act(async () => {
    const handled = bridgeRef.current!.calendarRef.current!.drop(task, 600, 95)
    expect(handled).toBe(true)
  })
  expect(saveSpy).toHaveBeenCalledTimes(1)
  const saved = saveSpy.mock.calls[0][0].tasks![0]
  expect(saved.schedule).toMatchObject({ kind: 'allDay', start: today() })
})

it('shows ghost on time grid drop and cancels cleanly on clear()', async () => {
  const task = makeTask()
  const saveSpy = vi.spyOn(projectStore, 'save').mockResolvedValue()
  vi.spyOn(projectStore, 'getSnapshot').mockReturnValue({
    projects: [],
    tasks: [task],
    ready: true,
    error: '',
    saveError: '',
  })
  const bridgeRef: { current: ReturnType<typeof useCalendarSplit> } = { current: null }

  function Probe() {
    bridgeRef.current = useCalendarSplit()
    return null
  }

  host = document.createElement('div')
  document.body.appendChild(host)
  root = createRoot(host)

  await act(async () => {
    root!.render(
      <Tooltip.Provider>
        <CalendarSplitProvider open setOpen={vi.fn()}>
          <Probe />
          <TaskCalendar
            tasks={[task]}
            projects={[]}
            disabled={false}
            selectedId={null}
            onSelect={vi.fn()}
            notify={vi.fn()}
            split
          />
        </CalendarSplitProvider>
      </Tooltip.Provider>,
    )
  })

  const scroll = host.querySelector('.calendar-scroll') as HTMLElement
  const timeGrid = host.querySelector('.calendar-time-grid') as HTMLElement
  const col = host.querySelector('.calendar-day-column') as HTMLElement
  vi.spyOn(scroll, 'getBoundingClientRect').mockReturnValue({
    left: 500,
    top: 50,
    right: 900,
    bottom: 650,
    width: 400,
    height: 600,
    x: 500,
    y: 50,
    toJSON: () => {},
  })
  vi.spyOn(timeGrid, 'getBoundingClientRect').mockReturnValue({
    left: 500,
    top: 120,
    right: 900,
    bottom: 1200,
    width: 400,
    height: 1080,
    x: 500,
    y: 120,
    toJSON: () => {},
  })
  vi.spyOn(col, 'getBoundingClientRect').mockReturnValue({
    left: 552,
    top: 120,
    right: 900,
    bottom: 1200,
    width: 348,
    height: 1080,
    x: 552,
    y: 120,
    toJSON: () => {},
  })

  await act(async () => {
    bridgeRef.current!.calendarRef.current!.preview(task, 650, 220)
  })
  expect(host.querySelector('.calendar-ghost:not(.is-all-day)')).toBeTruthy()

  await act(async () => {
    bridgeRef.current!.calendarRef.current!.clear()
  })
  expect(host.querySelector('.calendar-ghost')).toBeNull()
  expect(saveSpy).not.toHaveBeenCalled()
})

it('creates a compact title-only drag ghost without row badges or actions', () => {
  const source = document.createElement('div')
  source.innerHTML = `
    <button class="task-check"></button>
    <div class="task-row-main">
      <span class="task-title">Migrate blog posts</span>
      <span class="task-row-badges">#launch · Website relaunch</span>
    </div>
    <div class="task-row-actions">
      <button>Dec 19</button>
      <button>TO DO</button>
    </div>
  `
  document.body.appendChild(source)
  const ghost = createTaskDragGhost(source, 120, 80, 'row')
  const el = document.querySelector('.task-drag-ghost') as HTMLElement
  expect(el).toBeTruthy()
  expect(el.textContent).toBe('Migrate blog posts')
  expect(el.querySelector('.task-check')).toBeNull()
  expect(el.querySelector('.task-row-badges')).toBeNull()
  expect(el.querySelector('.task-row-actions')).toBeNull()
  ghost.remove()
  expect(document.querySelector('.task-drag-ghost')).toBeNull()
  source.remove()
})

it('keeps the drag ghost glued to the exact grab offset inside the card', () => {
  const source = document.createElement('div')
  source.innerHTML = `<span class="task-title">Update CV</span>`
  document.body.appendChild(source)
  vi.spyOn(source, 'getBoundingClientRect').mockReturnValue({
    left: 100,
    top: 200,
    right: 280,
    bottom: 234,
    width: 180,
    height: 34,
    x: 100,
    y: 200,
    toJSON: () => {},
  })
  const ghost = createTaskDragGhost(source, 160, 217, 'card', 150, 215)
  const el = document.querySelector('.task-drag-ghost') as HTMLElement
  // anchorX=150 on left=100 -> offsetX=50; moved to x=160 -> left=110.
  // anchorY=215 on top=200 -> offsetY=15; moved to y=217 -> top=202.
  expect(el.style.transform).toBe('translate3d(110px, 202px, 0)')
  ghost.move(260, 317)
  expect(el.style.transform).toBe('translate3d(210px, 302px, 0)')
  ghost.remove()
  source.remove()
})

it('highlights the target Month cell softly without injecting a duplicate ghost row while dragging', async () => {
  const early = makeTask({
    id: 'early',
    title: 'Morning standup',
    schedule: { kind: 'point', start: Date.UTC(2026, 11, 20, 9, 0), timeZone: 'UTC' },
  })
  const late = makeTask({
    id: 'late',
    title: 'Design review',
    schedule: { kind: 'point', start: Date.UTC(2026, 11, 20, 9, 30), timeZone: 'UTC' },
  })
  const dragged = makeTask({
    id: 'dragged',
    title: 'Update CV',
    schedule: { kind: 'point', start: Date.UTC(2026, 11, 19, 9, 15), timeZone: 'UTC' },
  })
  const days = ['2026-12-14', '2026-12-15', '2026-12-16', '2026-12-17', '2026-12-18', '2026-12-19', '2026-12-20']
  const ghost: CalendarBoardGhost = {
    days: ['2026-12-20', '2026-12-20'],
    label: '09:15',
    title: 'Update CV',
    taskId: 'dragged',
    startMinute: 9 * 60 + 15,
    dragging: true,
  }

  host = document.createElement('div')
  document.body.appendChild(host)
  root = createRoot(host)

  await act(async () => {
    root!.render(
      <CalendarBoard
        days={days}
        month="2026-12"
        current="2026-12-19"
        firstDay={1}
        tasks={[early, late, dragged]}
        zone="UTC"
        showCompleted
        disabled={false}
        ghost={ghost}
        renderItem={(item, _timed, bar) => (
          <div
            key={`${item.task.id}:${item.day}`}
            className="calendar-item"
            data-task-id={item.task.id}
            style={{ gridRow: bar.row, gridColumn: `${bar.from + 1} / span ${bar.span}` }}
          >
            <strong>{item.task.title}</strong>
          </div>
        )}
        onShowDay={vi.fn()}
        onBeginCreate={vi.fn()}
        onAddDay={vi.fn()}
        onDragOver={vi.fn()}
        onDrop={vi.fn()}
        onDragLeave={vi.fn()}
      />,
    )
  })

  // No giant full-cell blue-bordered ghost overlay, and no duplicate row shifting the cell.
  expect(host.querySelector('.calendar-ghost.is-all-day')).toBeNull()
  expect(host.querySelector('.calendar-board-ghost')).toBeNull()

  // Soft highlight on target day cell only.
  const targetCell = host.querySelector('[data-calendar-day="2026-12-20"]')
  expect(targetCell?.classList.contains('is-drop-target')).toBe(true)
  const otherCell = host.querySelector('[data-calendar-day="2026-12-19"]')
  expect(otherCell?.classList.contains('is-drop-target')).toBe(false)

  // Existing rows keep their stable positions while dragging.
  const earlyEl = host.querySelector('[data-task-id="early"]') as HTMLElement
  const lateEl = host.querySelector('[data-task-id="late"]') as HTMLElement
  expect(Number(earlyEl.style.gridRow)).toBe(2)
  expect(Number(lateEl.style.gridRow)).toBe(3)
})

it('shows a sorted compact draft row in Month view for new-task drafts (not drags)', async () => {
  const existing = makeTask({
    id: 'existing',
    title: 'Design review',
    schedule: { kind: 'allDay', start: '2026-12-20', end: '2026-12-21' },
  })
  const days = ['2026-12-14', '2026-12-15', '2026-12-16', '2026-12-17', '2026-12-18', '2026-12-19', '2026-12-20']
  host = document.createElement('div')
  document.body.appendChild(host)
  root = createRoot(host)

  await act(async () => {
    root!.render(
      <CalendarBoard
        days={days}
        month="2026-12"
        current="2026-12-19"
        firstDay={1}
        tasks={[existing]}
        zone="UTC"
        showCompleted
        disabled={false}
        ghost={{
          days: ['2026-12-20', '2026-12-20'],
          label: 'All day',
        }}
        renderItem={(item, _timed, bar) => (
          <div
            key={`${item.task.id}:${item.day}`}
            className="calendar-item"
            data-task-id={item.task.id}
            style={{ gridRow: bar.row, gridColumn: `${bar.from + 1} / span ${bar.span}` }}
          >
            <strong>{item.task.title}</strong>
          </div>
        )}
        onShowDay={vi.fn()}
        onBeginCreate={vi.fn()}
        onAddDay={vi.fn()}
        onDragOver={vi.fn()}
        onDrop={vi.fn()}
        onDragLeave={vi.fn()}
      />,
    )
  })

  expect(host.querySelector('[data-calendar-day="2026-12-20"]')?.classList.contains('is-drop-target')).toBe(true)
  const draft = host.querySelector('.calendar-board-ghost.is-draft') as HTMLElement
  expect(draft).toBeTruthy()
  expect(draft.textContent).toBe('All day')
  expect(Number(draft.style.gridRow)).toBe(3)
})

it('keeps the floating title ghost attached to the pointer while dragging inside the split calendar', async () => {
  const day = today()
  const nextDay = new Date(`${day}T00:00:00Z`)
  nextDay.setUTCDate(nextDay.getUTCDate() + 1)
  const task = makeTask({
    id: 'cal-1',
    title: 'Prepare slides',
    schedule: { kind: 'allDay', start: day, end: nextDay.toISOString().slice(0, 10) },
  })

  vi.spyOn(projectStore, 'save').mockResolvedValue()
  vi.spyOn(projectStore, 'getSnapshot').mockReturnValue({
    projects: [],
    tasks: [task],
    ready: true,
    error: '',
    saveError: '',
  })

  host = document.createElement('div')
  document.body.appendChild(host)
  root = createRoot(host)

  await act(async () => {
    root!.render(
      <Tooltip.Provider>
        <CalendarSplitProvider open setOpen={vi.fn()}>
          <TaskCalendar
            tasks={[task]}
            projects={[]}
            disabled={false}
            selectedId={null}
            onSelect={vi.fn()}
            notify={vi.fn()}
            split
          />
        </CalendarSplitProvider>
      </Tooltip.Provider>,
    )
  })

  const item = host.querySelector('.calendar-item') as HTMLElement
  expect(item).toBeTruthy()

  const pointerEvent = (type: string, x: number, y: number) => {
    const event = new MouseEvent(type, { button: 0, clientX: x, clientY: y, bubbles: true })
    Object.defineProperty(event, 'pointerType', { value: 'mouse' })
    return event
  }

  await act(async () => {
    item.dispatchEvent(pointerEvent('pointerdown', 600, 100))
    window.dispatchEvent(pointerEvent('pointermove', 620, 120))
  })
  const ghost = document.querySelector('.task-drag-ghost') as HTMLElement
  expect(ghost).toBeTruthy()
  expect(ghost.textContent).toBe('Prepare slides')

  await act(async () => {
    window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))
  })
  expect(document.querySelector('.task-drag-ghost')).toBeNull()
})
