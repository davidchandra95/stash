import { useLayoutEffect, useState } from 'react'
import { CommandManager, type Editor } from '@tiptap/core'
import type { Transaction } from '@tiptap/pm/state'
import { commands } from '../editor/commands'
import { onlyInlineTextChanges } from '../editor/mixedLists'
import { toolActive, toolbarTools } from './writingToolbar'

export type EditorPresentation = Record<string, string | number | boolean | null | undefined>
export function samePresentation(a: EditorPresentation, b: EditorPresentation | null) {
  return (
    !!b &&
    Object.keys(a).length === Object.keys(b).length &&
    Object.keys(a).every((key) => a[key] === b[key])
  )
}
export function canRunWritingCommand(editor: Editor, id: string) {
  if (editor.isDestroyed) return false
  const command = commands.find((command) => command.id === id)
  if (!command) return false
  if (!['bullet', 'number', 'checklist'].includes(id)) return command.run(editor.can().chain()).run()
  // List commands inspect earlier steps. Use an isolated transaction, without dispatch.
  return command.run(new CommandManager({ editor }).createChain(editor.state.tr)).run()
}
export function contextPresentation(editor: Editor): EditorPresentation {
  if (editor.isDestroyed) return {}
  return {
    table: editor.isActive('table'),
    code: editor.isActive('codeBlock'),
    language: editor.getAttributes('codeBlock').language || 'plaintext',
  }
}
export function toolbarPresentation(editor: Editor, capabilities = true): EditorPresentation {
  if (editor.isDestroyed) return {}
  const value: EditorPresentation = {
    editable: editor.isEditable,
    heading: editor.isActive('heading') ? editor.getAttributes('heading').level : 0,
    alignment:
      editor.getAttributes('paragraph').textAlign ??
      editor.getAttributes('heading').textAlign ??
      'left',
    ink: editor.getAttributes('textStyle').color,
    highlight: editor.getAttributes('highlight').color,
    sectionHeaderColor: editor.getAttributes('collapsibleHeader').backgroundColor,
    sectionColor: editor.getAttributes('collapsibleBody').backgroundColor,
    quoteColor: editor.getAttributes('blockquote').backgroundColor,
    cellColor:
      editor.getAttributes('tableCell').backgroundColor ??
      editor.getAttributes('tableHeader').backgroundColor,
    table: editor.isActive('table'),
    sectionHeader: editor.isActive('collapsibleHeader'),
    sectionBody: editor.isActive('collapsibleBody'),
    image: editor.isActive('image'),
  }
  for (const tool of toolbarTools) {
    value[`active:${tool.id}`] = toolActive(editor, tool)
    if (capabilities && !tool.picker)
      value[`enabled:${tool.id}`] = canRunWritingCommand(editor, tool.id)
  }
  return value
}

/** How long typing must pause before command availability is checked again. */
export const capabilityDelayMs = 150

/**
 * The toolbar's presentation, kept current on every transaction. Checking which commands can
 * run dry-runs each one, which dominated typing cost, so edits defer that part until typing
 * pauses. While the floating toolbar is collapsed, typing defers the entire presentation read
 * until typing pauses or the toolbar expands. Selection and other non-editing transactions
 * still update it at once.
 */
export function useToolbarPresentation(editor: Editor, collapsed = false) {
  const [value, setValue] = useState(() => toolbarPresentation(editor))
  useLayoutEffect(() => {
    let timer: ReturnType<typeof setTimeout> | undefined
    let capabilities: EditorPresentation = {}
    const publish = (checkCommands: boolean) => {
      clearTimeout(timer)
      timer = undefined
      const next = toolbarPresentation(editor, checkCommands)
      if (checkCommands)
        capabilities = Object.fromEntries(
          Object.entries(next).filter(([key]) => key.startsWith('enabled:')),
        )
      else Object.assign(next, capabilities)
      setValue((previous) => (samePresentation(next, previous) ? previous : next))
    }
    const onTransaction = ({ transaction }: { transaction: Transaction }) => {
      if (!transaction.docChanged) return publish(true)
      clearTimeout(timer)
      if (!(collapsed && onlyInlineTextChanges(transaction))) publish(false)
      timer = setTimeout(() => publish(true), capabilityDelayMs)
    }
    publish(true)
    editor.on('transaction', onTransaction)
    return () => {
      clearTimeout(timer)
      editor.off('transaction', onTransaction)
    }
  }, [editor, collapsed])
  return value
}

export function portablePresentation(editor: Editor) {
  if (editor.isDestroyed) return {}
  return {
    ...toolbarPresentation(editor, false),
    undo: editor.can().undo(),
    redo: editor.can().redo(),
  }
}
