import { checkboxAriaChecked, checkboxGlyph, nextCheckboxState } from './checkbox'
import { isMarkdownEditor } from './markdownContext'
import { Node, InputRule, commands, mergeAttributes, type Editor } from '@tiptap/core'
import { Fragment, Slice, type Node as DocumentNode } from '@tiptap/pm/model'
import { NodeSelection, Plugin, type EditorState, type Transaction } from '@tiptap/pm/state'
import { ReplaceAroundStep, ReplaceStep, canJoin, joinPoint } from '@tiptap/pm/transform'
import { Decoration, DecorationSet } from '@tiptap/pm/view'
export type ListKind = 'bullet' | 'number' | 'task'

// Plain typing changes positions, but cannot change a list item's nesting depth.
// Use each step's input document: chained edits can shift the later positions.
export function onlyInlineTextChanges(tr: Transaction) {
  return tr.steps.every((step, index) => {
    if (!(step instanceof ReplaceStep) || step.slice.openStart || step.slice.openEnd) return false
    let textOnly = true
    step.slice.content.forEach((node) => {
      if (!node.isText) textOnly = false
    })
    if (!textOnly) return false
    const from = tr.docs[index].resolve(step.from)
    const to = tr.docs[index].resolve(step.to)
    return from.parent.isTextblock && from.sameParent(to)
  })
}
declare module '@tiptap/core' {
  interface Commands<ReturnType> {
    mixedList: {
      setListKind: (kind: ListKind, start?: number) => ReturnType
      toggleListKind: (kind: ListKind) => ReturnType
    }
  }
}

function listTargets(state: EditorState) {
  const items = new Set<number>(),
    blocks: number[] = []
  const { from, to } = state.selection
  state.doc.nodesBetween(from, to, (node, pos) => {
    if (!node.isTextblock) return
    const $pos = state.doc.resolve(pos + 1)
    for (let depth = $pos.depth; depth > 0; depth--) {
      if ($pos.node(depth).type.name === 'mixedListItem') {
        items.add($pos.before(depth))
        return false
      }
    }
    if (['paragraph', 'heading'].includes(node.type.name)) blocks.push(pos)
    return false
  })
  return { items: [...items], blocks }
}

const numberedItems = (list: DocumentNode, end = list.childCount) => {
  let count = 0
  for (let i = 0; i < end; i++) if (list.child(i).attrs.kind === 'number') count++
  return count
}

export function listItemNumberInfo(doc: DocumentNode, pos: number) {
  if (pos < 0 || pos >= doc.content.size) return null
  const item = doc.nodeAt(pos)
  if (!item || item.type.name !== 'mixedListItem' || item.attrs.kind !== 'number') return null
  const $pos = doc.resolve(pos)
  const list = $pos.parent
  if (list.type.name !== 'mixedList') return null
  const index = $pos.index()
  const current = Number(list.attrs.start) + numberedItems(list, index)
  let continuedStart = current
  if (index === 0) {
    const listPos = $pos.before($pos.depth)
    const $list = doc.resolve(listPos)
    continuedStart = 1
    for (let i = $list.index() - 1; i >= 0; i--) {
      const sibling = $list.parent.child(i)
      if (sibling.type.name === 'mixedList') {
        const count = numberedItems(sibling)
        if (count > 0) {
          continuedStart = Number(sibling.attrs.start) + count
          break
        }
      }
    }
  }
  return {
    current,
    continuedStart,
    canContinue: index === 0 && Number(list.attrs.start) !== continuedStart,
    canRestart: current !== 1,
  }
}

export function setListItemNumberStart(editor: Editor, pos: number, start: number | null) {
  const info = listItemNumberInfo(editor.state.doc, pos)
  if (!info) return false
  const targetStart = start === null ? info.continuedStart : start
  if (!Number.isInteger(targetStart) || targetStart < 1) return false
  const tr = editor.state.tr
  const $pos = tr.doc.resolve(pos)
  const list = $pos.parent
  const index = $pos.index()
  if (index > 0) {
    tr.split(pos, 1, [{ type: list.type, attrs: { ...list.attrs, start: targetStart } }])
  } else {
    const listPos = $pos.before($pos.depth)
    tr.setNodeMarkup(listPos, undefined, { ...list.attrs, start: targetStart })
    const before = tr.doc.resolve(listPos).nodeBefore
    const updated = tr.doc.nodeAt(listPos)!
    if (
      before &&
      before.type === updated.type &&
      Number(updated.attrs.start) === Number(before.attrs.start) + numberedItems(before) &&
      canJoin(tr.doc, listPos)
    ) {
      tr.join(listPos)
    }
  }
  editor.view.dispatch(tr)
  editor.view.focus()
  return true
}

// Typed numbering applies to this item only. Split around it so existing
// numbered siblings retain the numbers they displayed before the conversion.
function seedNumberedItem(tr: Transaction, pos: number, start: number) {
  const $pos = tr.doc.resolve(pos),
    list = $pos.parent,
    item = tr.doc.nodeAt(pos)!,
    index = $pos.index()
  if (item.attrs.kind === 'number' && list.attrs.start + numberedItems(list, index) === start)
    return
  if (index < list.childCount - 1)
    tr.split(pos + item.nodeSize, 1, [
      {
        type: list.type,
        attrs: { ...list.attrs, start: list.attrs.start + numberedItems(list, index + 1) },
      },
    ])
  if (index > 0) tr.split(pos, 1, [{ type: list.type, attrs: { ...list.attrs, start } }])
  else tr.setNodeMarkup($pos.before($pos.depth), undefined, { ...list.attrs, start })
}

// Only join when the right-hand list's displayed numbering will stay the same.
function joinCompatibleLists(tr: Transaction) {
  const { $from } = tr.selection
  for (let depth = $from.depth; depth > 0; depth--) {
    if ($from.node(depth).type.name !== 'mixedList') continue
    let pos = $from.before(depth)
    const before = tr.doc.resolve(pos).nodeBefore
    let list = tr.doc.nodeAt(pos)!
    const compatible = (left: DocumentNode, right: DocumentNode) =>
      left.type === right.type &&
      (!numberedItems(right) || right.attrs.start === left.attrs.start + numberedItems(left))
    if (before && compatible(before, list) && canJoin(tr.doc, pos)) {
      tr.join(pos)
      pos -= before.nodeSize
      list = tr.doc.nodeAt(pos)!
    }
    const after = tr.doc.nodeAt(pos + list.nodeSize)
    if (after && compatible(list, after) && canJoin(tr.doc, pos + list.nodeSize))
      tr.join(pos + list.nodeSize)
    break
  }
}

// Strip the selected item's wrappers, keeping the content in its current parent.
// A ReplaceAroundStep maps the selection through the preserved inner content.
export function unwrapItem(tr: Transaction, pos: number) {
  const $pos = tr.doc.resolve(pos),
    list = $pos.parent,
    item = tr.doc.nodeAt(pos)!
  const index = $pos.index(),
    atStart = index === 0,
    atEnd = index === list.childCount - 1
  const after = list.type.create({
    ...list.attrs,
    start: list.attrs.start + numberedItems(list, index + 1),
  })
  const slice = (atStart ? Fragment.empty : Fragment.from(list.copy(Fragment.empty))).append(
    atEnd ? Fragment.empty : Fragment.from(after),
  )
  tr.step(
    new ReplaceAroundStep(
      pos - (atStart ? 1 : 0),
      pos + item.nodeSize + (atEnd ? 1 : 0),
      pos + 1,
      pos + item.nodeSize - 1,
      new Slice(slice, atStart ? 0 : 1, atEnd ? 0 : 1),
      atStart ? 0 : 1,
    ),
  )
}
export const MixedList = Node.create({
  name: 'mixedList',
  group: 'block list',
  content: 'mixedListItem+',
  addAttributes() {
    return {
      start: {
        default: 1,
        parseHTML: (e) => Number(e.getAttribute('start')) || 1,
        renderHTML: (a) => ({ start: a.start, style: `counter-reset: mixed ${a.start - 1}` }),
      },
    }
  },
  parseHTML() {
    return [{ tag: 'ul' }, { tag: 'ol' }]
  },
  renderHTML({ HTMLAttributes }) {
    return ['ul', mergeAttributes(HTMLAttributes, { 'data-type': 'mixedList' }), 0]
  },
  addCommands() {
    return {
      setListKind:
        (kind, start) =>
        ({ tr, state, commands, dispatch }) => {
          const { items, blocks } = listTargets(state)
          if (!items.length && !blocks.length) return false
          if (!dispatch) return true
          const bookmark = tr.selection.getBookmark()
          const mappingStart = tr.mapping.maps.length
          const mapped = (pos: number) => tr.mapping.slice(mappingStart).map(pos)
          for (const [index, pos] of items.entries()) {
            if (kind === 'number' && start !== undefined)
              seedNumberedItem(tr, mapped(pos), start + index)
            const item = tr.doc.nodeAt(mapped(pos))!
            if (item.attrs.kind !== kind)
              tr.setNodeMarkup(mapped(pos), undefined, {
                ...item.attrs,
                kind,
                checked: false,
                doing: false,
              })
          }
          for (const pos of blocks.reverse()) {
            const current = mapped(pos),
              block = tr.doc.nodeAt(current)!
            commands.setTextSelection({ from: current + 1, to: current + block.nodeSize - 1 })
            // Refresh Tiptap's chainable state after moving the transaction selection.
            void state.tr
            if (block.type.name === 'heading') commands.setParagraph()
            void state.tr
            if (!commands.wrapInList('mixedList', { start: start ?? 1 })) return false
            tr.doc.nodesBetween(tr.selection.from, tr.selection.to, (node, position) => {
              if (node.type.name === 'mixedListItem')
                tr.setNodeMarkup(position, undefined, {
                  ...node.attrs,
                  kind,
                  checked: false,
                  doing: false,
                })
            })
            joinCompatibleLists(tr)
          }
          tr.setSelection(bookmark.map(tr.mapping.slice(mappingStart)).resolve(tr.doc))
          tr.scrollIntoView()
          return true
        },
      toggleListKind:
        (kind) =>
        ({ tr, state, commands, dispatch }) => {
          const { items, blocks } = listTargets(state)
          if (
            kind === 'number' &&
            !items.length &&
            blocks.length > 0 &&
            !isMarkdownEditor(this.editor) &&
            blocks.every(
              (pos) =>
                state.doc.nodeAt(pos)?.type.name === 'heading' && state.doc.resolve(pos).depth === 0,
            )
          )
            return commands.toggleHeadingNumber()
          if (
            !items.length ||
            blocks.length ||
            items.some((pos) => state.doc.nodeAt(pos)!.attrs.kind !== kind)
          )
            return commands.setListKind(kind)
          if (!dispatch) return true
          const mappingStart = tr.mapping.maps.length
          for (const pos of items.sort((a, b) => b - a))
            unwrapItem(tr, tr.mapping.slice(mappingStart).map(pos))
          tr.scrollIntoView()
          return true
        },
    }
  },
  addInputRules() {
    return (
      [
        ['bullet', /^[-+*]\s$/],
        ['number', /^(\d+)[.)]\s$/],
        ['task', /^\[([ x/]?)\]\s$/],
      ] as const
    ).map(
      ([kind, find]) =>
        new InputRule({
          find,
          handler: ({ state, chain, range, match }) => {
            if (
              kind === 'number' &&
              state.selection.$from.parent.type.name === 'heading' &&
              state.selection.$from.depth === 1 &&
              !isMarkdownEditor(this.editor)
            )
              return null
            chain()
              .deleteRange(range)
              .setListKind(kind, kind === 'number' ? Number(match[1]) : undefined)
              .updateAttributes('mixedListItem', {
                checked: match[1] === 'x',
                doing: match[1] === '/',
              })
              .run()
          },
        }),
    )
  },
})
function isVisuallyEmptyParagraph(node: DocumentNode) {
  if (node.type.name !== 'paragraph') return false
  let empty = true
  node.forEach((child) => {
    if (child.isText) {
      if (child.text && /[^\s\u200b]/.test(child.text)) empty = false
    } else if (child.type.name !== 'hardBreak') {
      empty = false
    }
  })
  return empty
}

export const MixedListItem = Node.create({
  name: 'mixedListItem',
  content: 'paragraph block*',
  defining: true,
  addAttributes() {
    return {
      kind: {
        default: 'bullet',
        parseHTML: (e) =>
          e.dataset.kind ||
          (e.dataset.type === 'taskItem' || e.querySelector(':scope > input[type=checkbox]')
            ? 'task'
            : e.parentElement?.tagName === 'OL'
              ? 'number'
              : 'bullet'),
        renderHTML: (a) => ({ 'data-kind': a.kind }),
      },
      checked: {
        default: false,
        keepOnSplit: false,
        parseHTML: (e) =>
          e.dataset.checked === 'true' ||
          !!e.querySelector(':scope > input[checked], :scope > label > input[checked]'),
        renderHTML: (a) => ({ 'data-checked': String(a.checked) }),
      },
      doing: {
        default: false,
        keepOnSplit: false,
        parseHTML: (e) => e.dataset.doing === 'true' && e.dataset.checked !== 'true',
        renderHTML: (a) => (a.doing && !a.checked ? { 'data-doing': 'true' } : {}),
      },
    }
  },
  parseHTML() {
    return [{ tag: 'li' }]
  },
  renderHTML({ HTMLAttributes }) {
    return ['li', mergeAttributes(HTMLAttributes, { 'data-type': 'mixedListItem' }), 0]
  },
  addNodeView() {
    return ({ node, editor, getPos }) => {
      const dom = document.createElement('li'),
        marker = document.createElement('button'),
        contentDOM = document.createElement('div')
      let glyph: HTMLSpanElement | null = null
      dom.dataset.type = 'mixedListItem'
      marker.className = 'list-marker'
      marker.contentEditable = 'false'
      marker.type = 'button'
      dom.append(marker, contentDOM)
      const update = (current: typeof node) => {
        if (current.type.name !== 'mixedListItem') return false
        node = current
        const isTask = node.attrs.kind === 'task'
        if (isTask && !glyph) {
          glyph = checkboxGlyph(dom.ownerDocument)
          marker.append(glyph)
        } else if (!isTask && glyph) {
          glyph.remove()
          glyph = null
        }
        dom.dataset.kind = node.attrs.kind
        dom.dataset.checked = String(node.attrs.checked)
        marker.dataset.checked = String(node.attrs.checked)
        const isDoing = Boolean(node.attrs.doing) && !node.attrs.checked
        if (isDoing) {
          dom.dataset.doing = 'true'
          marker.dataset.doing = 'true'
        } else {
          delete dom.dataset.doing
          delete marker.dataset.doing
        }
        marker.setAttribute(
          'role',
          node.attrs.kind === 'task'
            ? 'checkbox'
            : node.attrs.kind === 'number'
              ? 'button'
              : 'presentation',
        )
        marker.disabled = node.attrs.kind === 'bullet'
        marker.setAttribute(
          'aria-label',
          node.attrs.kind === 'task'
            ? 'Toggle checklist item'
            : node.attrs.kind === 'number'
              ? 'Numbering options'
              : `${node.attrs.kind} list marker`,
        )
        marker.setAttribute('aria-hidden', String(node.attrs.kind === 'bullet'))
        marker.tabIndex = node.attrs.kind === 'task' ? 0 : -1
        marker.setAttribute(
          'aria-checked',
          checkboxAriaChecked({ checked: Boolean(node.attrs.checked), doing: isDoing }),
        )
        return true
      }
      marker.onmousedown = (e) => e.preventDefault()
      marker.onclick = (e) => {
        if (node.attrs.kind !== 'task') return
        const pos = getPos()
        if (editor.isEditable && typeof pos === 'number')
          editor.view.dispatch(
            editor.state.tr.setNodeMarkup(pos, undefined, {
              ...node.attrs,
              ...nextCheckboxState(
                { checked: Boolean(node.attrs.checked), doing: Boolean(node.attrs.doing) },
                e.shiftKey,
              ),
            }),
          )
      }
      update(node)
      return { dom, contentDOM, update }
    }
  },
  addCommands() {
    return {
      // Tiptap's Delete handler for lists joins at the nearest joinable ancestor, which can be
      // the table cell itself. Stop at isolating nodes, as ProseMirror's joinForward does.
      joinItemForward: () => (props) => {
        const { $from } = props.state.selection
        const point = joinPoint(props.state.doc, $from.pos, 1)
        for (let depth = $from.depth; depth > 0; depth--) {
          if (!$from.node(depth).type.spec.isolating) continue
          if (point != null && point >= $from.after(depth)) return false
          break
        }
        return commands.joinItemForward()(props)
      },
    }
  },
  addProseMirrorPlugins() {
    const decorations = (doc: DocumentNode) => {
      const markers: Decoration[] = []
      doc.descendants((node, pos) => {
        if (node.type.name !== this.name || node.attrs.kind !== 'bullet') return
        const $pos = doc.resolve(pos)
        let depth = 0
        for (let d = 1; d <= $pos.depth; d++) if ($pos.node(d).type.name === 'mixedList') depth++
        markers.push(
          Decoration.node(pos, pos + node.nodeSize, {
            'data-bullet-shape': ['disc', 'circle', 'square'][(depth - 1) % 3],
          }),
        )
      })
      return DecorationSet.create(doc, markers)
    }
    return [
      new Plugin<DecorationSet>({
        state: {
          init: (_, state) => decorations(state.doc),
          apply: (tr, previous) => {
            if (!tr.docChanged) return previous
            return onlyInlineTextChanges(tr)
              ? previous.map(tr.mapping, tr.doc)
              : decorations(tr.doc)
          },
        },
        props: {
          decorations: function (state) {
            return this.getState(state)
          },
        },
      }),
    ]
  },
  addKeyboardShortcuts() {
    return {
      Enter: () => {
        const { selection } = this.editor.state
        const { $from, $to } = selection
        if (
          (selection instanceof NodeSelection && selection.node.isBlock) ||
          $from.depth < 2 ||
          !$from.sameParent($to) ||
          $from.node(-1).type !== this.type
        ) {
          return false
        }
        if (!selection.empty || !isVisuallyEmptyParagraph($from.parent)) {
          return this.editor.commands.splitListItem(this.name)
        }
        const clearInvisible = ({ tr, state }: { tr: Transaction; state: EditorState }) => {
          const { $from: from } = state.selection
          if (from.parent.content.size > 0) tr.delete(from.start(), from.end())
          return true
        }
        const atLastChild = $from.node(-1).childCount === $from.indexAfter(-1)
        const isNested = $from.depth > 2 && $from.node(-3).type === this.type
        if (isNested) {
          const parentKind = $from.node(-3).attrs.kind as ListKind
          const atLastItem = $from.index(-2) === $from.node(-2).childCount - 1
          const chain = this.editor.chain().command(clearInvisible)
          if (atLastChild && atLastItem) {
            return chain
              .splitListItem(this.name)
              .updateAttributes(this.name, { kind: parentKind, checked: false, doing: false })
              .run()
          }
          if ($from.index(-1) === 0) {
            return chain
              .liftListItem(this.name)
              .updateAttributes(this.name, { kind: parentKind, checked: false, doing: false })
              .run()
          }
          return chain.liftEmptyBlock().run()
        }
        if (atLastChild) {
          return this.editor.chain().command(clearInvisible).liftEmptyBlock().run()
        }
        if ($from.index(-1) === 0) {
          return this.editor.chain().command(clearInvisible).liftListItem(this.name).run()
        }
        return this.editor.commands.splitListItem(this.name)
      },
      Tab: () => this.editor.commands.sinkListItem(this.name),
      'Shift-Tab': () => this.editor.commands.liftListItem(this.name),
    }
  },
})
