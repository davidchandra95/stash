import { expect, it } from 'vitest'
import { readFileSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import type { JSONContent } from '@tiptap/core'
import { getEditor } from '../../src/editor/session'

const paragraph = (...content: JSONContent[]): JSONContent => ({ type: 'paragraph', content })
const text = (value: string): JSONContent => ({ type: 'text', text: value })

/** Records the plain text the current app saves with a note, which search reads. */
it('writes text.json', () => {
  const recorded = JSON.parse(readFileSync(resolve('fixtures/editor/edits.json'), 'utf8'))
  const docs: JSONContent[] = [
    ...recorded.slice(0, 30).map((item: { doc: JSONContent }) => item.doc),
    {
      type: 'doc',
      content: [
        paragraph(text('First line'), { type: 'hardBreak' }, text('second line')),
        paragraph(text('See '), { type: 'noteReference', attrs: { noteId: 'n1', fallbackTitle: 'Other note' } }),
        paragraph({ type: 'taskReference', attrs: { taskId: 't1', fallbackTitle: 'Call Sam' } }, text(' today')),
        { type: 'horizontalRule' },
        { type: 'paragraph' },
      ],
    },
  ]
  const cases = docs.map((content, index) => {
    let saved: { doc: JSONContent; text: string } | undefined
    const editor = getEditor(`text-${index}`, content, (doc, text) => (saved = { doc, text }))
    editor.view.dispatch(editor.state.tr.insert(editor.state.doc.content.size, editor.schema.nodes.paragraph.create(null, editor.schema.text('End'))))
    expect(saved).toBeTruthy()
    return saved
  })
  writeFileSync(resolve('fixtures/editor/text.json'), JSON.stringify(cases) + '\n')
})
