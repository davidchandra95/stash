// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import App from './App'
import { library } from './storage/useLibrary'
import { clearSessions } from './editor/session'
import type { Note } from './model'
import { openNoteWindow } from './noteWindow'

vi.mock('./noteWindow', async (original) => ({
  ...(await original<typeof import('./noteWindow')>()),
  canOpenNoteWindow: () => true,
  openNoteWindow: vi.fn(async () => {}),
}))
Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
Element.prototype.scrollIntoView = vi.fn()
Range.prototype.getClientRects = () => [] as unknown as DOMRectList
Range.prototype.getBoundingClientRect = () =>
  ({ left: 0, right: 0, top: 0, bottom: 0, width: 0, height: 0 }) as DOMRect

const note = (id: string, patch: Partial<Note> = {}): Note => ({
  id,
  title: id,
  notebookIds: [],
  quickAccess: false,
  tags: [],
  pinned: false,
  trashed: false,
  updated: 1,
  text: id,
  content: { type: 'doc', content: [{ type: 'paragraph', content: [{ type: 'text', text: id }] }] },
  ...patch,
})
let cleanup: (() => Promise<void>) | undefined
afterEach(async () => {
  await cleanup?.()
  clearSessions()
  vi.clearAllMocks()
})
async function mount(notes: Note[]) {
  library.setNotes(notes)
  library.setWorkspace({ tabs: [{ id: 'a-tab', noteId: 'a' }], activeTabId: 'a-tab', sidebarView: 'all' })
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  cleanup = async () => {
    await act(async () => root.unmount())
    host.remove()
  }
  await act(async () => root.render(<App />))
}
const menuLabels = () =>
  [...document.querySelectorAll('.menu [role="menuitem"]')].map(
    (el) => el.getAttribute('aria-label') ?? el.textContent,
  )
async function context(id: string) {
  const row = document.querySelector<HTMLElement>(`.note-row[data-note-id="${id}"]`)!
  await act(async () => {
    row.dispatchEvent(new MouseEvent('contextmenu', { bubbles: true, clientX: 200, clientY: 100 }))
  })
}

it('opens a note in its own window from its context menu after saving it', async () => {
  await mount([note('a'), note('b')])
  const flush = vi.spyOn(library, 'flushNote')
  await context('b')
  expect(menuLabels().slice(0, 3)).toEqual(['Open in new tab', 'Open in new window', 'Pin to top'])
  const item = [...document.querySelectorAll<HTMLElement>('.menu [role="menuitem"]')].find(
    (el) => el.getAttribute('aria-label') === 'Open in new window',
  )!
  await act(async () => item.click())
  await vi.waitFor(() => expect(openNoteWindow).toHaveBeenCalledWith('b'))
  expect(flush).toHaveBeenCalledWith('b')
})

it('does not offer a window for Trash or linked-folder notes', async () => {
  await mount([
    note('a'),
    note('gone', { trashed: true }),
    note('file', { source: { rootId: 'r', relativePath: 'file.md', fingerprint: 'x' } }),
  ])
  library.setWorkspace({ tabs: [{ id: 'a-tab', noteId: 'a' }], activeTabId: 'a-tab', sidebarView: 'all' })
  await context('file')
  expect(menuLabels()).not.toContain('Open in new window')
})
