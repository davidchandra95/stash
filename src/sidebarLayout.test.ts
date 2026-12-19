import { describe, expect, it } from 'vitest'
import {
  moveSection,
  normalizeSidebarHidden,
  normalizeSidebarOrder,
  sectionVisible,
  setSidebarItemHidden,
  sidebarOrderVersion,
} from './sidebarLayout'

describe('sidebar layout', () => {
  it('keeps a custom saved order, dropping unknown and repeated sections and adding missing ones', () => {
    expect(normalizeSidebarOrder(['tags', 'pdfs', 'tags', 'trash'])).toEqual([
      'tags',
      'pdfs',
      'quick',
      'notebooks',
      'status',
    ])
    expect(normalizeSidebarOrder('tags')).toEqual(['quick', 'notebooks', 'status', 'tags', 'pdfs'])
  })

  it('migrates untouched legacy default orders once while preserving versioned custom orders', () => {
    expect(normalizeSidebarOrder(['quick', 'notebooks', 'pdfs', 'tags'])).toEqual([
      'quick',
      'notebooks',
      'status',
      'tags',
      'pdfs',
    ])
    expect(normalizeSidebarOrder(['quick', 'notebooks', 'pdfs', 'tags', 'status'])).toEqual([
      'quick',
      'notebooks',
      'status',
      'tags',
      'pdfs',
    ])
    expect(normalizeSidebarOrder(['quick', 'notebooks', 'status', 'pdfs', 'tags'])).toEqual([
      'quick',
      'notebooks',
      'status',
      'tags',
      'pdfs',
    ])
    expect(
      normalizeSidebarOrder(['quick', 'notebooks', 'status', 'pdfs', 'tags'], sidebarOrderVersion),
    ).toEqual(['quick', 'notebooks', 'status', 'pdfs', 'tags'])
  })

  it('keeps known hidden items once', () => {
    expect(normalizeSidebarHidden(['todo', 'todo', 'tasks:tags', 'all', 3])).toEqual([
      'todo',
      'tasks:tags',
    ])
    expect(normalizeSidebarHidden(null)).toEqual([])
  })

  it('moves sections one place and keeps the ends', () => {
    const order = normalizeSidebarOrder([])
    expect(moveSection(order, 'tags', -1)).toEqual(['quick', 'notebooks', 'tags', 'status', 'pdfs'])
    expect(moveSection(order, 'quick', -1)).toBe(order)
    expect(moveSection(order, 'pdfs', 1)).toBe(order)
  })

  it('toggles items without repeats', () => {
    expect(setSidebarItemHidden(['todo'], 'todo', true)).toEqual(['todo'])
    expect(setSidebarItemHidden(['todo', 'pdfs'], 'todo', false)).toEqual(['pdfs'])
  })

  it('hides Quick access once both of its views are hidden', () => {
    expect(sectionVisible(['pinned'], 'quick')).toBe(true)
    expect(sectionVisible(['pinned', 'quickAccess'], 'quick')).toBe(false)
    expect(sectionVisible(['quick'], 'quick')).toBe(false)
    expect(sectionVisible([], 'tags')).toBe(true)
  })
})
