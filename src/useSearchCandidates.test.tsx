// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import type { Note } from './model'
import type { QueryTerm } from './search/query'
import { useSearchCandidates } from './useSearchCandidates'

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
beforeEach(() => vi.useFakeTimers())
afterEach(() => vi.useRealTimers())

const notes: Note[] = []
const terms = (text: string): QueryTerm[] => (text ? [{ field: 'any', text }] : [])

it('waits for a pause, reads nothing until the index answers, and keeps the last answer meanwhile', async () => {
  const host = document.createElement('div'),
    root = createRoot(host)
  document.body.append(host)
  const answers = new Map<string, Set<string> | null>([
    ['budget', new Set(['a'])],
    ['budgets', new Set(['a', 'b'])],
    ['ab', null],
  ])
  const lookup = vi.fn(async (query: QueryTerm[]) => answers.get(query[0].text) ?? null)
  function Harness({ open, text }: { open: boolean; text: string }) {
    const { scope, pending } = useSearchCandidates(open, terms(text), notes, lookup)
    return <output>{JSON.stringify({ scope: scope && [...scope], pending })}</output>
  }
  const show = async (open: boolean, text: string) => {
    await act(async () => root.render(<Harness open={open} text={text} />))
    return () => JSON.parse(host.textContent!)
  }
  const wait = (ms: number) => act(async () => void (await vi.advanceTimersByTimeAsync(ms)))
  let read = await show(true, 'budget')
  expect(read()).toEqual({ scope: [], pending: true })
  await wait(50)
  expect(lookup).not.toHaveBeenCalled()
  await wait(100)
  expect(lookup).toHaveBeenCalledTimes(1)
  expect(read()).toEqual({ scope: ['a'], pending: false })
  read = await show(true, 'budgets')
  expect(read()).toEqual({ scope: ['a'], pending: true })
  await wait(200)
  expect(read()).toEqual({ scope: ['a', 'b'], pending: false })
  read = await show(true, 'ab')
  await wait(200)
  expect(read()).toEqual({ scope: null, pending: false })
  read = await show(true, '')
  expect(read()).toEqual({ scope: null, pending: false })
  read = await show(false, 'budget')
  expect(read()).toEqual({ scope: null, pending: false })
  await act(async () => root.unmount())
})
