import { useEffect, useMemo, useState } from 'react'
import type { Note } from './model'
import type { QueryTerm } from './search/query'

export type SearchCandidates = (terms: QueryTerm[]) => Promise<Set<string> | null>

const settleMs = 120
const none: ReadonlySet<string> = new Set()

/**
 * The notes the full-text index says can match `terms`, or null when every note must be read.
 * Asking the index waits for a pause in typing. Until the first answer arrives nothing is read,
 * so a search never starts with a full scan; a later answer replaces the previous one, which
 * stays in use meanwhile (results are always checked against the note itself).
 */
export function useSearchCandidates(
  open: boolean,
  terms: QueryTerm[],
  notes: Note[],
  lookup: SearchCandidates,
) {
  const key = JSON.stringify(terms)
  const asking = open && terms.length > 0
  const [answer, setAnswer] = useState<{ key: string; ids: Set<string> | null } | null>(null)
  useEffect(() => {
    if (!asking) {
      setAnswer(null)
      return
    }
    let cancelled = false
    const timer = setTimeout(() => {
      lookup(JSON.parse(key) as QueryTerm[]).then(
        (ids) => {
          if (!cancelled) setAnswer({ key, ids })
        },
        // The store reports an unusable index as null; anything else means read every note.
        () => {
          if (!cancelled) setAnswer({ key, ids: null })
        },
      )
    }, settleMs)
    return () => {
      cancelled = true
      clearTimeout(timer)
    }
    // Saves, renames and syncs change what the index holds.
  }, [asking, key, notes, lookup])
  return useMemo(
    () => ({
      scope: asking ? (answer ? answer.ids : none) : null,
      pending: asking && answer?.key !== key,
    }),
    [asking, answer, key],
  )
}
