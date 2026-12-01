// @vitest-environment jsdom
import { describe, expect, it } from 'vitest'
import type { Note } from './model'
import type { Project, Task } from './projects/model'
import {
  quickOpenNotes,
  quickOpenResults,
  quickResults,
  quickTitleParts,
  searchContent,
  searchDocument,
  searchSegments,
  matchSnippet,
  resolveMatch,
} from './search'
import { normalizeRecentNotes } from './workspace'
import { documentMatches } from './editor/searchText'
import { parseMarkdown } from './editor/markdown'

export const note = (id: string, title: string, text: string, updated = 1): Note => ({
  id,
  title,
  text,
  updated,
  notebookIds: [],
  quickAccess: false,
  tags: [],
  pinned: false,
  trashed: false,
  content: {
    type: 'doc',
    content: [{ type: 'paragraph', content: text ? [{ type: 'text', text }] : [] }],
  },
})
it('ranks titles by exact/prefix/contained/fuzzy matches and uses recent opens for equal matches', () => {
  const notes = [
    note('fuzzy', 'Meeting', 'no body match'),
    note('contains', 'A mtg note', ''),
    note('prefix', 'mtg agenda', ''),
    note('exact', 'MTG', ''),
    note('body', 'Elsewhere', 'mtg'),
    { ...note('trash', 'mtg', ''), trashed: true },
  ]
  expect(quickOpenNotes(notes, ' mtg ', []).map((note) => note.id)).toEqual([
    'exact',
    'prefix',
    'contains',
    'fuzzy',
  ])
  const equal = [note('a', 'Meeting', ''), note('b', 'Meeting', '', 20)]
  expect(quickOpenNotes(equal, 'Meeting', ['a']).map((note) => note.id)).toEqual(['a', 'b'])
  expect(
    quickOpenNotes(notes, '', ['body', 'trash', 'missing', 'exact']).map((note) => note.id),
  ).toEqual(['body', 'exact'])
})
it.each([
  ['MTG', 'mtg', ['MTG']],
  ['Meeting agenda', 'meet', ['Meet']],
  ['A Meeting note', 'meeting', ['Meeting']],
  ['Meeting', 'mtg', ['M', 't', 'g']],
  ['Banana', 'bnn', ['B', 'n', 'n']],
  ['📘 Meeting', '📘mtg', ['📘', 'M', 't', 'g']],
  ['Cafe\u0301 notes', 'e', ['e\u0301']],
  ['👩‍💻 project', '👩', ['👩‍💻']],
  ['İdea', 'd', ['d']],
  ['İdea', 'i', ['İ']],
])(
  'highlights matching characters in %s for %s without changing the title',
  (title, query, highlighted) => {
    const result = quickOpenResults([note('a', title, '')], query, [])[0]
    const parts = quickTitleParts(title, result.ranges)
    expect(parts.filter((part) => part.matched).map((part) => part.text)).toEqual(highlighted)
    expect(parts.map((part) => part.text).join('')).toBe(title)
  },
)
it('leaves recent titles unhighlighted and uses the displayed untitled fallback', () => {
  const notes = [note('a', 'Meeting', ''), note('b', '', '')]
  expect(quickOpenResults(notes, '  ', ['b', 'a'])).toEqual([
    { note: notes[1], ranges: [] },
    { note: notes[0], ranges: [] },
  ])
  const result = quickOpenResults(notes, 'unt', [])[0]
  expect(result.note.id).toBe('b')
  expect(quickTitleParts('Untitled note', result.ranges)[0]).toEqual({ text: 'Unt', matched: true })
})
it('groups body-only literal matches in document order and highlights repeated targets', () => {
  const notes = [
    note('a', 'fix in title', 'nothing'),
    note('b', 'Other', 'fix the FIX. fix again', 3),
    { ...note('c', 'Deleted', 'fix', 9), trashed: true },
  ]
  const results = searchContent(
    notes.map((note) => ({ note, doc: searchDocument(note) })),
    ' FIX ',
    notes,
  )
  expect(results.map((group) => group.note.id)).toEqual(['b'])
  expect(results[0].matches.map((match) => match.offset)).toEqual([0, 8, 13])
  const parts = matchSnippet(results[0].matches[1], 'fix')
  expect(parts.filter((part) => part.highlighted)).toHaveLength(3)
  expect(parts.filter((part) => part.target).map((part) => part.text)).toEqual(['FIX'])
  expect(
    searchContent(
      notes.map((note) => ({ note, doc: searchDocument(note) })),
      '.',
      notes,
    )[0].matches,
  ).toHaveLength(1)
  expect(searchContent([], ' ', notes)).toEqual([])
})
it('maps formatted, table, code, hard-break, and collapsed content without creating editors', () => {
  const target = note('a', 'Title', '')
  target.content = {
    type: 'doc',
    content: [
      {
        type: 'paragraph',
        content: [
          { type: 'text', text: 'f' },
          { type: 'text', text: 'ix', marks: [{ type: 'bold' }] },
          { type: 'hardBreak' },
          { type: 'text', text: 'fix' },
        ],
      },
      {
        type: 'table',
        content: [
          {
            type: 'tableRow',
            content: [
              {
                type: 'tableCell',
                content: [{ type: 'paragraph', content: [{ type: 'text', text: 'fix' }] }],
              },
            ],
          },
        ],
      },
      { type: 'codeBlock', content: [{ type: 'text', text: 'fix()' }] },
      {
        type: 'collapsible',
        attrs: { collapsed: true },
        content: [
          { type: 'collapsibleHeader', content: [{ type: 'paragraph' }] },
          {
            type: 'collapsibleBody',
            content: [{ type: 'paragraph', content: [{ type: 'text', text: 'fix' }] }],
          },
        ],
      },
    ],
  }
  const doc = searchDocument(target),
    before = doc.toJSON()
  const matches = documentMatches(doc, 'fix')
  expect(matches).toHaveLength(5)
  for (const match of matches) expect(doc.textBetween(match.from, match.to)).toBe('fix')
  expect(documentMatches(doc, 'fixfix')).toEqual([])
  expect(doc.toJSON()).toEqual(before)
})
it('searches displayed Markdown text, including preserved visible source, but not hidden URLs or markup', () => {
  const markdown =
    '# Visible heading\n\n**fix** and [fix](https://hidden.example/fix)\n\n```ts\nfix()\n```\n\n<div>visible source fix</div>\n'
  const target = {
    ...note('md', 'File', markdown),
    source: { rootId: 'root', relativePath: 'file.md', fingerprint: '1', markdown },
    content: parseMarkdown(markdown),
  }
  const doc = searchDocument(target)
  expect(documentMatches(doc, 'hidden.example')).toEqual([])
  expect(documentMatches(doc, '**')).toEqual([])
  const matches = documentMatches(doc, 'fix')
  expect(matches).toHaveLength(4)
  expect(matches.at(-1)?.atom).toBe(true)
})
it('revalidates exact occurrence navigation instead of selecting another repeated match', () => {
  const original = note('a', 'fix title', 'fix one fix two')
  const doc = searchDocument(original),
    match = documentMatches(doc, 'fix')[1]
  const request = { noteId: 'a', query: 'fix', doc, match }
  expect(resolveMatch(doc, request, [original])?.offset).toBe(8)
  const changed = note('a', original.title, 'fix different')
  expect(resolveMatch(searchDocument(changed), request, [changed])).toBeUndefined()
  expect(resolveMatch(doc, request, [{ ...original, trashed: true }])).toBeUndefined()
  const shifted = {
    ...original,
    content: {
      type: 'doc',
      content: [
        { type: 'paragraph', content: [{ type: 'text', text: 'new paragraph' }] },
        ...original.content.content!,
      ],
    },
  }
  expect(resolveMatch(searchDocument(shifted), request, [shifted])?.from).toBeGreaterThan(
    match.from,
  )
})
it('normalizes and bounds recent history without using edited timestamps', () => {
  const notes = Array.from({ length: 60 }, (_, i) => note(String(i), String(i), ''))
  expect(normalizeRecentNotes(undefined)).toEqual([])
  expect(normalizeRecentNotes(['1', '1', null, 'missing', '2'], notes)).toEqual(['1', '2'])
  expect(
    normalizeRecentNotes(
      notes.map((note) => note.id),
      notes,
    ),
  ).toHaveLength(50)
  expect(
    normalizeRecentNotes(
      ['1', '2'],
      notes.map((note) => ({ ...note, trashed: note.id === '1' })),
    ),
  ).toEqual(['2'])
})

it('invalidates only displayed reference labels and keeps precise atom positions', () => {
  const target = note('reference', 'Reference', '')
  target.content = {
    type: 'doc',
    content: [
      {
        type: 'paragraph',
        content: [
          { type: 'text', text: 'before ' },
          { type: 'noteReference', attrs: { noteId: 'linked', fallbackTitle: 'Fallback' } },
          { type: 'text', text: ' after' },
        ],
      },
    ],
  }
  const doc = searchDocument(target),
    plain = searchDocument(note('plain', 'Plain', 'ordinary text'))
  const titles = new Map([['linked', 'Visible label'], ['unrelated', 'One']])
  const segments = searchSegments(doc, titles),
    ordinary = searchSegments(plain, titles)
  const unrelated = new Map([['linked', 'Visible label'], ['unrelated', 'Renamed']])
  expect(searchSegments(doc, unrelated)).toBe(segments)
  expect(searchSegments(plain, unrelated)).toBe(ordinary)
  const renamed = new Map([['linked', 'Changed label']])
  const changed = searchSegments(doc, renamed)
  expect(changed).not.toBe(segments)
  expect(changed.find((segment) => segment.atom)?.text).toBe('Changed label')
  expect(searchSegments(plain, renamed)).toBe(ordinary)
  expect(
    searchContent([{ note: target, doc }], 'changed', [note('linked', 'Changed label', '')])[0]
      .matches[0],
  ).toMatchObject({ from: 8, to: 9, offset: 0, atom: true })
  expect(searchSegments(doc, new Map()).find((segment) => segment.atom)?.text).toBe('Fallback')
})

describe('quickResults', () => {
  const note = (id: string, title: string) => ({ id, title, trashed: false, updated: 1 }) as Note
  const project = (id: string, name: string, extra: Partial<Project> = {}) =>
    ({ id, name, description: '', deletedAt: null, completedAt: null, ...extra }) as Project
  const task = (id: string, title: string, extra: Partial<Task> = {}) =>
    ({ id, title, description: '', deletedAt: null, completedAt: null, ...extra }) as Task
  const ids = (query: string, projects: Project[], tasks: Task[], notes: Note[] = []) =>
    quickResults(notes, projects, tasks, query, []).map((result) =>
      result.kind === 'note'
        ? result.note.id
        : result.kind === 'project'
          ? result.project.id
          : result.task.id,
    )

  it('ranks notes, projects and tasks together by match quality', () => {
    expect(
      ids('launch', [project('p', 'Launch')], [task('t', 'Plan launch')], [note('n', 'launch notes')]),
    ).toEqual(['p', 'n', 't'])
  })
  it('finds descriptions last, without highlighting', () => {
    const results = quickResults(
      [],
      [],
      [task('body', 'Other', { description: 'about budget' }), task('title', 'Budget')],
      'budget',
      [],
    )
    expect(results.map((r) => r.kind === 'task' && r.task.id)).toEqual(['title', 'body'])
    expect(results[1].ranges).toEqual([])
  })
  it('puts finished work after open work and excludes deleted work', () => {
    expect(
      ids(
        'x',
        [project('gone', 'x', { deletedAt: 1 })],
        [task('done', 'x', { completedAt: 1 }), task('open', 'x'), task('deleted', 'x', { deletedAt: 1 })],
      ),
    ).toEqual(['open', 'done'])
  })
  it('shows only recent notes with no query', () => {
    const results = quickResults([note('n', 'Note')], [project('p', 'P')], [task('t', 'T')], '', ['n'])
    expect(results.map((r) => r.kind)).toEqual(['note'])
  })
})

describe('qualifiers in quick results', () => {
  const full = (id: string, title: string, extra: Partial<Note> = {}): Note => ({
    ...note(id, title, ''),
    ...extra,
  })
  const ids = (query: string, notes: Note[], projects: Project[] = []) =>
    quickResults(notes, projects, [], query, [], [
      { id: 'w', name: 'Work', color: 'blue', icon: 'notebook' },
    ]).map((result) => (result.kind === 'note' ? result.note.id : result.kind))

  it('filters titles by notebook, tag and status and lists them with no title word', () => {
    const notes = [
      full('a', 'Roadmap', { notebookIds: ['w'], tags: ['q4'], status: 'active', updated: 2 }),
      full('b', 'Roadmap draft', { tags: ['q4'], updated: 1 }),
    ]
    expect(ids('roadmap', notes)).toEqual(['a', 'b'])
    expect(ids('roadmap tag:q4 status:active', notes)).toEqual(['a'])
    expect(ids('book:work', notes)).toEqual(['a'])
    expect(ids('tag:q4', notes)).toEqual(['a', 'b'])
    expect(ids('roadmap -draft', notes)).toEqual(['a'])
  })
  it('needs every title word and merges their highlights', () => {
    const results = quickOpenResults([full('a', 'Weekly planning')], 'plan week', [])
    expect(results).toHaveLength(1)
    expect(results[0].ranges).toEqual([
      { from: 0, to: 4 },
      { from: 7, to: 11 },
    ])
    expect(quickOpenResults([full('a', 'Weekly planning')], 'plan month', [])).toEqual([])
  })
  it('leaves projects and tasks out when a note-only qualifier is used', () => {
    const project = { id: 'p', name: 'Roadmap', description: '', deletedAt: null, completedAt: null } as Project
    expect(ids('roadmap', [], [project])).toEqual(['project'])
    expect(ids('roadmap tag:q4', [], [project])).toEqual([])
    expect(ids('roadmap -road', [], [project])).toEqual([])
  })
})
