// @vitest-environment jsdom
import { describe, expect, it, vi } from 'vitest'
import { LibraryStore, defaultAppearance, type LibraryChange, type SavedNote, type Transport } from './library'
import type { JSONContent } from '@tiptap/core'

const doc = (text: string): JSONContent => ({
  type: 'doc',
  content: [{ type: 'paragraph', content: [{ type: 'text', text }] }],
})
const saved = (id: string, text: string, revision = 1): SavedNote => ({
  id,
  title: id,
  content: doc(text),
  text,
  notebookIds: [],
  quickAccess: false,
  tags: [],
  pinned: false,
  trashed: false,
  status: null,
  updated: 1,
  revision,
  documentVersion: 1,
})

/** One database shared by several windows, with the real revision check. */
function backend(initial: SavedNote[]) {
  const notes = new Map(initial.map((n) => [n.id, structuredClone(n)]))
  const windows = new Map<string, LibraryStore>()
  const preferences = { revision: 0 }
  const announce = (change: LibraryChange) => {
    for (const [label, store] of windows)
      if (label !== change.origin) void store.applyChange(change)
  }
  const transportFor = (label: string) => {
    const t = {
      open: vi.fn(async () => ({
        notes: [...notes.values()].map(({ content: _, ...n }) => structuredClone(n)),
        notebooks: [],
        appearance: null,
        preferencesRevision: preferences.revision,
        path: 'test-library',
      })),
      load: vi.fn(async (id: string) => structuredClone(notes.get(id)!)),
      saveNote: vi.fn(async (input: Record<string, unknown>) => {
        const id = String(input.id)
        const current = notes.get(id)
        if ((current?.revision ?? 0) !== input.expectedRevision)
          throw 'REVISION_CONFLICT: This note was changed in another window or by a sync.'
        const next = {
          ...(current ?? saved(id, '')),
          title: String(input.title),
          text: String(input.text),
          content: (input.content as JSONContent | undefined) ?? current?.content,
          trashed: !!input.trashed,
          revision: (current?.revision ?? 0) + 1,
        } as SavedNote
        notes.set(id, next)
        announce({ kind: 'note', id, revision: next.revision, origin: label })
        return { revision: next.revision, updated: 2 }
      }),
      savePreferences: vi.fn(async (input: Record<string, unknown>) => {
        if (input.expectedRevision !== preferences.revision) throw 'conflict'
        preferences.revision++
        announce({
          kind: 'preferences',
          revision: preferences.revision,
          appearance: input.appearance as never,
          notebooks: input.notebooks as never,
          origin: label,
        })
        return { revision: preferences.revision, updated: 2 }
      }),
      command: vi.fn(async (name: string, args: Record<string, unknown>): Promise<never> => {
        if (name === 'resolve_file_conflict')
          return structuredClone(notes.get(String(args.id)) ?? null) as never
        if (name === 'clear_file_conflict' || name === 'preserve_file_conflict') return undefined as never
        throw Error(`unexpected command ${name}`)
      }),
      quit: vi.fn(async () => {}),
      cancelQuit: vi.fn(async () => {}),
      closeWindow: vi.fn(async () => {}),
    } satisfies Transport & Record<string, unknown>
    return t
  }
  const create = (label: string) => {
    const t = transportFor(label)
    const store = new LibraryStore(t as Transport)
    store.useImmediateSaves()
    windows.set(label, store)
    return { store, t }
  }
  const open = async (label: string) => {
    const window = create(label)
    await window.store.open()
    return window
  }
  return { notes, open, create, preferences }
}
const text = (store: LibraryStore, id: string) =>
  store.getSnapshot().notes.find((n) => n.id === id)?.text
const edit = (store: LibraryStore, id: string, value: string) =>
  store.patchNote(id, { content: doc(value), text: value, updated: 5 })
const settle = () => new Promise((resolve) => setTimeout(resolve, 0))

describe('a note open in two windows', () => {
  it('adopts the other window’s save and saves against the new revision', async () => {
    const db = backend([saved('a', 'one')])
    const main = await db.open('main')
    const win = await db.open('note-a')
    await main.store.load('a')
    await win.store.load('a')
    edit(win.store, 'a', 'two')
    await win.store.flush()
    await settle()
    expect(text(main.store, 'a')).toBe('two')
    expect(main.store.getSnapshot().conflicts).toEqual({})
    edit(main.store, 'a', 'three')
    await main.store.flush()
    expect(main.t.saveNote.mock.calls.at(-1)![0].expectedRevision).toBe(2)
    await settle()
    expect(text(win.store, 'a')).toBe('three')
    expect(db.notes.get('a')!.revision).toBe(3)
  })

  it('never reloads the note for its own save', async () => {
    const db = backend([saved('a', 'one')])
    const main = await db.open('main')
    await main.store.load('a')
    edit(main.store, 'a', 'two')
    await main.store.flush()
    await settle()
    expect(main.t.load).toHaveBeenCalledTimes(1)
  })

  it('keeps unsaved edits and raises a conflict when both windows edited', async () => {
    const db = backend([saved('a', 'one')])
    const main = await db.open('main')
    const win = await db.open('note-a')
    await main.store.load('a')
    await win.store.load('a')
    edit(win.store, 'a', 'from the window')
    // The main window has typed but not yet saved when the other save arrives.
    edit(main.store, 'a', 'from main')
    await win.store.flush()
    await settle()
    const conflict = main.store.getSnapshot().conflicts.a
    expect(conflict).toMatch(/^REVISION_CONFLICT:/)
    expect(text(main.store, 'a')).toBe('from main')
    // Neither side's text was written over the other.
    expect(db.notes.get('a')!.text).toBe('from the window')
    await main.store.flush().catch(() => {})
    expect(db.notes.get('a')!.text).toBe('from the window')
    expect(main.t.command).toHaveBeenCalledWith('preserve_file_conflict', expect.anything())
  })

  it('turns a refused stale save into a conflict instead of a save error', async () => {
    const db = backend([saved('a', 'one')])
    const main = await db.open('main')
    await main.store.load('a')
    // Another window saved and the announcement has not been handled yet.
    db.notes.set('a', { ...saved('a', 'other', 2) })
    edit(main.store, 'a', 'mine')
    await main.store.flush().catch(() => {})
    const state = main.store.getSnapshot()
    expect(state.conflicts.a).toMatch(/^REVISION_CONFLICT:/)
    expect(state.status).toBe('saved')
    expect(text(main.store, 'a')).toBe('mine')
    expect(db.notes.get('a')!.text).toBe('other')
  })

  it('blocks quitting while a note is in conflict', async () => {
    const db = backend([saved('a', 'one')])
    const main = await db.open('main')
    await main.store.load('a')
    db.notes.set('a', saved('a', 'other', 2))
    edit(main.store, 'a', 'mine')
    await main.store.flush().catch(() => {})
    await main.store.requestQuit()
    expect(main.t.quit).not.toHaveBeenCalled()
    expect(main.t.cancelQuit).toHaveBeenCalledTimes(1)
    expect(main.store.getSnapshot().quitFailed).toBe(true)
  })

  it('resolves with the latest version, my version, or a copy without overwriting silently', async () => {
    const make = async () => {
      const db = backend([saved('a', 'one')])
      const main = await db.open('main')
      await main.store.load('a')
      db.notes.set('a', saved('a', 'other', 2))
      edit(main.store, 'a', 'mine')
      await main.store.flush().catch(() => {})
      return { db, ...main }
    }
    const latest = await make()
    await latest.store.resolveConflict('a', 'disk')
    expect(text(latest.store, 'a')).toBe('other')
    expect(latest.store.getSnapshot().conflicts).toEqual({})
    expect(latest.db.notes.get('a')!.text).toBe('other')

    const mine = await make()
    await mine.store.resolveConflict('a', 'overwrite')
    expect(mine.db.notes.get('a')!.text).toBe('mine')
    expect(mine.db.notes.get('a')!.revision).toBe(3)
    expect(mine.store.getSnapshot().conflicts).toEqual({})

    const copy = await make()
    await copy.store.resolveConflict('a', 'copy')
    const copied = [...copy.db.notes.values()].find((n) => n.id !== 'a')!
    expect(copied.text).toBe('mine')
    expect(copy.db.notes.get('a')!.text).toBe('other')
    // A native note is saved as its document; only linked files are written as Markdown.
    for (const [input] of copy.t.saveNote.mock.calls) expect(input.markdown).toBeUndefined()
  })
})

describe('notes this window had not loaded or seen', () => {
  it('updates the list row of an unopened note without loading its body', async () => {
    const db = backend([saved('a', 'one'), saved('b', 'bee')])
    const main = await db.open('main')
    const win = await db.open('note-b')
    await win.store.load('b')
    edit(win.store, 'b', 'renamed text')
    win.store.patchNote('b', { title: 'New title' })
    await win.store.flush()
    await settle()
    const row = main.store.getSnapshot().notes.find((n) => n.id === 'b')!
    expect(row.title).toBe('New title')
    expect(row.text).toBe('renamed text')
    expect(main.store.getSnapshot().loaded.has('b')).toBe(false)
    // The row has no body yet; opening it reads the saved one.
    await main.store.load('b')
    expect(main.store.getSnapshot().notes.find((n) => n.id === 'b')!.content).toEqual(doc('renamed text'))
  })

  it('adds a note another window created', async () => {
    const db = backend([saved('a', 'one')])
    const main = await db.open('main')
    const win = await db.open('note-a')
    win.store.setNotes((old) => [{ ...saved('copy', 'copied'), content: doc('copied') }, ...old])
    await win.store.flush()
    await settle()
    expect(main.store.getSnapshot().notes.map((n) => n.id)).toContain('copy')
  })

  it('shows another window moving the note to Trash', async () => {
    const db = backend([saved('a', 'one')])
    const main = await db.open('main')
    const win = await db.open('note-a')
    await main.store.load('a')
    await win.store.load('a')
    win.store.patchNote('a', { trashed: true })
    await win.store.flush()
    await settle()
    expect(main.store.getSnapshot().notes.find((n) => n.id === 'a')!.trashed).toBe(true)
  })
})

describe('changes that do not name a note', () => {
  it('reloads the open notes after sync changed them', async () => {
    const db = backend([saved('a', 'one'), saved('b', 'bee')])
    const win = await db.open('note-a')
    await win.store.load('a')
    db.notes.set('a', saved('a', 'synced', 5))
    await win.store.applyChange({ kind: 'library', origin: 'main' })
    expect(text(win.store, 'a')).toBe('synced')
    edit(win.store, 'a', 'next')
    await win.store.flush()
    expect(win.t.saveNote.mock.calls.at(-1)![0].expectedRevision).toBe(5)
  })

  it('applies newer settings once and ignores older ones', async () => {
    const db = backend([saved('a', 'one')])
    const win = await db.open('note-a')
    const appearance = { ...defaultAppearance, colorMode: 'dark' as const }
    await win.store.applyChange({ kind: 'preferences', revision: 3, appearance, notebooks: [], origin: 'main' })
    expect(win.store.getSnapshot().appearance.colorMode).toBe('dark')
    await win.store.applyChange({
      kind: 'preferences',
      revision: 2,
      appearance: { ...appearance, colorMode: 'light' },
      notebooks: [],
      origin: 'main',
    })
    expect(win.store.getSnapshot().appearance.colorMode).toBe('dark')
  })

  it('a note window follows settings and never saves its own copy', async () => {
    const db = backend([saved('a', 'one')])
    const win = db.create('note-a')
    // As in the app: decided before the first open, which would otherwise save the defaults.
    win.store.followPreferences()
    await win.store.open()
    win.store.setAppearance({ ...defaultAppearance, colorMode: 'sepia' })
    win.store.setNotebooks([{ id: 'n', name: 'N', color: 'blue', icon: 'notebook', parentId: null }])
    await win.store.flush()
    expect(win.t.savePreferences).not.toHaveBeenCalled()
  })

  it('opens the library first when a change arrives before startup finished', async () => {
    const db = backend([saved('a', 'one')])
    const win = db.create('note-a')
    const appearance = { ...defaultAppearance, colorMode: 'dark' as const }
    await win.store.applyChange({ kind: 'preferences', revision: 1, appearance, notebooks: [], origin: 'main' })
    expect(win.store.getSnapshot().ready).toBe(true)
    expect(win.store.getSnapshot().appearance.colorMode).toBe('dark')
    expect(win.t.open).toHaveBeenCalledTimes(1)
  })
})

describe('quit and close', () => {
  it('stops its own quit when another window cancelled it during the flush', async () => {
    const db = backend([saved('a', 'one')])
    const main = await db.open('main')
    await main.store.load('a')
    edit(main.store, 'a', 'two')
    const quitting = main.store.requestQuit()
    main.store.quitCancelled()
    await quitting
    expect(main.t.quit).not.toHaveBeenCalled()
    expect(main.store.getSnapshot().quitting).toBe(false)
  })

  it('reports finished once everything is saved', async () => {
    const db = backend([saved('a', 'one')])
    const main = await db.open('main')
    await main.store.load('a')
    edit(main.store, 'a', 'two')
    await main.store.requestQuit()
    expect(db.notes.get('a')!.text).toBe('two')
    expect(main.t.quit).toHaveBeenCalledTimes(1)
    expect(main.t.cancelQuit).not.toHaveBeenCalled()
  })

  it('only the window that failed keeps the failed-quit prompt', async () => {
    const db = backend([saved('a', 'one')])
    const main = await db.open('main')
    main.store.quitCancelled()
    expect(main.store.getSnapshot().quitFailed).toBe(false)
  })

  it('closing a note window saves first, then closes', async () => {
    const db = backend([saved('a', 'one')])
    const win = await db.open('note-a')
    await win.store.load('a')
    edit(win.store, 'a', 'two')
    await win.store.closeWindow()
    expect(db.notes.get('a')!.text).toBe('two')
    expect(win.t.closeWindow).toHaveBeenCalledTimes(1)
  })

  it('a note window with a conflict stays open', async () => {
    const db = backend([saved('a', 'one')])
    const win = await db.open('note-a')
    await win.store.load('a')
    db.notes.set('a', saved('a', 'other', 2))
    edit(win.store, 'a', 'mine')
    const error = vi.spyOn(console, 'error').mockImplementation(() => {})
    await win.store.closeWindow()
    error.mockRestore()
    expect(win.t.closeWindow).not.toHaveBeenCalled()
  })

  it('refuses to hand a conflicted note to a new window', async () => {
    const db = backend([saved('a', 'one')])
    const main = await db.open('main')
    await main.store.load('a')
    db.notes.set('a', saved('a', 'other', 2))
    edit(main.store, 'a', 'mine')
    await main.store.flush().catch(() => {})
    await expect(main.store.flushNote('a')).rejects.toThrow(/conflicting changes/)
  })
})
