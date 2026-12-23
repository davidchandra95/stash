// @vitest-environment jsdom
import * as tauriCore from '@tauri-apps/api/core'
import { onBackButtonPress } from '@tauri-apps/api/app'
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import MobileApp from './MobileApp'
import { motion } from '../motion'
import { library } from '../storage/useLibrary'
import { clearSessions, getEditor } from '../editor/session'
import { platform } from '../platform'
import type { Note } from '../model'
import {
  currentRoutes,
  initialNavigation,
  mobileNavigation,
  projectRoute,
  type MobileNavigation,
} from './navigation'
import { projectStore } from '../projects/store'
import { today, type Project, type Task } from '../projects/model'
import { updateTask } from '../projects/actions'
import { addDays, effectiveDueDate } from '../projects/schedule'
vi.mock('@tauri-apps/api/core', async (importOriginal) => ({
  ...(await importOriginal<typeof tauriCore>()),
  isTauri: vi.fn(() => false),
  invoke: vi.fn(async () => undefined),
}))
vi.mock('@tauri-apps/api/app', () => ({
  onBackButtonPress: vi.fn(async () => ({ unregister: vi.fn() })),
}))
Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
Element.prototype.scrollIntoView = vi.fn()
Element.prototype.scrollBy = vi.fn()
window.scrollBy = vi.fn()
Range.prototype.getClientRects = () => [] as unknown as DOMRectList
Range.prototype.getBoundingClientRect = () =>
  ({ left: 0, right: 0, top: 0, bottom: 0, width: 0, height: 0 }) as DOMRect
let root: ReturnType<typeof createRoot>
let host: HTMLDivElement
const makeNote = (id: string, book: string): Note => ({
  id,
  title: id,
  notebookIds: [book],
  quickAccess: false,
  tags: [],
  pinned: false,
  trashed: false,
  updated: 1,
  text: `Body ${id}`,
  content: {
    type: 'doc',
    content: [{ type: 'paragraph', content: [{ type: 'text', text: `Body ${id}` }] }],
  },
})
beforeEach(async () => {
  platform.mobile = true
  library.setNotebooks([
    { id: 'parent', name: 'Parent', icon: 'book', color: '#82936f' },
    { id: 'child', name: 'Child', parentId: 'parent', icon: 'book', color: '#82936f' },
  ])
  library.setNotes([makeNote('Direct note', 'parent'), makeNote('Nested note', 'child')])
  library.setNoteListMode('compact')
  vi.mocked(tauriCore.isTauri).mockReturnValue(true)
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
  await act(async () => root.render(<MobileApp />))
})
afterEach(async () => {
  await act(async () => root.unmount())
  host.remove()
  clearSessions()
  vi.mocked(tauriCore.isTauri).mockReturnValue(false)
  platform.mobile = false
  vi.restoreAllMocks()
  delete document.documentElement.dataset.platform
})
const find = (label: string) =>
  [...document.querySelectorAll<HTMLButtonElement>('button')].find(
    (b) => b.getAttribute('aria-label') === label || b.textContent?.trim() === label,
  )!
async function click(label: string) {
  const b = find(label)
  expect(b, label).toBeTruthy()
  await act(async () => b.click())
}
async function tab(name: string) {
  const button = [...document.querySelectorAll<HTMLElement>('.mobile-tabs button')].find(
    (b) => b.textContent === name,
  )!
  expect(button, name).toBeTruthy()
  await act(async () => button.click())
}
/** Opens the menu under the page title, from a tab's own list. */
async function browse() {
  const button = document.querySelector<HTMLElement>('.mobile-title-button')!
  expect(button, 'title button').toBeTruthy()
  await act(async () => button.click())
  return document.querySelector<HTMLElement>('.mobile-browse')!
}
const heading = () => document.querySelector('.mobile-header h1')?.textContent
async function androidBack() {
  const callback = vi.mocked(onBackButtonPress).mock.calls.at(-1)![0]
  await act(async () => callback({ canGoBack: false }))
}
async function input(label: string, value: string) {
  const el = document.querySelector<HTMLInputElement>(`input[aria-label="${label}"]`)!
  await act(async () => {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!.call(el, value)
    el.dispatchEvent(new Event('input', { bubbles: true }))
  })
}
it('keeps expansion separate from navigation and lists only direct notes below children', async () => {
  await browse()
  await click('Collapse Parent')
  expect(document.querySelector('[aria-label="Expand Parent"]')).toBeTruthy()
  expect(document.querySelector('.mobile-header h1')?.textContent).toBe('All notes')
  expect(document.querySelector('.mobile-heading-icon')).toBeNull()
  const parent = document.querySelector<HTMLButtonElement>('.mobile-book-label')!
  await act(async () => parent.click())
  expect(document.querySelector('[role="dialog"]')).toBeNull()
  expect(document.querySelector('.mobile-header h1')?.textContent).toBe('Parent')
  const headingIcon = document.querySelector<SVGElement>('.mobile-heading-icon')
  expect(headingIcon?.getAttribute('aria-hidden')).toBe('true')
  expect(headingIcon?.style.color).toBe('var(--notebook-sage)')
  expect(document.querySelector('.mobile-subnotebooks')?.textContent).toContain('Child')
  expect(document.querySelector('section[aria-label="Notes"]')?.textContent).toContain(
    'Direct note',
  )
  expect(document.querySelector('section[aria-label="Notes"]')?.textContent).not.toContain(
    'Nested note',
  )
  expect(
    document.querySelector('.mobile-list')?.firstElementChild?.getAttribute('aria-label'),
  ).toBe('Sub-notebooks')
})
it('shows only Back and note actions in the note header, without the tabs', async () => {
  await click('Direct note')
  const header = document.querySelector('.mobile-note-header')!
  expect([...header.querySelectorAll('button')].map((b) => b.getAttribute('aria-label'))).toEqual([
    'Back',
    'Note actions',
  ])
  expect(header.textContent).toBe('')
  expect(document.querySelector('.mobile-save-status')).toBeNull()
  expect(document.querySelector('.mobile-tabs')).toBeNull()
  await click('Note actions')
  expect(document.querySelector('[role="dialog"]')).toBeTruthy()
  await androidBack()
  expect(document.querySelector('[role="dialog"]')).toBeNull()
  expect(document.querySelector('.note-title')).toBeTruthy()
  await click('Note actions')
  expect(document.querySelector('[role="dialog"]')).toBeTruthy()
  await androidBack()
  expect(document.querySelector('[role="dialog"]')).toBeNull()
  expect(document.querySelector('.note-title')).toBeTruthy()
})
it('returns to the search and scroll position without opening the keyboard on an existing note', async () => {
  await click('Search notes')
  await input('Search notes', 'Direct')
  document.querySelector<HTMLElement>('.mobile-list')!.scrollTop = 125
  await click('Direct note')
  expect(document.activeElement?.getAttribute('aria-label')).not.toBe('Note title')
  expect(document.querySelector('.writing-cursor-layer')).toBeNull()
  await androidBack()
  expect(document.querySelector<HTMLInputElement>('input[aria-label="Search notes"]')!.value).toBe(
    'Direct',
  )
  expect(document.querySelector('.mobile-list')!.scrollTop).toBe(125)
})
it('blocks navigation when saving fails and preserves the note for retry', async () => {
  await click('Direct note')
  const flush = vi.spyOn(library, 'flush').mockRejectedValueOnce(Error('Disk full'))
  await androidBack()
  expect(document.querySelector('.note-title')).toBeTruthy()
  expect(document.querySelector('[role="alert"]')?.textContent).toContain('Disk full')
  flush.mockResolvedValue(undefined)
  await click('Retry')
  await androidBack()
  expect(document.querySelector('.mobile-list')).toBeTruthy()
})
it('focuses a new title after the navigation guard unlocks editing, and title keys enter the body', async () => {
  await click('New note')
  const title = document.querySelector<HTMLTextAreaElement>('.note-title')!
  expect(title.disabled).toBe(false)
  expect(document.activeElement).toBe(title)
  for (const key of ['Enter', 'ArrowDown']) {
    title.focus()
    const event = new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true })
    await act(async () => {
      title.dispatchEvent(event)
      await new Promise((resolve) => setTimeout(resolve, 30))
    })
    expect(event.defaultPrevented).toBe(true)
    expect(document.activeElement?.classList.contains('tiptap')).toBe(true)
  }
})
it('opens settings categories as pages, preserves values, and hides desktop-only settings', async () => {
  await browse()
  await click('Settings')
  expect(document.querySelector('[aria-label="Theme"]')).toBeNull()
  await click('Typography')
  await click('Note font')
  expect([...document.querySelectorAll('.mobile-popup button')].map((o) => o.textContent)).toEqual([
    'System sans',
    'System serif',
    'System monospace',
  ])
  await click('System serif')
  await click('Back')
  await click('Typography')
  expect(document.querySelector('[aria-label="Note font"]')?.textContent).toBe('System serif')
  await click('Back')
  await click('Editor')
  expect(document.querySelector('[aria-label="Cursor style"]')).toBeNull()
  expect(document.querySelector('[aria-label="Writing width"]')).toBeNull()
  expect(document.querySelector('[aria-label="Line spacing"]')).toBeTruthy()
  expect(document.querySelector('[aria-label="List item spacing"]')).toBeTruthy()
})
it('applies formatting to the selected text with undo and redo using the shared editor', async () => {
  await click('Direct note')
  const editor = getEditor('Direct note', library.getSnapshot().notes[0].content)
  await act(async () => {
    editor.commands.setTextSelection({ from: 1, to: 5 })
  })
  await click('Bold')
  expect(editor.getJSON().content?.[0].content?.[0].marks?.[0].type).toBe('bold')
  await click('Undo')
  expect(editor.getJSON().content?.[0].content?.[0].marks).toBeUndefined()
  await click('Redo')
  expect(editor.getJSON().content?.[0].content?.[0].marks?.[0].type).toBe('bold')
})
it('keeps settings and nested notebook history typed and bounded at the library root', () => {
  const initial = initialNavigation()
  expect(mobileNavigation(initial, { type: 'back' })).toBe(initial)
  const nested = mobileNavigation(initial, {
    type: 'push',
    route: { kind: 'settings', category: 'sync' },
  })
  expect(mobileNavigation(nested, { type: 'back' })).toEqual(initial)
})

it('switches saved list views while preserving search and scroll and showing context only in All notes', async () => {
  await act(async () => library.setNoteListMode('compact'))
  expect(host.querySelectorAll('.note-list-preview')).toHaveLength(0)
  expect(host.querySelector('.note-list-notebook')?.textContent).toBe('Parent')
  await click('Search notes')
  await input('Search notes', 'Direct')
  const list = host.querySelector<HTMLElement>('.mobile-list')!
  list.scrollTop = 37
  await click('Page actions')
  const preview = document.querySelector<HTMLInputElement>(
    'input[name="note-list-mode"][value="preview"]',
  )!
  expect(preview).toBeTruthy()
  await act(async () => preview.click())
  expect(library.getSnapshot().workspace?.noteListMode).toBe('preview')
  expect(host.querySelector('.note-list-preview')?.textContent).toBe('Body Direct note')
  expect(host.querySelector<HTMLInputElement>('input[aria-label="Search notes"]')?.value).toBe(
    'Direct',
  )
  expect(list.scrollTop).toBe(37)
  await click('Direct note')
  await androidBack()
  expect(host.querySelector('.note-list-preview')?.textContent).toBe('Body Direct note')
  await browse()
  await act(async () =>
    document.querySelector<HTMLButtonElement>('.mobile-browse .mobile-book-label')!.click(),
  )
  expect(host.querySelector('.note-list-notebook')).toBeNull()
  expect(host.querySelector('.note-list-preview')?.textContent).toBe('Body Direct note')
  await click('Page actions')
  await act(async () =>
    document
      .querySelector<HTMLInputElement>('input[name="note-list-mode"][value="compact"]')!
      .click(),
  )
  expect(host.querySelector('.note-list-preview')).toBeNull()
})

it('restores an offscreen virtual list and its focusable note after Android Back', async () => {
  const notes = Array.from({ length: 1000 }, (_, index) => ({
    ...makeNote(`Large ${String(index).padStart(5, '0')}`, 'parent'),
    updated: 1000 - index,
  }))
  await act(async () => library.setNotes(notes))
  const pane = document.querySelector<HTMLElement>('.mobile-list')!
  const offset = 500 * 52
  await act(async () => {
    pane.scrollTop = offset
    pane.dispatchEvent(new Event('scroll'))
  })
  expect(pane.querySelectorAll('.mobile-note-row').length).toBeLessThan(50)
  await click('Large 00500')
  expect(document.querySelector('.mobile-note-scroll')).toBeTruthy()
  await androidBack()
  const restored = document.querySelector<HTMLElement>('.mobile-list')!
  expect(restored.scrollTop).toBe(offset)
  expect(restored.querySelectorAll('.mobile-note-row').length).toBeLessThan(50)
  expect(document.querySelector('[aria-label="Large 00500"]')).toBeTruthy()
})

it('marks the shell with the saved checkbox side', async () => {
  const shell = document.querySelector<HTMLElement>('.mobile-app')!
  expect(shell.dataset.checkboxSide).toBe('right')
  const { appearance } = library.getSnapshot()
  await act(async () => library.setAppearance({ ...appearance, mobileCheckboxSide: 'left' }))
  expect(shell.dataset.checkboxSide).toBe('left')
  await act(async () => library.setAppearance(appearance))
})

it('takes color mode from the document root and mirrors the desktop sidebar in the browse menu', async () => {
  const appearance = library.getSnapshot().appearance
  expect(document.documentElement.dataset.palette).toBeUndefined()
  expect(document.documentElement.dataset.theme).toMatch(/^(light|dark)$/)
  expect(document.querySelector('.mobile-app')!.hasAttribute('data-theme')).toBe(false)
  const sheet = await browse()
  expect(sheet.hasAttribute('data-theme')).toBe(false)
  expect(sheet.querySelector('[aria-current="page"]')?.textContent).toBe('All notes2')
  expect(sheet.querySelector('nav[aria-label="More"]')?.textContent).toBe('StatusTagsPDFsTrash')
  await act(async () => library.setAppearance({ ...appearance, sidebarCounts: false }))
  expect(sheet.querySelector('[aria-current="page"]')?.textContent).toBe('All notes')
  expect(sheet.querySelector('.mobile-book-label .count')?.textContent).toBe('')
  await act(async () => library.setAppearance(appearance))
})

it('shows an inline create action only on empty pages that accept new items', async () => {
  const empty = () => document.querySelector('.mobile-empty')?.textContent
  await browse()
  await click('Trash')
  expect(empty()).toBe('Trash is empty')
  expect(document.querySelector('.mobile-compose')).toBeNull()
  await browse()
  await click('Status')
  await click('On Hold')
  expect(empty()).toBe('No notes hereNew note')
  expect(document.querySelector('.mobile-compose')).toBeTruthy()
})

it('opens note actions from a long-press, and keeps a button for keyboard and screen readers', async () => {
  const row = document.querySelector<HTMLElement>('.mobile-note-row')!
  const longPress = new MouseEvent('contextmenu', { bubbles: true, cancelable: true })
  await act(async () => row.querySelector('.mobile-note-label')!.dispatchEvent(longPress))
  expect(longPress.defaultPrevented).toBe(true)
  expect(document.querySelector('.mobile-popup')?.getAttribute('aria-label')).toBe('Direct note')
  expect(
    [...document.querySelectorAll('.mobile-sheet-tiles button')].map((b) => [
      b.getAttribute('aria-label') ?? b.textContent,
      b.textContent,
    ]),
  ).toEqual([
    ['Pin to top', 'Pin'],
    ['Add to Quick Access', 'Quick Access'],
    ['Duplicate', 'Duplicate'],
    ['Copy link to note', 'Copy link'],
  ])
  expect(document.querySelector('.mobile-sheet-value')?.textContent).toBe('Parent')
  await androidBack()
  expect(document.querySelector('.mobile-popup')).toBeNull()
  await click('Actions for Direct note')
  await click('Pin to top')
  expect(library.getSnapshot().notes.find((n) => n.id === 'Direct note')?.pinned).toBe(true)
})

it('sets a note status from its actions and lists status views in the browse menu', async () => {
  const sheet = await browse()
  await click('Status')
  expect(
    [...sheet.querySelectorAll('nav[aria-label="Status"] button')].map((b) => b.textContent),
  ).toEqual(['Active', 'On Hold', 'Completed', 'Dropped'])
  // Back leaves the inner page before it closes the sheet.
  await androidBack()
  expect(document.querySelector('nav[aria-label="Notes navigation"]')).toBeTruthy()
  await androidBack()

  await click('Actions for Direct note')
  expect(find('Status').textContent).toBe('StatusNone')
  await click('Status')
  expect(document.querySelector('.mobile-popup')?.getAttribute('aria-label')).toBe('Status')
  await act(async () =>
    [...document.querySelectorAll<HTMLLabelElement>('.mobile-membership')]
      .find((label) => label.textContent === 'On Hold')!
      .querySelector('input')!
      .click(),
  )
  const status = () => library.getSnapshot().notes.find((n) => n.id === 'Direct note')?.status
  expect(status()).toBe('onHold')
  await androidBack()

  await browse()
  await click('Status')
  await click('On Hold1')
  expect(document.querySelector('.mobile-app h1, .mobile-app header')?.textContent).toContain(
    'On Hold',
  )
  expect(document.querySelector('[data-note-id="Direct note"]')).toBeTruthy()
  expect(document.querySelector('[data-note-id="Nested note"]')).toBeNull()
})

it('shows the notebook beside the title, and only an icon when uncategorized', async () => {
  const note = (id: string) =>
    document.querySelector<HTMLElement>(`[data-note-id="${id}"] .mobile-note-line`)!
  expect(note('Direct note').querySelector('.note-list-notebook')?.textContent).toBe('Parent')
  await act(async () =>
    library.setNotes([{ ...makeNote('Loose note', 'parent'), notebookIds: [] }]),
  )
  expect(note('Loose note').querySelector('.note-list-notebook')).toBeNull()
  expect(note('Loose note').querySelector('.mobile-note-book svg')).toBeTruthy()
})

it('closes the table of contents from its own header', async () => {
  await click('Direct note')
  await click('Note actions')
  await click('Table of contents')
  expect(document.querySelector('.note-outline')?.getAttribute('data-mode')).toBe('overlay')
  await click('Close table of contents')
  await androidBack()
  expect(document.querySelector('.mobile-list')).toBeTruthy()
})

const page = () => document.querySelector('.mobile-app')!
const taskRow = (title: string) =>
  [...document.querySelectorAll<HTMLElement>('.mobile-task-row')].find((row) =>
    row.textContent?.includes(title),
  )!
const fixtureProject = {
  id: 'timeline-project',
  name: 'Timeline project',
  description: '',
  status: 'active',
  startDate: null,
  endDate: null,
  color: 'teal',
  icon: null,
  notebookId: null,
  sort: 1,
  created: 1,
  updated: 1,
  revision: 0,
  deletedAt: null,
} as unknown as Project
const storedTask = (title: string) =>
  projectStore.getSnapshot().tasks.find((t) => t.title === title && t.deletedAt === null)!
/** Opens a tab, or one of the lists and projects under the Tasks title. */
async function openList(name: string) {
  if (name === 'Calendar') return tab(name)
  await tab('Tasks')
  if (!document.querySelector('.mobile-title-button')) await tab('Tasks')
  const row = [...(await browse()).querySelectorAll('button')].find((b) =>
    b.textContent?.startsWith(name),
  )!
  expect(row, name).toBeTruthy()
  await act(async () => row.click())
}
/** Adds a task from the page's + button and waits for the sheet to close. */
async function addTask(text: string) {
  await click('Add task')
  const field = document.querySelector<HTMLInputElement>('.mobile-add-task .new-task-input')!
  await setText(field, text)
  await act(async () => field.form!.requestSubmit())
  await vi.waitFor(() => expect(document.querySelector('.mobile-add-task')).toBeNull())
}
async function openTaskRow(title: string) {
  await act(async () => taskRow(title).querySelector<HTMLElement>('.mobile-task-label')!.click())
}
async function setText(el: HTMLTextAreaElement | HTMLInputElement, value: string) {
  const proto = el instanceof HTMLTextAreaElement ? HTMLTextAreaElement : HTMLInputElement
  await act(async () => {
    Object.getOwnPropertyDescriptor(proto.prototype, 'value')!.set!.call(el, value)
    el.dispatchEvent(new Event('input', { bubbles: true }))
  })
}

describe('tab navigation', () => {
  const kinds = (state: MobileNavigation) => currentRoutes(state).map((route) => route.kind)
  const task = { kind: 'task', id: 't1', scroll: 0 } as const

  it('opens projects over the tab list, so Back walks down to it and then to Notes', () => {
    const list = mobileNavigation(initialNavigation(), { type: 'projects' })
    expect(kinds(list)).toEqual(['tasks', 'projects'])
    const project = mobileNavigation(initialNavigation(), { type: 'projects', project: 'p1' })
    expect(currentRoutes(project).at(-1)).toEqual(projectRoute('p1'))
    const opened = mobileNavigation(project, { type: 'push', route: task })
    let state = mobileNavigation(mobileNavigation(opened, { type: 'back' }), { type: 'back' })
    expect(kinds(state)).toEqual(['tasks'])
    state = mobileNavigation(state, { type: 'back' })
    expect(state.tab).toBe('notes')
    expect(mobileNavigation(state, { type: 'back' })).toBe(state)
  })

  it('keeps each tab where it was, and returns to the list and then the first page on a second tap', () => {
    let state = mobileNavigation(initialNavigation(), { type: 'tasks', view: 'next7' })
    state = mobileNavigation(state, { type: 'push', route: task })
    state = mobileNavigation(state, { type: 'tab', tab: 'habits' })
    expect(kinds(state)).toEqual(['habits'])
    state = mobileNavigation(state, { type: 'tab', tab: 'tasks' })
    expect(kinds(state)).toEqual(['tasks', 'task'])
    state = mobileNavigation(state, { type: 'tab', tab: 'tasks' })
    expect(currentRoutes(state)).toEqual([{ kind: 'tasks', view: 'next7', scroll: 0 }])
    state = mobileNavigation(state, { type: 'tab', tab: 'tasks' })
    expect(currentRoutes(state)).toEqual([{ kind: 'tasks', view: 'today', scroll: 0 }])
  })

  it('opens a reminder in Tasks from any tab, once', () => {
    const open = { type: 'push', route: task, tab: 'tasks' } as const
    const state = mobileNavigation(initialNavigation(), open)
    expect(state.tab).toBe('tasks')
    expect(kinds(mobileNavigation(state, open))).toEqual(['tasks', 'task'])
  })
})

it('switches tabs, keeping an open project, and leaves the app only from Notes', async () => {
  await openList('Website relaunch')
  await tab('Habits')
  expect(heading()).toBe('Habits')
  expect(document.querySelector('.mobile-tabs [aria-current="page"]')?.textContent).toBe('Habits')
  expect(find('New habit')).toBeTruthy()
  await click('Activity')
  expect(heading()).toBe('Activity')
  await androidBack()
  await tab('Tasks')
  expect(heading()).toBe('Website relaunch')
  await tab('Tasks')
  expect(heading()).toBe('Today')
  vi.mocked(tauriCore.invoke).mockClear()
  await androidBack()
  expect(heading()).toBe('All notes')
  expect(tauriCore.invoke).not.toHaveBeenCalledWith('mobile_background')
  await androidBack()
  expect(tauriCore.invoke).toHaveBeenCalledWith('mobile_background')
})

it('keeps a failed task draft for retry, then closes on success', async () => {
  await tab('Tasks')
  await click('Add task')
  const field = document.querySelector<HTMLInputElement>('.mobile-add-task .new-task-input')!
  await setText(field, 'Retry this task')
  const save = vi.spyOn(projectStore, 'save').mockRejectedValueOnce(Error('Disk full'))
  try {
    await act(async () => field.form!.requestSubmit())
    expect(document.querySelector('.mobile-add-task [role="alert"]')?.textContent).toContain('Disk full')
    expect(field.value).toBe('Retry this task')
  } finally {
    save.mockRestore()
  }
  await act(async () => field.form!.requestSubmit())
  await vi.waitFor(() => expect(document.querySelector('.mobile-add-task')).toBeNull())
  expect(storedTask('Retry this task')).toBeTruthy()
})

it('fills in the page and the picked date when adding from the sheet', async () => {
  await tab('Calendar')
  localStorage.removeItem('stash-calendar-date')
  await click('Add task')
  const priorityPress = new MouseEvent('mousedown', { bubbles: true, cancelable: true })
  document.querySelector('.add-task-chips [data-priority]')!.dispatchEvent(priorityPress)
  expect(priorityPress.defaultPrevented).toBe(true)
  await click('Priority: None')
  expect(document.querySelector('.mobile-popup')?.getAttribute('aria-label')).toBe('Priority')
  await click('Low')
  const chip = () => document.querySelector<HTMLElement>('.add-task-buttons .is-date')!
  expect(chip().textContent).toContain('Today')
  await act(async () => chip().click())
  await act(async () =>
    [...document.querySelectorAll<HTMLElement>('.mobile-when-presets button')]
      .find((b) => b.textContent?.startsWith('Tomorrow'))!
      .click(),
  )
  await click('Add time')
  const field = document.querySelector<HTMLInputElement>('.mobile-add-task .new-task-input')!
  await setText(field, 'Picked in the sheet')
  const description = document.querySelector<HTMLTextAreaElement>('.mobile-draft-description')!
  await setText(description, '  Gate 12\nBring tickets  ')
  // Pressing send must not take focus from the field, while the save is pending.
  const press = new MouseEvent('mousedown', { bubbles: true, cancelable: true })
  document.querySelector('.add-task-submit')!.dispatchEvent(press)
  expect(press.defaultPrevented).toBe(true)
  await act(async () => field.form!.requestSubmit())
  await vi.waitFor(() => expect(storedTask('Picked in the sheet')).toBeTruthy())
  expect(effectiveDueDate(storedTask('Picked in the sheet'))).toBe(addDays(today(), 1))
  expect(storedTask('Picked in the sheet').schedule?.kind).toBe('point')
  expect(storedTask('Picked in the sheet').priority).toBe(1)
  expect(storedTask('Picked in the sheet').description).toBe('Gate 12\nBring tickets')
  expect(document.querySelector('.mobile-add-task')).toBeNull()
})

it('schedules a task from smart input and lists it under Next 7 Days with its project', async () => {
  await openList('Inbox')
  await click('Add task')
  const input = document.querySelector<HTMLInputElement>('.mobile-add-task .new-task-input')!
  await setText(input, 'Call vendor tomorrow @2pm')
  expect(document.querySelector('.add-task-buttons .is-date')!.textContent).toBe(
    'Tomorrow · 2:00 PM',
  )
  await act(async () => input.form!.requestSubmit())
  await vi.waitFor(() => expect(storedTask('Call vendor').schedule?.kind).toBe('point'))
  expect(document.querySelector('.mobile-add-task')).toBeNull()
  await openList('Next 7 Days')
  expect(page().querySelector('.mobile-heading-title')!.textContent).toBe('Next 7 Days')
  expect(taskRow('Call vendor').textContent).toContain('Inbox')
})

it('switches a project to Board columns and the project list to a Timeline', async () => {
  await openList('All projects')
  await act(async () => {
    await projectStore.save({
      projects: [{ ...fixtureProject, startDate: '2026-01-01', endDate: '2026-03-01' }],
    })
  })
  const layout = (name: string) =>
    [...document.querySelectorAll<HTMLElement>('.mobile-layout-switch button')].find(
      (b) => b.textContent === name,
    )!
  await act(async () => layout('Timeline').click())
  expect(page().querySelector('.timeline-grid')).toBeTruthy()
  await act(async () => page().querySelector<HTMLElement>('button.timeline-label')!.click())
  await addTask('Card')
  await vi.waitFor(() => expect(storedTask('Card')).toBeTruthy())
  await click('Show board')
  const columns = [...document.querySelectorAll('.mobile-board-column')]
  expect(columns.map((column) => column.getAttribute('aria-label'))).toEqual([
    'To do',
    'Doing',
    'Done',
  ])
  expect(columns[0].textContent).toContain('Card')
})

it('offers PDFs in the browse menu', async () => {
  await browse()
  await click('PDFs')
  expect(document.querySelector('nav[aria-label="PDFs"]')).toBeTruthy()
  expect(find('Open PDF')).toBeTruthy()
})

it('opens the project store and waits for task saves when the library flushes', async () => {
  expect(projectStore.getSnapshot().ready).toBe(true)
  const flush = vi.spyOn(projectStore, 'flush')
  await act(async () => root.render(<MobileApp key="again" />))
  await act(async () => library.flush())
  expect(flush).toHaveBeenCalledTimes(1)
})

it('walks project list, project, task and back with Android Back', async () => {
  await openList('All projects')
  expect(heading()).toBe('Projects')
  await act(async () =>
    [...page().querySelectorAll<HTMLElement>('button')]
      .find((b) => b.textContent?.includes('Website relaunch'))!
      .click(),
  )
  expect(heading()).toBe('Website relaunch')
  expect(find('Back')).toBeTruthy()
  await openTaskRow('Write homepage copy')
  expect(document.querySelector<HTMLTextAreaElement>('[aria-label="Task title"]')?.value).toBe(
    'Write homepage copy',
  )
  expect(document.querySelector('.mobile-header-context')?.textContent).toBe('Website relaunch')
  await click('Task actions')
  expect(document.querySelector('.mobile-popup')).toBeTruthy()
  await androidBack()
  expect(document.querySelector('.mobile-popup')).toBeNull()
  expect(document.querySelector('[aria-label="Task title"]')).toBeTruthy()
  await androidBack()
  expect(document.querySelector('.mobile-header h1')?.textContent).toBe('Website relaunch')
  await androidBack()
  expect(document.querySelector('.mobile-header h1')?.textContent).toBe('Projects')
  await androidBack()
  expect(heading()).toBe('Today')
})

it('creates, edits, completes and deletes a task, with undo', async () => {
  await openList('Inbox')
  await addTask('Water the ferns')
  expect(taskRow('Water the ferns')).toBeTruthy()

  await openTaskRow('Water the ferns')
  // Android Back can leave a focused field without a blur; the edit must still save.
  await setText(
    document.querySelector<HTMLTextAreaElement>('[aria-label="Task title"]')!,
    'Water the big ferns',
  )
  await androidBack()
  expect(storedTask('Water the big ferns')).toBeTruthy()

  await openTaskRow('Water the big ferns')
  await click('Next status: Doing')
  expect(storedTask('Water the big ferns').status).toBe('doing')
  await click('Priority: None')
  await click('High')
  expect(storedTask('Water the big ferns').priority).toBe(3)
  await androidBack()

  await act(async () =>
    taskRow('Water the big ferns').querySelector<HTMLElement>('[role="checkbox"]')!.click(),
  )
  // The check draws first; the task completes after a short hold.
  expect(storedTask('Water the big ferns').status).toBe('doing')
  await act(() => new Promise((resolve) => setTimeout(resolve, motion.tick * 2 + 20)))
  expect(storedTask('Water the big ferns').status).toBe('done')
  // Done is collapsed by default.
  expect(document.querySelector('section[aria-label="Done"]')?.textContent).not.toContain('ferns')
  await act(async () =>
    document.querySelector<HTMLElement>('section[aria-label="Done"] button')!.click(),
  )
  await act(async () =>
    taskRow('Water the big ferns')
      .querySelector<HTMLElement>('[aria-label="Actions for Water the big ferns"]')!
      .click(),
  )
  await click('Delete task')
  expect(storedTask('Water the big ferns')).toBeUndefined()
  await click('Undo')
  expect(storedTask('Water the big ferns')).toBeTruthy()
})

it('leaves a deleted task page, and creates and deletes projects', async () => {
  await tab('Tasks')
  await browse()
  await click('New project')
  await setText(document.querySelector<HTMLInputElement>('#project-name')!, 'Move house')
  await click('Create project')
  expect(document.querySelector('.mobile-header h1')?.textContent).toBe('Move house')
  await addTask('Pack books')
  await openTaskRow('Pack books')
  await click('Task actions')
  await click('Delete task')
  expect(document.querySelector('.mobile-header h1')?.textContent).toBe('Move house')
  await click('Project actions')
  await click('Delete project')
  await act(async () =>
    document
      .querySelector('.dialog form')!
      .dispatchEvent(new Event('submit', { bubbles: true, cancelable: true })),
  )
  expect(document.querySelector('.mobile-header h1')?.textContent).toBe('Projects')
  expect(document.querySelector('.mobile-project-scroll')?.textContent).not.toContain('Move house')
  expect(document.querySelector('.notice')?.textContent).toContain('Deleted “Move house”')
})

it('renders, toggles and opens task mentions in the mobile editor', async () => {
  const task = storedTask('Book the dentist')
  const note = makeNote('Mention note', 'parent')
  note.content = {
    type: 'doc',
    content: [
      {
        type: 'paragraph',
        content: [
          { type: 'taskReference', attrs: { taskId: task.id, fallbackTitle: 'Old title' } },
        ],
      },
    ],
  }
  await act(async () => library.setNotes([note]))
  await click('Mention note')
  const chip = document.querySelector<HTMLElement>('.task-ref')!
  expect(chip.querySelector('.task-ref-title')?.textContent).toBe('Book the dentist')
  const before = library.getSnapshot().notes[0].updated
  await act(async () => chip.querySelector<HTMLElement>('[role="checkbox"]')!.click())
  expect(storedTask('Book the dentist').status).toBe('done')
  expect(chip.dataset.status).toBe('done')
  expect(library.getSnapshot().notes[0].updated).toBe(before)
  await act(async () => chip.querySelector<HTMLElement>('[role="checkbox"]')!.click())
  expect(storedTask('Book the dentist').status).toBe('todo')
  await act(async () => chip.querySelector<HTMLElement>('.task-ref-title')!.click())
  expect(document.querySelector<HTMLTextAreaElement>('[aria-label="Task title"]')?.value).toBe(
    'Book the dentist',
  )
  await androidBack()
  expect(document.querySelector('.task-ref')).toBeTruthy()
})

it('creates, edits, duplicates and deletes a task filter from the browse menu, with undo', async () => {
  try {
    await tab('Tasks')
    await browse()
    await click('Filters')
    expect(document.querySelector('nav[aria-label="Filters"]')?.textContent).toContain(
      'Save tasks that match',
    )
    await click('New filter')
    await setText(document.querySelector<HTMLInputElement>('#filter-name')!, 'Weekly')
    await click('Inbox')
    await click('Create filter')
    expect(heading()).toBe('Weekly')
    expect(page().querySelector('.mobile-filter-description')?.textContent).toBe(
      'Open tasks · Inbox',
    )
    expect(taskRow('Renew passport')).toBeTruthy()

    await addTask('Pay rent')
    await vi.waitFor(() => expect(taskRow('Pay rent')).toBeTruthy())

    await click('Filter actions')
    await click('Edit filter')
    await setText(document.querySelector<HTMLInputElement>('#filter-name')!, 'Rent')
    await click('Save')
    expect(heading()).toBe('Rent')

    await click('Filter actions')
    await click('Duplicate filter')
    expect(heading()).toBe('Rent copy')
    expect(library.getSnapshot().appearance.taskFilters.map((f) => f.name)).toEqual([
      'Rent',
      'Rent copy',
    ])

    await click('Filter actions')
    await click('Delete filter')
    expect(heading()).toBe('Today')
    expect(document.querySelector('.notice')?.textContent).toContain(
      'Deleted the filter “Rent copy”.',
    )
    await click('Undo')
    expect(library.getSnapshot().appearance.taskFilters.map((f) => f.name)).toEqual([
      'Rent',
      'Rent copy',
    ])
    await browse()
    await click('Filters')
    expect(document.querySelector('nav[aria-label="Filters"]')?.textContent).toContain('Rent copy')
  } finally {
    const current = library.getSnapshot().appearance
    library.setAppearance({ ...current, taskFilters: [] })
  }
})

it('sets the date, time, repeat and reminders in one sheet, with Back leaving inner pages first', async () => {
  const title = () => document.querySelector('.mobile-sheet h2')?.textContent
  const task = () => storedTask('Write homepage copy')
  await openList('Website relaunch')
  await openTaskRow('Write homepage copy')
  expect(page().querySelector('.mobile-detail-footer')?.textContent).toMatch(
    /^Created .+ · Edited .+$/,
  )
  await act(async () => {
    updateTask(task(), {
      dueDate: null,
      dueTime: null,
      schedule: null,
      repeat: null,
      startDate: null,
    })
  })

  await click('Set date')
  expect(title()).toBe('Date & time')
  await act(async () =>
    [...document.querySelectorAll<HTMLElement>('.mobile-when-presets button')]
      .find((b) => b.textContent?.startsWith('Today'))!
      .click(),
  )
  expect(effectiveDueDate(task())).toBe(today())

  const typed = document.querySelector<HTMLInputElement>('[aria-label="Type a date or time"]')!
  await setText(typed, 'tomorrow 3pm')
  await act(async () => document.querySelector<HTMLElement>('.mobile-when-parsed')!.click())
  expect(effectiveDueDate(task())).toBe(addDays(today(), 1))
  expect(task().schedule?.kind).toBe('point')
  expect(page().querySelector('#mobile-task-date')?.textContent).toContain('3:00 PM')

  const row = (label: string) =>
    act(async () =>
      [...document.querySelectorAll<HTMLElement>('.mobile-when-link')]
        .find((b) => b.textContent?.startsWith(label))!
        .click(),
    )
  await row('Time')
  expect(title()).toBe('Time')
  await click('Range')
  expect(task().schedule?.kind).toBe('range')
  await androidBack()
  expect(title()).toBe('Date & time')

  await row('Repeat')
  await click('Daily')
  expect(task().repeat).toMatchObject({ unit: 'day', interval: 1 })
  await click('Back to date and time')
  expect(title()).toBe('Date & time')
  await click('Clear due date')
  expect(effectiveDueDate(task())).toBeNull()
  await androidBack()
  expect(document.querySelector('.mobile-sheet')).toBeNull()

  // Opened from its own button, an inner page closes straight back to the task.
  await click('Set reminders')
  expect(title()).toBe('Reminders')
  expect(document.querySelector('[aria-label="Back to date and time"]')).toBeNull()
  await androidBack()
  expect(document.querySelector('.mobile-sheet')).toBeNull()
  expect(document.querySelector('[aria-label="Task title"]')).toBeTruthy()
})

it('keeps a separate deadline until the date changes, and moves projects from the header', async () => {
  const at = Date.parse(`${addDays(today(), 1)}T09:00:00Z`)
  await openList('Website relaunch')
  await openTaskRow('Write homepage copy')
  const dueDate = addDays(today(), 9)
  await act(async () => {
    updateTask(storedTask('Write homepage copy'), {
      schedule: { kind: 'range', start: at, end: at + 3 * 86_400_000, timeZone: 'UTC' },
      dueLinked: false,
      dueDate,
    } as Partial<Task>)
  })
  const before = storedTask('Write homepage copy').schedule
  const deadline = [...page().querySelectorAll<HTMLElement>('.mobile-task-value')].find((b) =>
    b.textContent?.startsWith('Deadline'),
  )!
  await act(async () => page().querySelector<HTMLElement>('#mobile-task-date')!.click())
  expect(document.querySelector('.mobile-when-hint.is-warning')?.textContent).toContain('deadline')
  // Tapping the day already chosen changes nothing.
  await act(async () =>
    document.querySelector<HTMLElement>('.mobile-when-calendar [aria-selected="true"] button')!.click(),
  )
  await androidBack()
  expect(storedTask('Write homepage copy')).toMatchObject({ schedule: before, dueDate })
  await act(async () => deadline.click())
  await click('Remove deadline')
  expect(storedTask('Write homepage copy')).toMatchObject({ schedule: before, dueDate: null })
  await androidBack()

  await act(async () =>
    document.querySelector<HTMLElement>('.mobile-header-context button')!.click(),
  )
  expect(document.querySelector('.mobile-popup')?.getAttribute('aria-label')).toBe('Move to project')
})

it('moves a task up and down within its status group from the project task actions', async () => {
  await openList('Website relaunch')
  const todo = () =>
    [
      ...document.querySelectorAll<HTMLElement>(
        'section[aria-label="To do"] .mobile-task-row .mobile-row-title',
      ),
    ].map((title) => title.textContent)
  const before = todo()
  expect(before.length).toBeGreaterThan(1)
  const actions = async (title: string) =>
    act(async () =>
      document
        .querySelector<HTMLButtonElement>(`button[aria-label="Actions for ${title}"]`)!
        .click(),
    )
  await actions(before[0]!)
  expect(find('Move up').disabled).toBe(true)
  await androidBack()

  await actions(before[1]!)
  await click('Move up')
  await vi.waitFor(() => expect(todo().slice(0, 2)).toEqual([before[1], before[0]]))
  // The sheet stays open, so the same task can keep moving.
  expect(find('Move up').disabled).toBe(true)
  await click('Move down')
  await vi.waitFor(() => expect(todo()).toEqual(before))
})

it('offers no reordering in the smart lists', async () => {
  await openList('Next 7 Days')
  const button = document.querySelector<HTMLButtonElement>('button[aria-label^="Actions for"]')
  expect(button).toBeTruthy()
  await act(async () => button!.click())
  expect(find('Move up')).toBeUndefined()
  expect(find('Move to project')).toBeTruthy()
})

describe('board drag', () => {
  const pointer = (type: string, init: MouseEventInit & { pointerType?: string }) => {
    const event = new MouseEvent(type, { bubbles: true, cancelable: true, button: 0, ...init })
    Object.defineProperty(event, 'pointerType', { value: init.pointerType ?? 'mouse' })
    Object.defineProperty(event, 'pointerId', { value: 1 })
    return event
  }
  const column = (label: string) =>
    [
      ...document.querySelectorAll<HTMLElement>(
        `section[aria-label="${label}"] .mobile-task-row .mobile-row-title`,
      ),
    ].map((title) => title.textContent)
  const card = (title: string, within = '.mobile-board') =>
    [...document.querySelectorAll<HTMLElement>(`${within} .mobile-task-row`)].find((row) =>
      row.textContent?.includes(title),
    )!
  const wait = (ms: number) => act(async () => void (await new Promise((r) => setTimeout(r, ms))))
  const layout = () =>
    // jsdom has no layout: columns are 200px wide, cards stack 56px apart.
    vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockImplementation(function (
      this: HTMLElement,
    ) {
      if (this.dataset.column) {
        const left = ['todo', 'doing', 'done'].indexOf(this.dataset.column) * 200
        return { top: 0, bottom: 800, left, right: left + 200, width: 200, height: 800 } as DOMRect
      }
      const rows = [...(this.parentElement?.querySelectorAll('[data-task-id]') ?? [])]
      const top = this.dataset.taskId ? rows.indexOf(this) * 56 : 0
      return { top, bottom: top + 56, left: 0, right: 200, width: 200, height: 56 } as DOMRect
    })
  const open = async () => {
    await openList('Website relaunch')
    await click('Show board')
    layout()
  }

  it('drags a card into another column with a mouse and sets that status', async () => {
    await open()
    const title = column('To do')[0]!
    const was = storedTask(title).sort
    await act(async () => {
      card(title).dispatchEvent(pointer('pointerdown', { clientX: 100, clientY: 28 }))
    })
    await act(async () => {
      window.dispatchEvent(pointer('pointermove', { clientX: 300, clientY: 10 }))
    })
    expect(card(title).classList.contains('is-dragging')).toBe(true)
    expect(document.querySelector('section[aria-label="Doing"]')!.classList).toContain('is-target')
    await act(async () => {
      window.dispatchEvent(pointer('pointerup', { clientX: 300, clientY: 10 }))
    })
    await vi.waitFor(() => expect(column('Doing')).toContain(title))
    expect(column('To do')).not.toContain(title)
    expect(storedTask(title).status).toBe('doing')
    expect(storedTask(title).sort).not.toBe(was)
    expect(document.querySelector('.is-dragging')).toBeNull()
    await wait(100)
  })

  it('lifts a card only after a long press, and a swipe still scrolls', async () => {
    await open()
    const [first, second] = column('To do')
    expect(second).toBeTruthy()

    // Moving before the hold ends is a scroll: nothing lifts.
    await act(async () => {
      card(first!).dispatchEvent(pointer('pointerdown', { pointerType: 'touch', clientX: 100, clientY: 28 }))
      window.dispatchEvent(pointer('pointermove', { pointerType: 'touch', clientX: 100, clientY: 60 }))
    })
    await wait(450)
    expect(document.querySelector('.is-dragging')).toBeNull()
    await act(async () => {
      window.dispatchEvent(pointer('pointerup', { pointerType: 'touch', clientX: 100, clientY: 60 }))
    })

    // A still finger lifts the card after the hold; dropping it below the second reorders.
    await act(async () => {
      card(first!).dispatchEvent(pointer('pointerdown', { pointerType: 'touch', clientX: 100, clientY: 28 }))
    })
    expect(document.querySelector('.is-dragging')).toBeNull()
    await wait(450)
    expect(card(first!).classList.contains('is-dragging')).toBe(true)
    await act(async () => {
      window.dispatchEvent(pointer('pointermove', { pointerType: 'touch', clientX: 100, clientY: 10_000 }))
    })
    await act(async () => {
      window.dispatchEvent(pointer('pointerup', { pointerType: 'touch', clientX: 100, clientY: 10_000 }))
    })
    await vi.waitFor(() => expect(column('To do').at(-1)).toBe(first))
    expect(storedTask(first!).status).toBe('todo')
    await wait(100)
  })

  it('reorders a project list by holding a row, and opens its actions when let go in place', async () => {
    await openList('Website relaunch')
    layout()
    const before = column('To do')
    expect(before.length).toBeGreaterThan(1)
    const row = (title: string) => card(title, 'section[aria-label="To do"]')
    const touch = (type: string, clientY: number) =>
      pointer(type, { pointerType: 'touch', clientX: 100, clientY })

    // Moving before the hold ends is a scroll: nothing lifts.
    await act(async () => {
      row(before[0]!).dispatchEvent(touch('pointerdown', 28))
      window.dispatchEvent(touch('pointermove', 60))
    })
    await wait(450)
    expect(document.querySelector('.is-dragging')).toBeNull()
    await act(async () => void window.dispatchEvent(touch('pointerup', 60)))

    await act(async () => void row(before[0]!).dispatchEvent(touch('pointerdown', 28)))
    await wait(450)
    expect(row(before[0]!).classList.contains('is-dragging')).toBe(true)
    await act(async () => void window.dispatchEvent(touch('pointermove', 10_000)))
    await act(async () => void window.dispatchEvent(touch('pointerup', 10_000)))
    await vi.waitFor(() => expect(column('To do')).toEqual([...before.slice(1), before[0]]))
    expect(find('Move up')).toBeUndefined()
    await wait(100)

    const moved = column('To do')
    await act(async () => void row(moved[0]!).dispatchEvent(touch('pointerdown', 28)))
    await wait(450)
    await act(async () => void window.dispatchEvent(touch('pointerup', 28)))
    expect(find('Move down')).toBeTruthy()
    expect(column('To do')).toEqual(moved)
  })

  it('shows the due day, tags and priority on a row, and drops them once done', async () => {
    const task = storedTask('Set up redirects for retired pages')
    updateTask(task, { dueDate: today(), priority: 3, tags: ['launch'] })
    await openList('Website relaunch')
    const row = () => card(task.title, '.mobile-project-scroll')
    await vi.waitFor(() => expect(row().querySelector('.mobile-row-end')?.textContent).toContain('Today'))
    expect(row().querySelector('.mobile-row-meta')?.textContent).toContain('#launch')
    expect(row().querySelector('[role="checkbox"]')?.getAttribute('data-priority')).toBe('3')
    expect(row().textContent).toContain('High priority')
    await act(async () => updateTask(storedTask(task.title), { status: 'done' }))
    await act(async () =>
      document.querySelector<HTMLElement>('section[aria-label="Done"] button')!.click(),
    )
    expect(row().textContent).toBe(task.title)
  })

  it('keeps a card where it was when it is released in place or the gesture is cancelled', async () => {
    await open()
    const before = column('To do')
    await act(async () => {
      card(before[0]!).dispatchEvent(pointer('pointerdown', { pointerType: 'touch', clientX: 100, clientY: 28 }))
    })
    await wait(450)
    await act(async () => {
      window.dispatchEvent(pointer('pointermove', { pointerType: 'touch', clientX: 300, clientY: 10 }))
      window.dispatchEvent(pointer('pointercancel', { pointerType: 'touch', clientX: 300, clientY: 10 }))
    })
    expect(document.querySelector('.is-dragging')).toBeNull()
    expect(column('To do')).toEqual(before)
    expect(column('Doing')).not.toContain(before[0])
  })
})

it('closes the date picker before the habit draft on Android Back', async () => {
  await tab('Habits')
  await click('New habit')
  const field = document.querySelector<HTMLInputElement>('.habit-dialog input')!
  await setText(field, 'Read before bed')
  await act(async () => document.querySelector<HTMLButtonElement>('.habit-dialog .date-field')!.click())
  expect(document.querySelector('.date-picker')).toBeTruthy()
  await androidBack()
  expect(document.querySelector('.date-picker')).toBeNull()
  expect(field.isConnected).toBe(true)
  expect(field.value).toBe('Read before bed')
  await androidBack()
  expect(document.querySelector('.habit-dialog')).toBeNull()
})

it('commits a focused habit log and name when Android Back or app pause flushes the library', async () => {
  await tab('Habits')
  const open = async () => {
    const habit = document.querySelector<HTMLButtonElement>('.mobile-habit-name')!
    await act(async () => habit.click())
  }
  const note = () => document.querySelector<HTMLTextAreaElement>('.habit-log-input')!
  const name = () => document.querySelector<HTMLInputElement>('[aria-label="Habit name"]')!
  await open()
  const before = note().value
  const previousName = name().value
  await act(async () => note().focus())
  await setText(note(), 'Five pages before bed')
  // Back has already hidden the keyboard. The WebView still has a focused textarea.
  await androidBack()
  await open()
  expect(note().value).toBe('Five pages before bed')
  await act(async () => name().focus())
  await setText(name(), 'Read before bed')
  await act(async () => library.flush())
  await androidBack()
  await open()
  expect(name().value).toBe('Read before bed')
  await act(async () => name().focus())
  await setText(name(), previousName)
  await act(async () => note().focus())
  await setText(note(), before)
  await androidBack()
})

it('shows habits as one week grid where any day can be checked off', async () => {
  await tab('Habits')
  const row = () =>
    [...document.querySelectorAll<HTMLElement>('.mobile-habit-list .mobile-habit')].find((item) =>
      item.textContent?.includes('Read a book'),
    )!
  const days = () => [...row().querySelectorAll<HTMLElement>('.habit-day')]
  expect(days()).toHaveLength(7)
  expect(days()[6]!.classList).toContain('is-today')
  expect(document.querySelector('.mobile-habit-head .is-today')?.textContent).toMatch(/^Today\d+$/)
  for (const index of [1, 6]) {
    const was = days()[index]!.getAttribute('aria-pressed')
    await act(async () => days()[index]!.click())
    expect(days()[index]!.getAttribute('aria-pressed')).not.toBe(was)
    await act(async () => days()[index]!.click())
    expect(days()[index]!.getAttribute('aria-pressed')).toBe(was)
  }
})

it('shows the formatting bar only while the note body is being edited', async () => {
  await click('Direct note')
  const shell = document.querySelector<HTMLElement>('.mobile-app')!
  expect(shell.dataset.writing).toBeUndefined()
  const body = document.querySelector<HTMLElement>('.tiptap')!
  await act(async () => body.focus())
  expect(shell.dataset.writing).toBe('true')
  // Its own controls, such as the text style list, keep it.
  await act(async () => document.querySelector<HTMLElement>('[aria-label="Text style"]')!.focus())
  expect(shell.dataset.writing).toBe('true')
  await act(async () => document.querySelector<HTMLElement>('.note-title')!.focus())
  expect(shell.dataset.writing).toBeUndefined()
  // The arrow leaves the note in one tap, even mid-edit.
  await act(async () => body.focus())
  await click('Back')
  expect(document.querySelector('.tiptap')).toBeNull()
  expect(shell.dataset.writing).toBeUndefined()
})

describe('calendar', () => {
  const trigger = () => document.querySelector<HTMLElement>('.calendar-view-trigger')!
  const view = () => trigger().getAttribute('aria-label')!.split('calendar view: ')[1]
  const sheet = () => document.querySelector('[role="dialog"].mobile-sheet')
  const stored = ['stash-calendar-view-mobile', 'stash-calendar-span-mobile', 'stash-calendar-date']
  beforeEach(() => stored.forEach((key) => localStorage.removeItem(key)))
  afterEach(() => stored.forEach((key) => localStorage.removeItem(key)))

  it('chooses a calendar view from a popup and remembers the choice', async () => {
    await openList('Calendar')
    expect(view()).toBe('Day')
    await act(async () => trigger().click())
    expect(document.querySelector('.mobile-popup')?.getAttribute('aria-label')).toBe('Calendar view')
    expect(sheet()).toBeNull()
    for (const name of ['Day', '3 Days', 'Week', 'Month', 'Year', 'Agenda'])
      expect(find(name), name).toBeTruthy()
    await click('Week')
    expect(document.querySelector('.mobile-popup')).toBeNull()
    expect(view()).toBe('Week')
    expect(document.querySelectorAll('.calendar-day-headings > div').length).toBe(7)
    expect(localStorage.getItem('stash-calendar-view-mobile')).toBe('week')

    await act(async () => trigger().click())
    await click('More days')
    await click('4 Days')
    expect(view()).toBe('4 Days')
    expect(document.querySelectorAll('.calendar-day-headings > div').length).toBe(4)
    // The desktop view setting is left alone.
    expect(localStorage.getItem('stash-calendar-view')).not.toBe('days')
  })

  it('keeps a month day open under a task and uses Back to return to the month', async () => {
    const date = addDays(today(), 3)
    const title = 'Check a booking from Month'
    localStorage.setItem('stash-calendar-date', date)
    localStorage.setItem('stash-calendar-view-mobile', 'month')
    await openList('Calendar')
    const rows = () => document.querySelectorAll('.mobile-month .calendar-board-week')
    const list = () => document.querySelector('.mobile-month-list')
    expect(rows().length).toBeGreaterThan(1)
    await click(`Show ${date}`)
    expect(rows()).toHaveLength(1)
    expect(document.querySelector('.is-picked')?.getAttribute('data-calendar-day')).toBe(date)
    await addTask(title)
    expect(effectiveDueDate(storedTask(title))).toBe(date)
    const task = [...list()!.querySelectorAll<HTMLButtonElement>('.mobile-month-open')].find(
      (button) => button.textContent?.includes(title),
    )!
    await act(async () => task.click())
    expect(document.querySelector('.mobile-task-page')).toBeTruthy()
    await androidBack()
    expect(list()?.textContent).toContain(title)
    await act(async () => trigger().click())
    await androidBack()
    expect(list()).toBeTruthy()
    expect(document.querySelector('.mobile-popup')).toBeNull()
    await androidBack()
    expect(list()).toBeNull()
    expect(rows().length).toBeGreaterThan(1)
    expect(view()).toBe('Month')
  })

  it('opens a day from the year and week headings', async () => {
    await openList('Calendar')
    await act(async () => trigger().click())
    await click('Year')
    await act(async () => document.querySelector<HTMLElement>('.calendar-year-days button')!.click())
    expect(view()).toBe('Day')
    await act(async () => trigger().click())
    await click('Week')
    const heading = document.querySelectorAll<HTMLButtonElement>('.calendar-day-headings button')[2]!
    expect(heading.disabled).toBe(false)
    await act(async () => heading.click())
    expect(view()).toBe('Day')
    expect(document.querySelectorAll('.calendar-day-headings > div').length).toBe(1)
  })

  it('names the period in the title, picks days from the week strip and goes to a date', async () => {
    await openList('Calendar')
    const month = new Date(`${today()}T12:00`).toLocaleString('en-US', { month: 'long' })
    expect(heading()).toBe(month)
    const days = () => [...document.querySelectorAll<HTMLElement>('.mobile-calendar-week button')]
    const picked = () => days().findIndex((day) => day.getAttribute('aria-pressed') === 'true')
    expect(days()).toHaveLength(7)
    expect(days()[picked()]!.classList).toContain('is-today')
    const other = picked() === 3 ? 4 : 3
    await act(async () => days()[other]!.click())
    expect(picked()).toBe(other)
    await click('Go to today')
    expect(days()[picked()]!.classList).toContain('is-today')

    await click('Calendar actions')
    await click('Go to a date…')
    expect(document.querySelector('.mobile-popup')?.getAttribute('aria-label')).toBe('Go to a date')
    await androidBack()
    expect(document.querySelector('.mobile-popup')).toBeNull()
    await click('Calendar actions')
    await click('Arrange tasks')
    expect(sheet()).toBeNull()
    expect(document.querySelector('.calendar-workspace')?.classList).toContain('has-arrange')
    await androidBack()
    expect(document.querySelector('.calendar-arrange')).toBeNull()
    expect(view()).toBe('Day')

    await act(async () => trigger().click())
    await click('Week')
    expect(document.querySelector('.mobile-calendar-week')).toBeNull()
    expect(heading()).toMatch(/^\w+ \d+ – (\w+ )?\d+$/)
  })

  describe('touch gestures', () => {
    const pointer = (type: string, init: MouseEventInit & { pointerType?: string }) => {
      const event = new MouseEvent(type, { bubbles: true, cancelable: true, button: 0, ...init })
      Object.defineProperty(event, 'pointerType', { value: init.pointerType ?? 'touch' })
      Object.defineProperty(event, 'pointerId', { value: 1 })
      return event
    }
    const wait = (ms: number) => act(async () => void (await new Promise((r) => setTimeout(r, ms))))
    // jsdom has no layout: day columns are 100px wide and start at the top of the page.
    const layout = () =>
      vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockImplementation(function (
        this: HTMLElement,
      ) {
        const first = this.parentElement?.querySelectorAll(
          ':scope > .calendar-day-column, :scope > .calendar-all-day-cell',
        )
        if (this.matches('.calendar-day-column, .calendar-all-day-cell') && first) {
          const index = [...first].indexOf(this)
          return { top: 0, bottom: 2000, left: index * 100, right: index * 100 + 100, width: 100, height: 2000 } as DOMRect
        }
        return { top: 0, bottom: 48, left: 0, right: 100, width: 100, height: 48 } as DOMRect
      })
    const chooseView = async (name: string) => {
      await act(async () => trigger().click())
      await click(name)
    }
    const slot = () => document.querySelector<HTMLElement>('.calendar-slot')!
    const today10 = () => {
      const at = new Date()
      at.setHours(10, 0, 0, 0)
      return at.getTime()
    }

    it('creates a range by holding an empty slot and dragging, and a swipe still scrolls', async () => {
      await openList('Calendar')
      layout()
      // Moving before the hold ends is a scroll: no gesture, no draft.
      await act(async () => {
        slot().dispatchEvent(pointer('pointerdown', { clientX: 50, clientY: 100 }))
        window.dispatchEvent(pointer('pointermove', { clientX: 50, clientY: 140 }))
      })
      await wait(450)
      await act(async () => {
        window.dispatchEvent(pointer('pointerup', { clientX: 50, clientY: 140 }))
      })
      expect(document.querySelector('[role="dialog"].mobile-sheet')).toBeNull()
      expect(document.querySelector('.calendar-ghost')).toBeNull()

      await act(async () => {
        slot().dispatchEvent(pointer('pointerdown', { clientX: 50, clientY: 100 }))
      })
      await wait(450)
      await act(async () => {
        window.dispatchEvent(pointer('pointermove', { clientX: 50, clientY: 300 }))
      })
      expect(document.querySelector('.calendar-ghost')).toBeTruthy()
      await act(async () => {
        window.dispatchEvent(pointer('pointerup', { clientX: 50, clientY: 300 }))
      })
      const sheet = document.querySelector('[role="dialog"].mobile-sheet')!
      expect(sheet.textContent).toContain('New calendar task')
      expect(sheet.textContent).toContain('Start and end')
      await wait(100)
    })

    const seed = async () => {
      await openList('Calendar')
      await act(async () => {
        await projectStore.save({
          tasks: [
            {
              ...projectStore.getSnapshot().tasks[0]!,
              id: 'move-me',
              title: 'Move me',
              projectId: null,
              status: 'todo',
              deletedAt: null,
              schedule: {
                kind: 'point',
                start: today10(),
                timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone,
              },
            },
          ],
        })
      })
      await chooseView('Week')
    }

    it('resizes an armed block from its handle with no hold', async () => {
      await seed()
      layout()
      const block = () =>
        document.querySelector<HTMLElement>('.calendar-item[data-task-id="move-me"]')!
      await act(async () => {
        block().dispatchEvent(pointer('pointerdown', { clientX: 50, clientY: 20 }))
      })
      await wait(450)
      await act(async () => {
        window.dispatchEvent(pointer('pointerup', { clientX: 50, clientY: 20 }))
      })
      expect(block().classList.contains('is-armed')).toBe(true)
      const handle = block().querySelector<HTMLElement>('.calendar-resize.is-end')!
      await act(async () => {
        handle.dispatchEvent(pointer('pointerdown', { clientX: 50, clientY: 40 }))
      })
      await act(async () => {
        window.dispatchEvent(pointer('pointermove', { clientX: 50, clientY: 400 }))
      })
      await act(async () => {
        window.dispatchEvent(pointer('pointerup', { clientX: 50, clientY: 400 }))
      })
      await vi.waitFor(() => expect(storedTask('Move me').schedule?.kind).toBe('range'))
      await wait(100)
    })

    it('moves a block to another day by holding it, and arms it for resizing when released in place', async () => {
      await seed()
      layout()
      const block = () => document.querySelector<HTMLElement>('.calendar-item[data-task-id="move-me"]')!
      const columnOf = (el: Element) => [...el.parentElement!.parentElement!.querySelectorAll('.calendar-day-column')].indexOf(el.parentElement!)
      const from = columnOf(block())
      const start = storedTask('Move me').schedule

      // Held and released in place: armed, with resize handles, and nothing moves.
      await act(async () => {
        block().dispatchEvent(pointer('pointerdown', { clientX: from * 100 + 50, clientY: 20 }))
      })
      await wait(450)
      expect(block().classList.contains('is-dragging')).toBe(true)
      await act(async () => {
        window.dispatchEvent(pointer('pointerup', { clientX: from * 100 + 50, clientY: 20 }))
      })
      expect(block().classList.contains('is-armed')).toBe(true)
      expect(storedTask('Move me').schedule).toEqual(start)

      // Held and dragged one column over: the day changes, the time stays.
      const next = from === 6 ? from - 1 : from + 1
      await act(async () => {
        block().dispatchEvent(pointer('pointerdown', { clientX: from * 100 + 50, clientY: 20 }))
      })
      await wait(450)
      await act(async () => {
        window.dispatchEvent(pointer('pointermove', { clientX: next * 100 + 50, clientY: 20 }))
      })
      await act(async () => {
        window.dispatchEvent(pointer('pointerup', { clientX: next * 100 + 50, clientY: 20 }))
      })
      await vi.waitFor(() => {
        const moved = storedTask('Move me').schedule as { start: number }
        expect(Math.round(Math.abs(moved.start - (start as { start: number }).start) / 86_400_000)).toBe(1)
      })
      await wait(100)
    })
  })

  it('adds a calendar task from a sheet that Android back closes', async () => {
    await openList('Calendar')
    await act(async () =>
      document.querySelector<HTMLElement>('button[aria-label^="Add all-day task on"]')!.click(),
    )
    expect(sheet()?.textContent).toContain('New calendar task')
    await androidBack()
    expect(sheet()).toBeNull()
    expect(document.querySelector('.calendar-view-trigger')).toBeTruthy()

    await act(async () =>
      document.querySelector<HTMLElement>('button[aria-label^="Add all-day task on"]')!.click(),
    )
    await setText(document.querySelector<HTMLInputElement>('input[aria-label="Calendar task title"]')!, 'Sheet task')
    await setText(sheet()!.querySelector<HTMLTextAreaElement>('.mobile-draft-description')!, 'Meet at gate 4')
    await act(async () => sheet()!.querySelector<HTMLFormElement>('form')!.requestSubmit())
    await vi.waitFor(() => expect(storedTask('Sheet task').schedule?.kind).toBe('allDay'))
    expect(storedTask('Sheet task').description).toBe('Meet at gate 4')
    expect(sheet()).toBeNull()
  })
})
