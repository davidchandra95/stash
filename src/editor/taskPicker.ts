import type { Editor } from '@tiptap/core'
import { projectStore } from '../projects/store'

export interface TaskPickerRequest {
  range: { from: number; to: number }
}

export function requestTaskPicker(editor: Editor, range: TaskPickerRequest['range']) {
  if (!editor.isEditable || editor.isDestroyed || !projectStore.getSnapshot().ready) return false
  const mention = editor.state.schema.nodes.taskReference
  if (!mention) return false
  const $from = editor.state.doc.resolve(range.from)
  if (!$from.parent.type.contentMatch.matchType(mention)) return false
  editor.view.dom.dispatchEvent(
    new CustomEvent<TaskPickerRequest>('writing-task-picker', {
      detail: { range: { from: range.from, to: range.to } },
    }),
  )
  return true
}
