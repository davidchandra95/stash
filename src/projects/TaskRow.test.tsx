// @vitest-environment jsdom
import * as Tooltip from '@radix-ui/react-tooltip'
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import { AppContext, AppStore } from '../app/context'
import type { AppController } from '../app/useAppController'
import type { Task } from './model'
import { projectStore } from './store'
import TaskRow from './TaskRow'

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })

// Radix Popover uses ResizeObserver in jsdom
if (typeof globalThis.ResizeObserver === 'undefined') {
  globalThis.ResizeObserver = class {
    observe() {}
    unobserve() {}
    disconnect() {}
  }
}

let root: Root | undefined
let host: HTMLDivElement | undefined

function makeTask(overrides: Partial<Task> = {}): Task {
  return {
    id: 'task-1',
    title: 'Ship new calendar',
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

afterEach(async () => {
  if (root) await act(async () => root!.unmount())
  host?.remove()
  root = undefined
  host = undefined
  vi.restoreAllMocks()
})

async function renderRow(task: Task, onSelect = vi.fn()) {
  const saveSpy = vi.spyOn(projectStore, 'save').mockResolvedValue()
  vi.spyOn(projectStore, 'getSnapshot').mockReturnValue({
    projects: [],
    tasks: [task],
    ready: true,
    error: '',
    saveError: '',
  })
  const mockApp = {
    projects: { projects: [], tasks: [task], ready: true, error: '', saveError: '' },
    appearance: { defaultTaskDuration: 60 },
    setProjectNotice: vi.fn(),
    selectedTaskId: null,
    setSelectedTaskId: vi.fn(),
  } as unknown as AppController

  host = document.createElement('div')
  document.body.appendChild(host)
  root = createRoot(host)
  await act(async () => {
    root!.render(
      <AppContext.Provider value={new AppStore(mockApp)}>
        <Tooltip.Provider>
          <TaskRow
            task={task}
            selected={false}
            disabled={false}
            tabIndex={0}
            current="2026-12-15"
            onSelect={onSelect}
          />
        </Tooltip.Provider>
      </AppContext.Provider>,
    )
  })
  return { onSelect, saveSpy }
}

it('only opens detail sidebar when clicking the main title/empty-space area, never when clicking actions', async () => {
  const task = makeTask()
  const { onSelect } = await renderRow(task)

  // Clicking actions container dead space or action buttons must NOT call onSelect
  const actions = document.querySelector<HTMLElement>('.task-row-actions')!
  await act(async () => actions.click())
  expect(onSelect).not.toHaveBeenCalled()

  const dateBtn = document.querySelector<HTMLButtonElement>('.task-action-date')!
  await act(async () => dateBtn.click())
  expect(onSelect).not.toHaveBeenCalled()
  // Close popover
  await act(async () => dateBtn.click())

  // Clicking the checkbox must NOT call onSelect
  const checkbox = document.querySelector<HTMLButtonElement>('.task-check')!
  await act(async () => checkbox.click())
  expect(onSelect).not.toHaveBeenCalled()

  // Clicking main region (title + empty space) DOES call onSelect
  const main = document.querySelector<HTMLElement>('.task-row-main')!
  await act(async () => main.click())
  expect(onSelect).toHaveBeenCalledTimes(1)
})

it('edits title inline on pencil click and saves on Enter or blur, cancels on Escape', async () => {
  const task = makeTask()
  const { onSelect, saveSpy } = await renderRow(task)

  const editBtn = document.querySelector<HTMLButtonElement>('button[aria-label="Rename task"]')!
  await act(async () => editBtn.click())
  expect(onSelect).not.toHaveBeenCalled()

  const input = document.querySelector<HTMLInputElement>('.task-title-inline-input')!
  expect(input).not.toBeNull()
  expect(input.value).toBe('Ship new calendar')

  // Escape cancels without saving
  await act(async () => {
    const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!
    setter.call(input, 'Temporary title')
    input.dispatchEvent(new Event('input', { bubbles: true }))
  })
  await act(async () => {
    input.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))
  })
  expect(saveSpy).not.toHaveBeenCalled()
  expect(document.querySelector('.task-title-inline-input')).toBeNull()

  // Enter saves new title
  await act(async () =>
    document.querySelector<HTMLButtonElement>('button[aria-label="Rename task"]')!.click(),
  )
  const input2 = document.querySelector<HTMLInputElement>('.task-title-inline-input')!
  await act(async () => {
    const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!
    setter.call(input2, 'Updated via Enter')
    input2.dispatchEvent(new Event('input', { bubbles: true }))
  })
  await act(async () => {
    input2.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }))
  })
  expect(saveSpy).toHaveBeenCalledWith(
    expect.objectContaining({
      tasks: [expect.objectContaining({ id: 'task-1', title: 'Updated via Enter' })],
    }),
  )

  // Blur saves new title
  saveSpy.mockClear()
  await act(async () =>
    document.querySelector<HTMLButtonElement>('button[aria-label="Rename task"]')!.click(),
  )
  const input3 = document.querySelector<HTMLInputElement>('.task-title-inline-input')!
  await act(async () => {
    const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!
    setter.call(input3, 'Updated via Blur')
    input3.dispatchEvent(new Event('input', { bubbles: true }))
  })
  await act(async () => {
    input3.blur()
  })
  expect(saveSpy).toHaveBeenCalledWith(
    expect.objectContaining({
      tasks: [expect.objectContaining({ id: 'task-1', title: 'Updated via Blur' })],
    }),
  )
})

it('updates priority and status directly from inline popovers without opening detail sidebar', async () => {
  const task = makeTask()
  const { onSelect, saveSpy } = await renderRow(task)

  // Open Priority popover and pick High
  const priorityBtn = document.querySelector<HTMLButtonElement>('.task-action-priority')!
  await act(async () => priorityBtn.click())
  const highBtn = [...document.querySelectorAll<HTMLButtonElement>('.quick-picker-item')].find(
    (b) => b.textContent?.includes('High'),
  )!
  await act(async () => highBtn.click())
  expect(onSelect).not.toHaveBeenCalled()
  expect(saveSpy).toHaveBeenCalledWith(
    expect.objectContaining({
      tasks: [expect.objectContaining({ id: 'task-1', priority: 3 })],
    }),
  )

  // Open Status popover and pick Doing
  saveSpy.mockClear()
  const statusBtn = document.querySelector<HTMLButtonElement>('.task-action-status')!
  await act(async () => statusBtn.click())
  const doingBtn = [...document.querySelectorAll<HTMLButtonElement>('.quick-status-item')].find(
    (b) => b.textContent?.includes('Doing'),
  )!
  await act(async () => doingBtn.click())
  expect(onSelect).not.toHaveBeenCalled()
  expect(saveSpy).toHaveBeenCalledWith(
    expect.objectContaining({
      tasks: [expect.objectContaining({ id: 'task-1', status: 'doing' })],
    }),
  )
})
