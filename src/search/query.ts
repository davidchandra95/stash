import { noteStatuses, type Note, type NoteStatus, type Notebook } from '../model'
import { TERM_SEPARATOR } from '../editor/searchText'

/**
 * Search syntax shared by the note list, the palette and mobile search:
 *
 *   word  "exact phrase"  -excluded  -"excluded phrase"
 *   title:word  body:word  book:Name  tag:name  status:active
 *
 * Clauses are ANDed. A qualifier we do not know, such as `12:30` or `https://x`, is
 * ordinary text, and a qualifier with no value yet (`tag:` while typing) is ignored.
 */
export type TextField = 'any' | 'title' | 'body'
export type QueryClause =
  | { kind: 'text'; field: TextField; text: string; negated: boolean }
  | { kind: 'book' | 'tag' | 'status'; value: string; negated: boolean }
export type ParsedQuery = { clauses: QueryClause[] }
export type QueryFields = Pick<Note, 'title' | 'text' | 'tags' | 'notebookIds'> & {
  status?: NoteStatus | null
}

const qualifierPattern = /([A-Za-z]+):/y
const textFields: Record<string, TextField> = { title: 'title', body: 'body' }
const metadataKinds = new Set(['book', 'tag', 'status'])

export function parseQuery(input: string): ParsedQuery {
  const clauses: QueryClause[] = []
  let i = 0
  while (i < input.length) {
    if (/\s/u.test(input[i])) {
      i++
      continue
    }
    // A lone "-" is text; "-word" excludes.
    const negated = input[i] === '-' && i + 1 < input.length && !/\s/u.test(input[i + 1])
    if (negated) i++
    let qualifier = ''
    qualifierPattern.lastIndex = i
    const named = qualifierPattern.exec(input)
    if (named) {
      const name = named[1].toLowerCase()
      if (metadataKinds.has(name) || name in textFields) {
        qualifier = name
        i = qualifierPattern.lastIndex
      }
    }
    let value: string
    if (input[i] === '"') {
      const close = input.indexOf('"', i + 1)
      value = close < 0 ? input.slice(i + 1) : input.slice(i + 1, close)
      i = close < 0 ? input.length : close + 1
    } else {
      const start = i
      while (i < input.length && !/\s/u.test(input[i])) i++
      value = input.slice(start, i)
    }
    value = value.trim()
    if (!value) continue
    if (metadataKinds.has(qualifier))
      clauses.push({
        kind: qualifier as 'book' | 'tag' | 'status',
        value: qualifier === 'tag' ? value.replace(/^#+/, '') : value,
        negated,
      })
    else
      clauses.push({
        kind: 'text',
        field: textFields[qualifier] ?? 'any',
        text: value,
        negated,
      })
  }
  return { clauses }
}

/** `null` is "no status"; `undefined` is a value that names no status. */
function resolveStatus(value: string): NoteStatus | null | undefined {
  const key = value.toLowerCase().replace(/[\s_-]/g, '')
  if (key === 'none') return null
  return key ? noteStatuses.find((status) => status.id.toLowerCase().startsWith(key))?.id : undefined
}

/** The named notebooks and everything inside them. */
function bookIds(name: string, notebooks: readonly Notebook[]): Set<string> {
  const wanted = name.toLowerCase()
  const ids = new Set<string>()
  const pending = notebooks.filter((book) => book.name.toLowerCase() === wanted).map((book) => book.id)
  while (pending.length) {
    const id = pending.pop()!
    if (ids.has(id)) continue
    ids.add(id)
    for (const book of notebooks) if (book.parentId === id) pending.push(book.id)
  }
  return ids
}

export type QueryTerm = { field: TextField; text: string }
export type CompiledQuery = {
  /** Nothing to apply; every note matches. */
  empty: boolean
  /** Some clause only notes can satisfy, so projects and tasks never match. */
  notesOnly: boolean
  /** Positive terms to fuzzy-match against titles. */
  titleTerms: string[]
  /** Positive terms to mark in note text, in the encoding the text matchers take. */
  highlight: string
  highlightTerms: string[]
  /** Positive words and phrases a note must contain, with where each must appear. */
  indexTerms: QueryTerm[]
  /** The whole query against a note's title, text, notebooks, tags and status. */
  matches(note: QueryFields): boolean
  /** Only book, tag and status clauses; stable while the user types words. */
  matchesMetadata(note: QueryFields): boolean
  /** Everything except the terms that fuzzy-match a title, for the title scope. */
  matchesBesidesTitleTerms(note: QueryFields): boolean
  /** An excluded word appears in a project's or task's title or description. */
  rejectsText(title: string, description: string): boolean
}

export function compileQuery(
  parsed: ParsedQuery,
  notebooks: readonly Notebook[] = [],
): CompiledQuery {
  const metadata: ((note: QueryFields) => boolean)[] = []
  type Text = { field: TextField; text: string; negated: boolean }
  const texts: Text[] = []
  for (const clause of parsed.clauses) {
    if (clause.kind === 'text') {
      texts.push({ ...clause, text: clause.text.toLowerCase() })
      continue
    }
    const value = clause.value.toLowerCase()
    let test: (note: QueryFields) => boolean
    if (clause.kind === 'tag') test = (note) => note.tags.some((tag) => tag.toLowerCase() === value)
    else if (clause.kind === 'book') {
      const ids = bookIds(value, notebooks)
      test = (note) => note.notebookIds.some((id) => ids.has(id))
    } else {
      const status = resolveStatus(value)
      test = (note) => status !== undefined && (note.status ?? null) === status
    }
    metadata.push(clause.negated ? (note) => !test(note) : test)
  }
  const inTitle = (note: QueryFields) => note.title.toLowerCase()
  const textMatches = (list: Text[], note: QueryFields) => {
    let title: string | undefined, body: string | undefined
    return list.every(({ field, text, negated }) => {
      let found: boolean
      if (field === 'title') found = (title ??= inTitle(note)).includes(text)
      else if (field === 'body') found = (body ??= note.text.toLowerCase()).includes(text)
      else
        found =
          (title ??= inTitle(note)).includes(text) || (body ??= note.text.toLowerCase()).includes(text)
      return found !== negated
    })
  }
  const positive = texts.filter((clause) => !clause.negated)
  const unique = (terms: string[]) => [...new Set(terms.map((term) => term.toLowerCase()))]
  const titleTerms = positive.filter((c) => c.field !== 'body').map((c) => c.text)
  const highlightTerms = unique(positive.filter((c) => c.field !== 'title').map((c) => c.text))
  const keep = (clause: Text) => clause.negated || clause.field === 'body'
  return {
    empty: parsed.clauses.length === 0,
    notesOnly:
      metadata.length > 0 || texts.some((clause) => clause.field === 'body'),
    titleTerms: unique(titleTerms),
    highlightTerms,
    highlight: highlightTerms.join(TERM_SEPARATOR),
    indexTerms: positive.map(({ field, text }) => ({ field, text })),
    matchesMetadata: (note) => metadata.every((test) => test(note)),
    matches: (note) => metadata.every((test) => test(note)) && textMatches(texts, note),
    matchesBesidesTitleTerms: (note) =>
      metadata.every((test) => test(note)) && textMatches(texts.filter(keep), note),
    rejectsText: (title, description) => {
      const head = title.toLowerCase(),
        tail = description.toLowerCase()
      return texts.some(
        ({ field, text, negated }) =>
          negated &&
          (field === 'title'
            ? head.includes(text)
            : field === 'body'
              ? tail.includes(text)
              : head.includes(text) || tail.includes(text)),
      )
    },
  }
}
