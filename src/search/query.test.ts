// @vitest-environment jsdom
import { describe, expect, it } from 'vitest'
import type { Notebook } from '../model'
import { TERM_SEPARATOR } from '../editor/searchText'
import { compileQuery, parseQuery, type QueryFields } from './query'

const note = (fields: Partial<QueryFields> = {}): QueryFields => ({
  title: 'Weekly plan',
  text: 'Ship the search qualifiers',
  tags: [],
  notebookIds: [],
  status: null,
  ...fields,
})
const book = (id: string, name: string, parentId: string | null = null): Notebook => ({
  id,
  name,
  color: 'blue',
  icon: 'notebook',
  parentId,
})
const compile = (query: string, notebooks: Notebook[] = []) =>
  compileQuery(parseQuery(query), notebooks)

describe('parseQuery', () => {
  it('splits words, phrases, exclusions and qualifiers', () => {
    expect(parseQuery('plan "ship it" -draft tag:#work -book:"Old Stuff" title:Weekly').clauses).toEqual([
      { kind: 'text', field: 'any', text: 'plan', negated: false },
      { kind: 'text', field: 'any', text: 'ship it', negated: false },
      { kind: 'text', field: 'any', text: 'draft', negated: true },
      { kind: 'tag', value: 'work', negated: false },
      { kind: 'book', value: 'Old Stuff', negated: true },
      { kind: 'text', field: 'title', text: 'Weekly', negated: false },
    ])
  })

  it('treats unknown qualifiers, lone dashes and URLs as text', () => {
    expect(parseQuery('12:30 https://x.dev/a - foo:bar').clauses.map((c) => c.kind === 'text' && c.text)).toEqual([
      '12:30',
      'https://x.dev/a',
      '-',
      'foo:bar',
    ])
  })

  it('ignores a qualifier that has no value yet and closes an open quote', () => {
    expect(parseQuery('tag: status:').clauses).toEqual([])
    expect(parseQuery('"open phrase').clauses).toEqual([
      { kind: 'text', field: 'any', text: 'open phrase', negated: false },
    ])
    expect(parseQuery('   ').clauses).toEqual([])
  })

  it('reads qualifier names without regard to case', () => {
    expect(parseQuery('TAG:Work').clauses).toEqual([{ kind: 'tag', value: 'Work', negated: false }])
  })
})

describe('compileQuery', () => {
  it('requires every word, in any order and in the title or text', () => {
    expect(compile('qualifiers weekly').matches(note())).toBe(true)
    expect(compile('qualifiers missing').matches(note())).toBe(false)
    expect(compile('"search qualifiers"').matches(note())).toBe(true)
    expect(compile('"qualifiers search"').matches(note())).toBe(false)
    expect(compile('').matches(note())).toBe(true)
  })

  it('limits words to the title or the body', () => {
    expect(compile('title:weekly').matches(note())).toBe(true)
    expect(compile('title:qualifiers').matches(note())).toBe(false)
    expect(compile('body:qualifiers').matches(note())).toBe(true)
    expect(compile('body:weekly').matches(note())).toBe(false)
  })

  it('excludes notes that contain an excluded word', () => {
    expect(compile('plan -qualifiers').matches(note())).toBe(false)
    expect(compile('plan -draft').matches(note())).toBe(true)
    expect(compile('-title:weekly').matches(note())).toBe(false)
  })

  it('filters by tag, ignoring case and a leading #', () => {
    const tagged = note({ tags: ['work', 'q4'] })
    expect(compile('tag:Work').matches(tagged)).toBe(true)
    expect(compile('tag:#q4 tag:work').matches(tagged)).toBe(true)
    expect(compile('tag:home').matches(tagged)).toBe(false)
    expect(compile('-tag:work').matches(tagged)).toBe(false)
    expect(compile('-tag:home').matches(tagged)).toBe(true)
  })

  it('filters by status, by prefix, and by none', () => {
    const hold = note({ status: 'onHold' })
    expect(compile('status:onHold').matches(hold)).toBe(true)
    expect(compile('status:on-hold').matches(hold)).toBe(true)
    expect(compile('status:on').matches(hold)).toBe(true)
    expect(compile('status:active').matches(hold)).toBe(false)
    expect(compile('status:none').matches(note())).toBe(true)
    expect(compile('status:none').matches(hold)).toBe(false)
    expect(compile('status:nonsense').matches(hold)).toBe(false)
    expect(compile('-status:completed').matches(hold)).toBe(true)
  })

  it('filters by notebook name, including notebooks inside it', () => {
    const books = [book('w', 'Work'), book('p', 'Projects', 'w'), book('h', 'Home')]
    expect(compile('book:work', books).matches(note({ notebookIds: ['w'] }))).toBe(true)
    expect(compile('book:work', books).matches(note({ notebookIds: ['p'] }))).toBe(true)
    expect(compile('book:work', books).matches(note({ notebookIds: ['h'] }))).toBe(false)
    expect(compile('book:work', books).matches(note())).toBe(false)
    expect(compile('book:nowhere', books).matches(note({ notebookIds: ['w'] }))).toBe(false)
    expect(compile('-book:work', books).matches(note({ notebookIds: ['h'] }))).toBe(true)
  })

  it('does not loop on notebooks that contain each other', () => {
    const loop = [book('a', 'A', 'b'), book('b', 'B', 'a')]
    expect(compile('book:a', loop).matches(note({ notebookIds: ['b'] }))).toBe(true)
  })

  it('reports words to mark in text, longest first, and what only notes can match', () => {
    const query = compile('plan title:weekly body:ship -draft tag:work')
    expect(query.highlightTerms).toEqual(['plan', 'ship'])
    expect(query.highlight).toBe(`plan${TERM_SEPARATOR}ship`)
    expect(query.titleTerms).toEqual(['plan', 'weekly'])
    expect(query.notesOnly).toBe(true)
    expect(compile('plan -draft').notesOnly).toBe(false)
    expect(compile('').empty).toBe(true)
  })

  it('keeps metadata matching independent of the words', () => {
    const query = compile('anything tag:work')
    expect(query.matchesMetadata(note({ tags: ['work'] }))).toBe(true)
    expect(query.matchesMetadata(note())).toBe(false)
  })

  it('leaves title words to the title matcher but still applies exclusions and body words', () => {
    const query = compile('plan body:ship -draft')
    expect(query.matchesBesidesTitleTerms(note())).toBe(true)
    expect(query.matchesBesidesTitleTerms(note({ text: 'Ship it, draft one' }))).toBe(false)
    expect(query.matchesBesidesTitleTerms(note({ text: 'Nothing here' }))).toBe(false)
  })

  it('rejects work whose title or description has an excluded word', () => {
    const query = compile('-draft')
    expect(query.rejectsText('Draft the memo', '')).toBe(true)
    expect(query.rejectsText('Memo', 'a draft')).toBe(true)
    expect(query.rejectsText('Memo', 'final')).toBe(false)
  })
})

describe('indexTerms', () => {
  it('lists the positive words with where they must appear', () => {
    expect(compile('plan "ship it" title:weekly body:ship -draft tag:work').indexTerms).toEqual([
      { field: 'any', text: 'plan' },
      { field: 'any', text: 'ship it' },
      { field: 'title', text: 'weekly' },
      { field: 'body', text: 'ship' },
    ])
    expect(compile('tag:work -draft').indexTerms).toEqual([])
  })
})
