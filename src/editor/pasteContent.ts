import type { Editor, JSONContent } from '@tiptap/core'
import { Fragment, Slice } from '@tiptap/pm/model'
import { handlePaste as handleTablePaste } from '@tiptap/pm/tables'

// Paragraph edges join the text at the cursor, as in a normal editor paste.
// Structural blocks such as headings, lists, and tables keep their boundaries.
export function insertPastedContent(
  editor: Editor,
  content: JSONContent,
  event?: ClipboardEvent,
) {
  const nodes = (content.type === 'doc' ? (content.content ?? []) : [content]).map((node) =>
    editor.schema.nodeFromJSON(node),
  )
  if (!nodes.length) return
  const slice = new Slice(
    Fragment.fromArray(nodes),
    nodes[0].type.name === 'paragraph' ? 1 : 0,
    nodes.at(-1)?.type.name === 'paragraph' ? 1 : 0,
  )
  if (
    editor.isActive('table') &&
    nodes.length === 1 &&
    nodes[0].type.name === 'table' &&
    handleTablePaste(editor.view, event ?? (null as unknown as ClipboardEvent), slice)
  ) {
    return
  }
  editor.view.dispatch(
    editor.state.tr.replaceSelection(slice).setMeta('paste', true).scrollIntoView(),
  )
}
