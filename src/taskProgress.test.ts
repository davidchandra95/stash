import { describe, expect, it } from 'vitest'
import type { JSONContent } from '@tiptap/react'
import { taskProgress } from './model'

const item = (kind: string, checked: boolean): JSONContent => ({
  type: 'mixedListItem',
  attrs: { kind, checked },
  content: [{ type: 'paragraph' }],
})
const list = (...items: JSONContent[]): JSONContent => ({ type: 'mixedList', content: items })
const paragraph = (checked: boolean): JSONContent => ({
  type: 'paragraph',
  content: [{ type: 'inlineCheckbox', attrs: { checked } }, { type: 'text', text: 'Water' }],
})

describe('taskProgress', () => {
  it('counts checklist items and inline checkboxes, nested ones included', () => {
    const doc: JSONContent = {
      type: 'doc',
      content: [
        list(item('task', true), item('task', false), item('bullet', true)),
        paragraph(true),
        paragraph(false),
        { type: 'blockquote', content: [list(item('task', false))] },
      ],
    }
    expect(taskProgress(doc)).toEqual({ done: 2, total: 5 })
  })

  it('is empty without checkboxes', () => {
    expect(taskProgress({ type: 'doc', content: [{ type: 'paragraph' }] })).toEqual({ done: 0, total: 0 })
    expect(taskProgress({ type: 'doc' })).toEqual({ done: 0, total: 0 })
  })

  it('follows a toggled checkbox in a rebuilt document', () => {
    const open = item('task', false)
    const before: JSONContent = { type: 'doc', content: [list(open)] }
    expect(taskProgress(before).done).toBe(0)
    const after: JSONContent = { type: 'doc', content: [list(item('task', true))] }
    expect(taskProgress(after)).toEqual({ done: 1, total: 1 })
  })
})
