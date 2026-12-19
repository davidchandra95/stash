import { describe, expect, it } from 'vitest'
import type { Notebook } from './model'
import { filterNotebooks } from './notebooks'

const book = (id: string, name: string, parentId?: string): Notebook => ({
  id,
  name,
  color: '#688b60',
  icon: 'notebook',
  ...(parentId ? { parentId } : {}),
})

const tree: Notebook[] = [
  book('personal', 'Personal'),
  book('to-read', 'To Read', 'personal'),
  book('recipes', 'Recipes', 'personal'),
  book('work', 'Work'),
  book('chain-gate', 'chain-gate', 'work'),
  book('job-prep', 'Job Prep', 'work'),
  book('blockchain', 'Blockchain'),
  book('solana', 'Solana', 'blockchain'),
]

describe('filterNotebooks', () => {
  it('returns the original list when the query is blank', () => {
    expect(filterNotebooks(tree, '')).toBe(tree)
    expect(filterNotebooks(tree, '   ')).toBe(tree)
  })

  it('keeps ancestor paths for matching sub-notebooks without unrelated siblings', () => {
    expect(filterNotebooks(tree, 'sol').map((b) => b.id)).toEqual(['blockchain', 'solana'])
    expect(filterNotebooks(tree, 'to read').map((b) => b.id)).toEqual(['personal', 'to-read'])
  })

  it('keeps descendants of directly matching parent notebooks', () => {
    expect(filterNotebooks(tree, 'WORK').map((b) => b.id)).toEqual([
      'work',
      'chain-gate',
      'job-prep',
    ])
  })

  it('returns an empty list when nothing matches', () => {
    expect(filterNotebooks(tree, 'nonexistent')).toEqual([])
  })
})
