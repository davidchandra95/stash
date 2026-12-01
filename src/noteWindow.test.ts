import { afterEach, expect, it, vi } from 'vitest'
import { noteWindowId, noteWindowTitle } from './noteWindow'
import { bindingFor, shortcutCommands } from './shortcuts'

afterEach(() => {
  delete (globalThis as { isTauri?: boolean }).isTauri
  vi.restoreAllMocks()
})

it('reads the note a window shows from its address, only inside the desktop app', () => {
  expect(noteWindowId('?note=abc-123')).toBeNull()
  Object.assign(globalThis, { isTauri: true })
  expect(noteWindowId('?note=abc-123')).toBe('abc-123')
  expect(noteWindowId('')).toBeNull()
  expect(noteWindowId('?note=')).toBeNull()
})

it('names a window after its note', () => {
  expect(noteWindowTitle('  Plan  ')).toBe('Plan')
  expect(noteWindowTitle('')).toBe('Untitled')
  expect(noteWindowTitle('x'.repeat(300))).toHaveLength(120)
})

it('has a shortcut for opening a note in a new window that no other command uses', () => {
  const command = shortcutCommands.find((c) => c.id === 'open-window')!
  expect(command).toMatchObject({ category: 'Notes', scope: 'app', defaultKey: 'Mod+Shift+o' })
  const owners = shortcutCommands.filter((c) => bindingFor(c.id) === 'Mod+Shift+o')
  expect(owners.map((c) => c.id)).toEqual(['open-window'])
})
