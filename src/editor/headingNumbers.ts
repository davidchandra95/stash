import { Extension, InputRule } from '@tiptap/core'
import type { Node as ProseMirrorNode } from '@tiptap/pm/model'
import { Plugin, PluginKey, type EditorState } from '@tiptap/pm/state'
import { Decoration, DecorationSet } from '@tiptap/pm/view'
import { isMarkdownEditor } from './markdownContext'
import { onlyInlineTextChanges, unwrapItem } from './mixedLists'

declare module '@tiptap/core' {
  interface Commands<ReturnType> {
    headingNumbers: {
      /** Turns automatic numbering on or off for the headings in the selection. */
      toggleHeadingNumber: () => ReturnType
      /** Sets selected blocks to a heading, unwrapping list items and preserving numbering. */
      setHeadingBlock: (level: 1 | 2 | 3 | 4 | 5 | 6) => ReturnType
    }
  }
}

/**
 * Numbers for numbered top-level headings. Each level counts on its own, and a heading of a
 * higher level restarts the count below it, so every H3 section under an H2 starts at 1.
 * A heading with `numberStart` overrides the sequence from that heading onward.
 * Headings without numbering keep their place in the outline but do not take a number.
 */
export function headingNumbers(doc: ProseMirrorNode) {
  const numbers = new Map<number, string>()
  const counts: number[] = []
  doc.forEach((node, pos) => {
    if (node.type.name !== 'heading') return
    const level = Number(node.attrs.level)
    counts.length = level
    if (!node.attrs.numbered) return
    const custom = Number(node.attrs.numberStart)
    const value =
      Number.isInteger(custom) && custom >= 1 ? custom : (counts[level - 1] ?? 0) + 1
    counts[level - 1] = value
    numbers.set(pos, `${value}.`)
  })
  return numbers
}

export function headingNumberInfo(doc: ProseMirrorNode, pos: number) {
  if (pos < 0 || pos >= doc.content.size) return null
  const node = doc.nodeAt(pos)
  if (!node || node.type.name !== 'heading' || !node.attrs.numbered) return null
  const label = headingNumbers(doc).get(pos)
  if (!label) return null
  const current = Number.parseInt(label, 10)
  const hasCustom =
    typeof node.attrs.numberStart === 'number' &&
    Number.isInteger(node.attrs.numberStart) &&
    node.attrs.numberStart >= 1
  return {
    current,
    canContinue: hasCustom,
    canRestart: current !== 1,
  }
}

export function setHeadingNumberStart(
  editor: import('@tiptap/core').Editor,
  pos: number,
  start: number | null,
) {
  if (pos < 0 || pos >= editor.state.doc.content.size) return false
  const node = editor.state.doc.nodeAt(pos)
  if (!node || node.type.name !== 'heading' || !node.attrs.numbered) return false
  const next = start !== null && Number.isInteger(start) && start >= 1 ? start : null
  editor.view.dispatch(
    editor.state.tr.setNodeMarkup(pos, undefined, { ...node.attrs, numberStart: next }),
  )
  editor.view.focus()
  return true
}

const numbersKey = new PluginKey<DecorationSet>('headingNumbers')
function numberDecorations(doc: ProseMirrorNode) {
  return DecorationSet.create(
    doc,
    [...headingNumbers(doc)].map(([pos, number]) =>
      Decoration.widget(
        pos + 1,
        () => {
          const span = document.createElement('span')
          span.className = 'heading-number'
          span.contentEditable = 'false'
          span.setAttribute('role', 'button')
          span.setAttribute('aria-label', 'Numbering options')
          span.textContent = number
          return span
        },
        { side: -1, ignoreSelection: true, key: `number-${number}` },
      ),
    ),
  )
}

function headingTargets(state: EditorState) {
  const seen = new Set<number>()
  const targets: { pos: number; listItem: boolean }[] = []
  const { from, to } = state.selection
  state.doc.nodesBetween(from, to, (node, pos) => {
    if (!node.isTextblock) return
    const $pos = state.doc.resolve(pos + 1)
    for (let depth = $pos.depth; depth > 0; depth--) {
      if ($pos.node(depth).type.name === 'mixedListItem') {
        const itemPos = $pos.before(depth)
        if (!seen.has(itemPos)) {
          seen.add(itemPos)
          targets.push({ pos: itemPos, listItem: true })
        }
        return false
      }
    }
    if (!seen.has(pos)) {
      seen.add(pos)
      targets.push({ pos, listItem: false })
    }
    return false
  })
  return targets
}

export const HeadingNumbers = Extension.create({
  name: 'headingNumbers',
  priority: 1100,
  addGlobalAttributes: () => [
    {
      types: ['heading'],
      attributes: {
        numbered: {
          default: false,
          parseHTML: (element) => element.dataset.numbered === 'true',
          renderHTML: (attributes) => (attributes.numbered ? { 'data-numbered': 'true' } : {}),
        },
        numberStart: {
          default: null,
          parseHTML: (element) => {
            const value = Number(element.dataset.numberStart)
            return Number.isInteger(value) && value >= 1 ? value : null
          },
          renderHTML: (attributes) =>
            attributes.numbered &&
            typeof attributes.numberStart === 'number' &&
            Number.isInteger(attributes.numberStart) &&
            attributes.numberStart >= 1
              ? { 'data-number-start': String(attributes.numberStart) }
              : {},
        },
      },
    },
  ],
  addCommands() {
    return {
      toggleHeadingNumber:
        () =>
        ({ state, tr, dispatch }) => {
          const headings: { pos: number; node: ProseMirrorNode }[] = []
          state.doc.nodesBetween(state.selection.from, state.selection.to, (node, pos) => {
            if (node.type.name === 'heading') headings.push({ pos, node })
            return node.isBlock && node.type.name !== 'heading'
          })
          if (!headings.length) return false
          const numbered = !headings.every(({ node }) => node.attrs.numbered)
          if (dispatch)
            for (const { pos, node } of headings)
              tr.setNodeMarkup(pos, undefined, {
                ...node.attrs,
                numbered,
                numberStart: numbered ? node.attrs.numberStart : null,
              })
          return true
        },
      setHeadingBlock:
        (level) =>
        ({ state, tr, dispatch }) => {
          const headingType = state.schema.nodes.heading
          if (!headingType) return false
          const targets = headingTargets(state)
          if (!targets.length) return false
          if (!dispatch) {
            return targets.some(({ pos, listItem }) => {
              if (listItem) return true
              const $pos = state.doc.resolve(pos)
              return $pos.parent.canReplaceWith($pos.index(), $pos.index() + 1, headingType)
            })
          }
          const markdown = isMarkdownEditor(this.editor)
          const bookmark = tr.selection.getBookmark()
          const mappingStart = tr.mapping.maps.length
          const mapped = (pos: number) => tr.mapping.slice(mappingStart).map(pos)
          let changed = false
          for (const { pos, listItem } of targets.reverse()) {
            const current = mapped(pos)
            if (listItem) {
              const item = tr.doc.nodeAt(current)
              if (!item || item.type.name !== 'mixedListItem') continue
              const topLevel = tr.doc.resolve(current).depth === 1
              const numbered = item.attrs.kind === 'number' && topLevel && !markdown
              const stepIndex = tr.mapping.maps.length
              unwrapItem(tr, current)
              const paraContentPos = tr.mapping.slice(stepIndex).map(current + 2)
              const $para = tr.doc.resolve(paraContentPos)
              const paraPos = $para.before()
              const $paraBlock = tr.doc.resolve(paraPos)
              if (
                $paraBlock.parent.canReplaceWith(
                  $paraBlock.index(),
                  $paraBlock.index() + 1,
                  headingType,
                )
              ) {
                tr.setNodeMarkup(paraPos, headingType, {
                  ...$para.parent.attrs,
                  level,
                  numbered,
                })
                changed = true
              }
            } else {
              const node = tr.doc.nodeAt(current)
              if (!node || !node.isTextblock) continue
              const $block = tr.doc.resolve(current)
              if (!$block.parent.canReplaceWith($block.index(), $block.index() + 1, headingType))
                continue
              if (node.type === headingType) {
                tr.setNodeMarkup(current, headingType, { ...node.attrs, level })
              } else {
                const attrs =
                  node.type.name === 'paragraph'
                    ? { ...node.attrs, level, numbered: false }
                    : { level, numbered: false }
                tr.setBlockType(current + 1, current + node.nodeSize - 1, headingType, attrs)
              }
              changed = true
            }
          }
          if (!changed) return false
          tr.setSelection(bookmark.map(tr.mapping.slice(mappingStart)).resolve(tr.doc))
          tr.scrollIntoView()
          return true
        },
    }
  },
  addInputRules() {
    return [
      new InputRule({
        find: /^(#{1,6})\s$/,
        handler: ({ state, range, match }) => {
          const { $from } = state.selection
          const level = match[1].length
          const headingType = state.schema.nodes.heading
          if (!headingType) return null

          if (
            $from.parent.type.name === 'paragraph' &&
            $from.depth >= 2 &&
            $from.node($from.depth - 1).type.name === 'mixedListItem' &&
            $from.index($from.depth - 1) === 0
          ) {
            const itemDepth = $from.depth - 1
            const item = $from.node(itemDepth)
            const numbered =
              item.attrs.kind === 'number' && itemDepth === 2 && !isMarkdownEditor(this.editor)
            const { tr } = state
            tr.delete(range.from, range.to)
            const itemPos = tr.mapping.map($from.before(itemDepth))
            unwrapItem(tr, itemPos)
            const $after = tr.doc.resolve(tr.selection.from)
            tr.setNodeMarkup($after.before(), headingType, {
              ...$after.parent.attrs,
              level,
              numbered,
            })
            return
          }

          if ($from.parent.type.name === 'heading' && $from.parent.attrs.numbered) {
            const pos = $from.before()
            state.tr
              .delete(range.from, range.to)
              .setNodeMarkup(pos, headingType, { ...$from.parent.attrs, level })
            return
          }

          return null
        },
      }),
      new InputRule({
        find: /^(\d+)[.)]\s$/,
        handler: ({ state, range }) => {
          const { $from } = state.selection
          if (
            $from.parent.type.name !== 'heading' ||
            $from.depth !== 1 ||
            $from.parent.attrs.numbered ||
            isMarkdownEditor(this.editor)
          )
            return null
          const pos = $from.before()
          state.tr
            .delete(range.from, range.to)
            .setNodeMarkup(pos, undefined, { ...$from.parent.attrs, numbered: true })
        },
      }),
    ]
  },
  addKeyboardShortcuts() {
    return {
      Backspace: () => {
        const { $from, empty } = this.editor.state.selection
        if (
          !empty ||
          $from.parentOffset !== 0 ||
          $from.parent.type.name !== 'heading' ||
          !$from.parent.attrs.numbered
        )
          return false
        this.editor.view.dispatch(
          this.editor.state.tr.setNodeMarkup($from.before(), undefined, {
            ...$from.parent.attrs,
            numbered: false,
            numberStart: null,
          }),
        )
        return true
      },
    }
  },
  addProseMirrorPlugins() {
    return [
      new Plugin<DecorationSet>({
        key: numbersKey,
        state: {
          init: (_config, state) => numberDecorations(state.doc),
          apply: (tr, previous) => {
            if (!tr.docChanged) return previous
            return onlyInlineTextChanges(tr)
              ? previous.map(tr.mapping, tr.doc)
              : numberDecorations(tr.doc)
          },
        },
        props: { decorations: (state) => numbersKey.getState(state) },
      }),
    ]
  },
})
