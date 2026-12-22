import { platform } from '../platform'
import { Editor, getTextSerializersFromSchema, type JSONContent, type TextSerializer } from '@tiptap/core'
import { writingExtensions } from './extensions'
import { markdownExtensions } from './markdown'
import { undoDepth, redoDepth } from '@tiptap/pm/history'
import { Selection, type Transaction } from '@tiptap/pm/state'
import { ReplaceStep, Step } from '@tiptap/pm/transform'
import type { Mark, Node as PMNode, Schema } from '@tiptap/pm/model'
import { findKey, revealKey } from './noteTools'
import { registerEditorLifetime, retainEditorOperation } from './lifecycle'
import { pendingFragments } from './fileNavigation'
import { HeadingFolds } from './headingFolds'
import { onlyInlineTextChanges } from './mixedLists'
import { blockTags, rememberContentTags } from '../tags'
import { rememberContentHasTasks } from '../model'

// ProseMirror nodes are immutable and structurally shared across transactions, so caching
// serialized JSON, plain text, and task presence per node turns keystrokes from O(doc) to O(edited block).
const nodeJsonCache = new WeakMap<PMNode, JSONContent>()
function cachedNodeToJSON(node: PMNode): JSONContent {
  const cached = nodeJsonCache.get(node)
  if (cached) return cached
  const obj: JSONContent = { type: node.type.name }
  for (const _ in node.attrs) {
    obj.attrs = node.attrs
    break
  }
  if (node.content.size) {
    const content: JSONContent[] = []
    node.forEach((child) => content.push(cachedNodeToJSON(child)))
    obj.content = content
  }
  if (node.marks.length) obj.marks = node.marks.map((mark) => mark.toJSON())
  if (node.isText) obj.text = node.text
  nodeJsonCache.set(node, obj)
  return obj
}

const nodeTasksCache = new WeakMap<PMNode, boolean>()
export function docHasTasks(node: PMNode): boolean {
  const cached = nodeTasksCache.get(node)
  if (cached !== undefined) return cached
  let found = node.type.name === 'inlineCheckbox' || node.attrs.kind === 'task'
  if (!found && node.childCount) {
    for (let i = 0; i < node.childCount; i++) {
      if (docHasTasks(node.child(i))) {
        found = true
        break
      }
    }
  }
  nodeTasksCache.set(node, found)
  return found
}

const schemaSerializers = new WeakMap<Schema, Record<string, TextSerializer>>()
const nodeTextCache = new WeakMap<PMNode, { text: string; dynamic: boolean }>()
function blockText(
  node: PMNode,
  parent: PMNode,
  serializers: Record<string, TextSerializer>,
): { text: string; dynamic: boolean } {
  const cached = nodeTextCache.get(node)
  if (cached && !cached.dynamic) return cached
  const serializer = serializers[node.type.name]
  if (serializer) {
    const text = serializer({ node, pos: 0, parent, index: 0, range: { from: 0, to: 0 } })
    const dynamic = node.type.name !== 'drawing'
    const result = { text, dynamic }
    if (!dynamic) nodeTextCache.set(node, result)
    return result
  }
  if (node.isText) {
    const result = { text: node.text ?? '', dynamic: false }
    nodeTextCache.set(node, result)
    return result
  }
  let text = ''
  let dynamic = false
  for (let i = 0; i < node.childCount; i++) {
    const child = node.child(i)
    if (child.isBlock) text += '\n\n'
    const part = blockText(child, node, serializers)
    text += part.text
    if (part.dynamic) dynamic = true
  }
  const result = { text, dynamic }
  if (!dynamic) nodeTextCache.set(node, result)
  return result
}
function getSchemaSerializers(schema: Schema) {
  let serializers = schemaSerializers.get(schema)
  if (!serializers) {
    serializers = getTextSerializersFromSchema(schema)
    schemaSerializers.set(schema, serializers)
  }
  return serializers
}
function docToText(editor: Editor): string {
  const doc = editor.state.doc
  const serializers = getSchemaSerializers(editor.schema)
  if (!doc.childCount) return ''
  const parts: string[] = new Array(doc.childCount)
  for (let i = 0; i < doc.childCount; i++) {
    parts[i] = blockText(doc.child(i), doc, serializers).text
  }
  return parts.join('\n\n')
}
type DocSnapshotCache = {
  doc: PMNode
  content: JSONContent[]
  textParts: string[]
  hasDynamicText: boolean
  taskBlocks: number
  blockTags: Map<number, string[]>
  tags: string[]
}
function buildDocSnapshot(editor: Editor, doc: PMNode): {
  cache: DocSnapshotCache
  json: JSONContent
  text: string
  tags: string[]
  hasTasks: boolean
} {
  const serializers = getSchemaSerializers(editor.schema)
  const count = doc.childCount
  const content: JSONContent[] = new Array(count)
  const textParts: string[] = new Array(count)
  let hasDynamicText = false
  let taskBlocks = 0
  const tagsByBlock = new Map<number, string[]>()
  const collectedTags: string[] = []
  for (let i = 0; i < count; i++) {
    const child = doc.child(i)
    content[i] = cachedNodeToJSON(child)
    const part = blockText(child, doc, serializers)
    textParts[i] = part.text
    if (part.dynamic) hasDynamicText = true
    if (docHasTasks(child)) taskBlocks++
    const childTags = blockTags(child)
    if (childTags.length) {
      tagsByBlock.set(i, childTags)
      collectedTags.push(...childTags)
    }
  }
  const tags =
    collectedTags.length > 1
      ? [...new Set(collectedTags)]
      : collectedTags.length
        ? [collectedTags[0]]
        : []
  const json: JSONContent = { type: doc.type.name }
  for (const _ in doc.attrs) {
    json.attrs = doc.attrs
    break
  }
  if (doc.content.size) json.content = content
  return {
    cache: {
      doc,
      content,
      textParts,
      hasDynamicText,
      taskBlocks,
      blockTags: tagsByBlock,
      tags,
    },
    json,
    text: count ? textParts.join('\n\n') : '',
    tags,
    hasTasks: taskBlocks > 0,
  }
}
function sameStrings(a: readonly string[], b: readonly string[]) {
  return a.length === b.length && a.every((value, index) => value === b[index])
}
function updateDocSnapshot(
  editor: Editor,
  previous: DocSnapshotCache | undefined,
  transaction: Transaction | undefined,
) {
  const doc = editor.state.doc
  if (
    !previous ||
    !transaction ||
    previous.doc !== transaction.before ||
    doc !== transaction.doc ||
    doc.childCount !== previous.doc.childCount ||
    !onlyInlineTextChanges(transaction)
  ) {
    return buildDocSnapshot(editor, doc)
  }
  const serializers = getSchemaSerializers(editor.schema)
  const touched = new Set<number>()
  for (let i = 0; i < transaction.steps.length; i++) {
    const step = transaction.steps[i] as ReplaceStep
    touched.add(transaction.docs[i].resolve(step.from).index(0))
  }
  const content = previous.content.slice()
  const textParts = previous.textParts
  let hasDynamicText = previous.hasDynamicText
  let taskBlocks = previous.taskBlocks
  const tagsByBlock = previous.blockTags
  let tagsDirty = false
  for (const index of touched) {
    const oldChild = previous.doc.child(index)
    const newChild = doc.child(index)
    content[index] = cachedNodeToJSON(newChild)
    if (!hasDynamicText) {
      const part = blockText(newChild, doc, serializers)
      textParts[index] = part.text
      if (part.dynamic) hasDynamicText = true
    }
    const hadTasks = docHasTasks(oldChild)
    const nowTasks = docHasTasks(newChild)
    if (hadTasks !== nowTasks) taskBlocks += nowTasks ? 1 : -1
    const oldTags = blockTags(oldChild)
    const newTags = blockTags(newChild)
    if (!sameStrings(oldTags, newTags)) {
      if (newTags.length) tagsByBlock.set(index, newTags)
      else tagsByBlock.delete(index)
      tagsDirty = true
    }
  }
  let tags = previous.tags
  if (tagsDirty) {
    const ordered: string[] = []
    for (const index of [...tagsByBlock.keys()].sort((a, b) => a - b)) {
      ordered.push(...tagsByBlock.get(index)!)
    }
    tags = ordered.length > 1 ? [...new Set(ordered)] : ordered.length ? [ordered[0]] : []
  }
  const json: JSONContent = { type: doc.type.name }
  for (const _ in doc.attrs) {
    json.attrs = doc.attrs
    break
  }
  if (doc.content.size) json.content = content
  const text = hasDynamicText
    ? docToText(editor)
    : doc.childCount
      ? textParts.join('\n\n')
      : ''
  return {
    cache: {
      doc,
      content,
      textParts,
      hasDynamicText,
      taskBlocks,
      blockTags: tagsByBlock,
      tags,
    },
    json,
    text,
    tags,
    hasTasks: taskBlocks > 0,
  }
}

// Views are bounded; edited documents and their session undo stay authoritative.
// History-free editors can be reconstructed from the caller's note model.
export const noteScrollPositions = new Map<string, number>()
/** Scroll positions in the split editor group, which can show the same note elsewhere. */
export const splitScrollPositions = new Map<string, number>()
type Change = (content: JSONContent, text: string) => void
type ColdState = {
  selection: ReturnType<Selection['toJSON']>
  marks: ReturnType<Mark['toJSON']>[] | null
  find: { query: string; active: number }
  reveals: number[]
}
type Session = {
  editor: Editor | null
  suspended: boolean
  markdown: boolean
  changed: boolean
  consumers: number
  operations: number
  onChange?: Change
  cold?: ColdState
  unregister?: () => void
}
const sessions = new Map<string, Session>()
const live = new Set<Session>()
const retentionListeners = new Set<() => void>()
const maximumLiveViews = 4
/** Second editors for notes shown in the split group. They live only while mounted. */
type SplitView = {
  editor: Editor
  source: Editor
  consumers: number
  operations: number
  dispose: () => void
}
const splitViews = new Map<string, SplitView>()
const viewSync = 'noteViewSync'
let trimScheduled = false
const mobileExcludedExtensions = new Set(['writingCursorLayer', 'selectionHighlight'])

function scheduleTrim() {
  if (trimScheduled) return
  trimScheduled = true
  // React must finish detaching EditorContent and cleaning up its consumers first.
  queueMicrotask(() => {
    trimScheduled = false
    trimEditorSessions()
  })
}
function retain(session: Session, kind: 'consumers' | 'operations') {
  if (!session.editor || session.editor.isDestroyed) return () => {}
  session[kind]++
  let released = false
  return () => {
    if (released) return
    released = true
    session[kind]--
    scheduleTrim()
  }
}
function protectedView(session: Session) {
  return (
    session.consumers > 0 ||
    session.operations > 0 ||
    (!session.suspended &&
      !!session.editor &&
      !session.editor.isDestroyed &&
      session.editor.view.dom.isConnected)
  )
}
function hasHistory(editor: Editor) {
  return undoDepth(editor.state) > 0 || redoDepth(editor.state) > 0
}
function captureColdState(editor: Editor): ColdState {
  const state = editor.state
  const find = findKey.getState(state)
  return {
    selection: state.selection.toJSON(),
    marks: state.storedMarks?.map((mark) => mark.toJSON()) ?? null,
    find: { query: find?.query ?? '', active: find?.active ?? -1 },
    reveals: [...(revealKey.getState(state) ?? [])],
  }
}
function makeCold(session: Session) {
  session.cold = captureColdState(session.editor!)
  session.editor!.destroy()
  session.unregister?.()
  session.unregister = undefined
  session.editor = null
  session.suspended = false
  session.onChange = undefined
  live.delete(session)
}
function sweepSplitViews() {
  for (const [id, split] of splitViews)
    if (!split.consumers && !split.operations && !split.editor.view.dom.isConnected)
      disposeSplitView(id)
}
function disposeSplitView(id: string) {
  const split = splitViews.get(id)
  if (!split) return
  splitViews.delete(id)
  split.dispose()
}
export function trimEditorSessions() {
  sweepSplitViews()
  for (const session of live) {
    if (session.editor!.isDestroyed) {
      live.delete(session)
      continue
    }
    if (live.size <= maximumLiveViews) break
    if (protectedView(session)) continue
    if (!session.changed && !hasHistory(session.editor!)) makeCold(session)
    else {
      session.editor!.unmount()
      session.suspended = true
      live.delete(session)
    }
  }
  retentionListeners.forEach((listener) => listener())
}
export function subscribeSessionRetention(listener: () => void) {
  retentionListeners.add(listener)
  return () => {
    retentionListeners.delete(listener)
  }
}
/** Call only with the authoritative saved model, after pending saves and conflicts are checked. */
export function evictSession(id: string, savedContent: JSONContent) {
  const session = sessions.get(id)
  if (!session?.editor) return true
  if (protectedView(session) || hasHistory(session.editor)) return false
  if (!session.editor.state.doc.eq(session.editor.schema.nodeFromJSON(savedContent))) return false
  makeCold(session)
  return true
}
export function getSessionStats() {
  const records = [...sessions.values()]
  return {
    sessions: records.length,
    retainedEditors: records.filter((session) => session.editor).length,
    liveViews: live.size,
    suspendedEditors: records.filter((session) => session.suspended).length,
    visibleConsumers: records.reduce((sum, session) => sum + session.consumers, 0),
    pendingOperations: records.reduce((sum, session) => sum + session.operations, 0),
  }
}
function createEditor(
  id: string,
  content: JSONContent,
  markdown: boolean,
  onUpdate: (props: { editor: Editor; transaction: Transaction }) => void = () => {},
) {
  return new Editor({
    extensions: (markdown ? markdownExtensions : writingExtensions)
      .filter((extension) => !platform.mobile || !mobileExcludedExtensions.has(extension.name))
      .map((extension) =>
        extension.name === HeadingFolds.name ? HeadingFolds.configure({ noteId: id }) : extension,
      ),
    coreExtensionOptions: { clipboardTextSerializer: { blockSeparator: '\n' } },
    content,
    onUpdate,
    editorProps: { attributes: { 'aria-label': 'Note content', spellcheck: 'true' } },
  })
}
/** Applies another view's changes without entering this view's undo history. */
function syncDocument(source: Editor, target: Editor, transactions: readonly Transaction[]) {
  if (target.isDestroyed) return
  const replaceAll = () =>
    target.state.tr.replaceWith(
      0,
      target.state.doc.content.size,
      target.schema.nodeFromJSON(source.state.doc.toJSON()).content,
    )
  let tr = target.state.tr
  try {
    // Each editor owns its schema, so steps have to be rebuilt against the target's.
    for (const transaction of transactions)
      for (const step of transaction.steps) tr.step(Step.fromJSON(target.schema, step.toJSON()))
  } catch {
    tr = replaceAll()
  }
  const mark = (change: Transaction) =>
    change.setMeta(viewSync, true).setMeta('addToHistory', false).setMeta('skipTrailingNode', true)
  target.view.dispatch(mark(tr))
  // Plugins may react differently in each view. The editing view's document always wins.
  if (target.state.doc.content.size !== source.state.doc.content.size)
    target.view.dispatch(mark(replaceAll()))
}
function linkViews(source: Editor, target: Editor) {
  const forward = ({
    transaction,
    appendedTransactions,
  }: {
    transaction: Transaction
    appendedTransactions: Transaction[]
  }) => {
    if (transaction.getMeta(viewSync)) return
    const changes = [transaction, ...appendedTransactions].filter((change) => change.docChanged)
    if (changes.length) syncDocument(source, target, changes)
  }
  source.on('transaction', forward)
  return () => source.off('transaction', forward)
}
/**
 * The split group's own editor for a note. It shares the document with the main session but
 * has its own view, selection and undo history. Saving still goes through the main session.
 */
export function getSplitEditor(
  id: string,
  content: JSONContent,
  onChange?: Change,
  markdown = false,
) {
  const source = getEditor(id, content, onChange, markdown)
  const current = splitViews.get(id)
  if (current?.source === source && !current.editor.isDestroyed) return current.editor
  disposeSplitView(id)
  const editor = createEditor(id, source.getJSON(), markdown)
  const release = retainEditorOperation(source)
  const unlink = [linkViews(source, editor), linkViews(editor, source)]
  const split: SplitView = {
    editor,
    source,
    consumers: 0,
    operations: 0,
    dispose: () => {
      unlink.forEach((remove) => remove())
      unregister()
      editor.destroy()
      release()
    },
  }
  const retainSplit = (kind: 'consumers' | 'operations') => () => {
    split[kind]++
    let released = false
    return () => {
      if (released) return
      released = true
      split[kind]--
      scheduleTrim()
    }
  }
  const unregister = registerEditorLifetime(editor, {
    view: retainSplit('consumers'),
    operation: retainSplit('operations'),
  })
  splitViews.set(id, split)
  scheduleTrim()
  return editor
}
// Content the editors serialized themselves, as opposed to loaded, synced, or replaced content.
const editorContent = new WeakSet<JSONContent>()
/** True when this content came from an editor's own change, so that editor already shows it. */
export const isEditorContent = (content: JSONContent) => editorContent.has(content)
export function getEditor(id: string, content: JSONContent, onChange?: Change, markdown = false) {
  let session = sessions.get(id)
  if (
    session &&
    (session.markdown !== markdown || (session.editor?.isDestroyed && !session.suspended))
  ) {
    resetSession(id)
    session = undefined
  }
  if (!session) {
    session = {
      editor: null,
      suspended: false,
      markdown,
      changed: false,
      consumers: 0,
      operations: 0,
    }
    sessions.set(id, session)
  }
  const currentSession = session
  if (onChange) session.onChange = onChange
  if (!session.editor) {
    let lastSnapshot: DocSnapshotCache | undefined
    const editor = createEditor(id, content, markdown, ({ editor: current, transaction }) => {
      currentSession.changed = true
      if (!currentSession.onChange) {
        lastSnapshot = undefined
        return
      }
      const next = updateDocSnapshot(current, lastSnapshot, transaction)
      lastSnapshot = next.cache
      editorContent.add(next.json)
      rememberContentTags(next.json, next.tags)
      rememberContentHasTasks(next.json, next.hasTasks)
      currentSession.onChange(next.json, next.text)
    })
    session.editor = editor
    session.changed = false
    session.unregister = registerEditorLifetime(editor, {
      view: () => retain(currentSession, 'consumers'),
      operation: () => retain(currentSession, 'operations'),
    })
    if (session.cold) {
      const cold = session.cold
      const tr = editor.state.tr
        .setMeta(findKey, cold.find)
        .setMeta(revealKey, { reveal: cold.reveals })
        .setMeta('addToHistory', false)
        .setMeta('skipTrailingNode', true)
      // An externally replaced document may no longer fit the old selection.
      try {
        tr.setSelection(Selection.fromJSON(tr.doc, cold.selection))
      } catch {
        /* use initial selection */
      }
      tr.setStoredMarks(cold.marks?.map((mark) => editor.schema.markFromJSON(mark)) ?? null)
      editor.view.dispatch(tr)
      session.cold = undefined
    }
  } else if (session.suspended) {
    session.editor.mount(document.createElement('div'))
    session.suspended = false
  }
  live.delete(session)
  live.add(session)
  scheduleTrim()
  return session.editor
}
export function resetSession(id: string) {
  disposeSplitView(id)
  const session = sessions.get(id)
  session?.editor?.destroy()
  session?.unregister?.()
  if (session) live.delete(session)
  sessions.delete(id)
}
export function clearSessions() {
  noteScrollPositions.clear()
  splitScrollPositions.clear()
  for (const id of sessions.keys()) resetSession(id)
}
export function pruneEditorSessions(noteIds: ReadonlySet<string>) {
  for (const id of sessions.keys()) if (!noteIds.has(id)) resetSession(id)
  for (const id of noteScrollPositions.keys()) if (!noteIds.has(id)) noteScrollPositions.delete(id)
  for (const id of splitScrollPositions.keys())
    if (!noteIds.has(id)) splitScrollPositions.delete(id)
  for (const id of pendingFragments.keys()) if (!noteIds.has(id)) pendingFragments.delete(id)
}
if (import.meta.hot) import.meta.hot.dispose(clearSessions)

/** Read the mounted editor without creating or changing a session. */
export function peekEditor(id: string, split = false) {
  return (split ? splitViews.get(id)?.editor : undefined) ?? sessions.get(id)?.editor ?? undefined
}
