import { expect, it, vi } from 'vitest'
import { LibraryStore, type SavedNote, type Transport } from './library'

const saved = (id: string, patch: Partial<SavedNote> = {}): SavedNote =>
  ({
    id,
    title: id,
    text: '',
    notebookIds: [],
    tags: [],
    pinned: false,
    trashed: false,
    quickAccess: false,
    updated: 1,
    revision: 1,
    documentVersion: 1,
    ...patch,
  }) as SavedNote
const empty = { type: 'doc', content: [{ type: 'paragraph' }] }
const terms = [{ field: 'any' as const, text: 'budget' }]

async function open(notes: SavedNote[], answer: unknown | Error, withCommand = true) {
  const command = vi.fn(async () => {
    if (answer instanceof Error) throw answer
    return answer
  })
  const store = new LibraryStore({
    open: async () => ({ notes, notebooks: [], appearance: {}, preferencesRevision: 1 }),
    load: async (id: string) => ({ ...notes.find((note) => note.id === id)!, content: empty }),
    ...(withCommand ? { command } : {}),
    saveNote: vi.fn(),
    savePreferences: vi.fn(),
    quit: vi.fn(),
  } as unknown as Transport)
  await store.open()
  return { store, command }
}

it('asks the index for the notes containing every term', async () => {
  const { store, command } = await open([saved('a'), saved('b')], { indexed: true, ids: ['a'] })
  expect([...(await store.searchCandidates(terms))!]).toEqual(['a'])
  expect(command).toHaveBeenCalledWith('search_note_ids', { input: { terms } })
})

it('always includes notes whose saved text may be out of date', async () => {
  const linked = saved('file', { source: { rootId: 'r', relativePath: 'f.md', fingerprint: 'x' } })
  const { store } = await open(
    [saved('hit'), saved('edited'), saved('plain'), linked],
    { indexed: true, ids: ['hit'] },
  )
  await store.load('edited')
  store.patchNote('edited', { content: empty })
  expect([...(await store.searchCandidates(terms))!].sort()).toEqual(['edited', 'file', 'hit'])
})

it('reports that every note must be read when the index cannot narrow the search', async () => {
  const { store } = await open([saved('a')], { indexed: false, ids: [] })
  expect(await store.searchCandidates(terms)).toBeNull()
  expect(await store.searchCandidates([])).toBeNull()
})

it('falls back to reading every note when the index fails, and says so', async () => {
  const warn = vi.spyOn(console, 'warn').mockImplementation(() => {})
  const { store } = await open([saved('a')], Error('database is locked'))
  expect(await store.searchCandidates(terms)).toBeNull()
  expect(warn).toHaveBeenCalled()
  warn.mockRestore()
})

it('has no index without a native library', async () => {
  const { store, command } = await open([saved('a')], { indexed: true, ids: ['a'] }, false)
  expect(await store.searchCandidates(terms)).toBeNull()
  expect(command).not.toHaveBeenCalled()
})
