import { isPdfLink, parsePdfCitation } from '../pdf/citations'
import {
  Extension,
  combineTransactionSteps,
  findChildrenInRange,
  getChangedRanges,
  getMarkRange,
  type ChainedCommands,
  type Editor,
} from '@tiptap/core'
import type { Mark } from '@tiptap/pm/model'
import {
  Plugin,
  PluginKey,
  TextSelection,
  type Selection,
  type SelectionBookmark,
  type Transaction,
} from '@tiptap/pm/state'
import { ReplaceStep } from '@tiptap/pm/transform'

export interface LinkTarget {
  bookmark: SelectionBookmark
  title: string
  href: string
  titleEditable: boolean
  marks: readonly Mark[]
}

function inlineText(selection: Selection) {
  if (!selection.$from.sameParent(selection.$to) || !selection.$from.parent.isTextblock)
    return false
  let textOnly = true
  selection.content().content.descendants((node) => {
    if (node.isInline && !node.isText) textOnly = false
  })
  return textOnly
}

export function captureLinkTarget(editor: Editor, selection = editor.state.selection): LinkTarget {
  const range = getMarkRange(selection.$from, editor.schema.marks.link)
  if (range && selection.to <= range.to)
    selection = TextSelection.create(editor.state.doc, range.from, range.to)
  const href =
    selection.$from.parent
      .childAfter(selection.$from.parentOffset)
      .node?.marks.find((mark) => mark.type.name === 'link')?.attrs.href ?? ''
  return {
    bookmark: selection.getBookmark(),
    title: selection.$from.doc.textBetween(selection.from, selection.to, ' '),
    href,
    titleEditable: inlineText(selection),
    marks: selection.empty
      ? (editor.state.storedMarks ?? selection.$from.marks())
      : (selection.$from.nodeAfter?.marks ?? selection.$from.marks()),
  }
}

export function mapLinkTarget(target: LinkTarget | null, transaction: Transaction) {
  return target ? { ...target, bookmark: target.bookmark.map(transaction.mapping) } : null
}

export function validLinkAddress(href: string, markdown = false) {
  if (isPdfLink(href)) return !!parsePdfCitation(href)
  return markdown
    ? !!href && !/^(?!https?:|mailto:|upnote2:)[a-z][a-z0-9+.-]*:/i.test(href)
    : /^(https?:\/\/|mailto:)/i.test(href)
}

export function applyLink(
  chain: ChainedCommands,
  target: LinkTarget,
  title: string,
  href: string,
  markdown = false,
) {
  return chain.command(({ tr, state, dispatch, editor }) => {
    if (!editor.isEditable || !validLinkAddress(href, markdown)) return false
    const selection = target.bookmark.map(tr.mapping).resolve(tr.doc)
    const { from, to } = selection
    const rename = target.titleEditable && inlineText(selection) && title !== target.title
    if (!dispatch) return true
    tr.setSelection(selection)
    if (selection.empty || rename) {
      const label = title || href
      const marks = target.marks.filter((mark) => mark.type.name !== 'link')
      marks.push(state.schema.marks.link.create({ href }))
      tr.replaceWith(from, to, state.schema.text(label, marks))
      tr.setSelection(TextSelection.create(tr.doc, from + label.length))
    } else tr.addMark(from, to, state.schema.marks.link.create({ href }))
    tr.scrollIntoView()
    return true
  })
}

export function removeLink(chain: ChainedCommands, target: LinkTarget) {
  return chain.command(({ tr, state, dispatch, editor }) => {
    if (!editor.isEditable) return false
    const selection = target.bookmark.map(tr.mapping).resolve(tr.doc)
    if (dispatch) {
      tr.setSelection(selection)
      tr.removeMark(selection.from, selection.to, state.schema.marks.link)
    }
    return true
  })
}

function extractTrailingPunctuationLink(word: string) {
  let end = word.length
  while (end > 0 && /[.,;:!?]/.test(word[end - 1])) end--
  if (end === word.length) return null
  let start = 0
  if (
    (word[start] === '(' && word[end - 1] === ')') ||
    (word[start] === '[' && word[end - 1] === ']') ||
    (word[start] === '"' && word[end - 1] === '"') ||
    (word[start] === "'" && word[end - 1] === "'")
  ) {
    start++
    end--
    while (end > start && /[.,;:!?]/.test(word[end - 1])) end--
  }
  const candidate = word.slice(start, end)
  if (!/^https?:\/\/[^\s<>"{}|\\^`[\]]+$/i.test(candidate)) return null
  try {
    const parsed = new URL(candidate)
    if (!parsed.hostname || (!parsed.hostname.includes('.') && parsed.hostname !== 'localhost'))
      return null
  } catch {
    return null
  }
  return { start, end, href: candidate }
}

export const AutoLinkPunctuation = Extension.create({
  name: 'autoLinkPunctuation',
  addProseMirrorPlugins() {
    return [
      new Plugin({
        key: new PluginKey('autoLinkPunctuation'),
        appendTransaction(transactions, oldState, newState) {
          const linkType = newState.schema.marks.link
          if (!linkType) return null
          const preventAutolink = transactions.some((transaction) =>
            transaction.getMeta('preventAutolink'),
          )
          if (preventAutolink) return null
          // Plain non-whitespace inline edits can never complete a URL boundary.
          let mayTrigger = false
          for (const transaction of transactions) {
            if (!transaction.docChanged) continue
            for (const step of transaction.steps) {
              if (!(step instanceof ReplaceStep) || step.slice.openStart || step.slice.openEnd) {
                mayTrigger = true
                break
              }
              const content = step.slice.content
              if (content.childCount === 0) continue
              const last = content.lastChild!
              if (!last.isText || /\s/.test(last.text!)) {
                mayTrigger = true
                break
              }
            }
            if (mayTrigger) break
          }
          if (!mayTrigger || oldState.doc.eq(newState.doc)) return null
          const { tr } = newState
          const transform = combineTransactionSteps(oldState.doc, [...transactions])
          for (const { newRange } of getChangedRanges(transform)) {
            const blocks = findChildrenInRange(
              newState.doc,
              newRange,
              (node) => node.isTextblock,
            )
            if (!blocks.length) continue
            const textBlock = blocks[0]
            if (textBlock.node.type.spec.code) continue
            let textBeforeWhitespace: string
            if (blocks.length > 1) {
              textBeforeWhitespace = newState.doc.textBetween(
                textBlock.pos + 1,
                textBlock.pos + textBlock.node.nodeSize - 1,
                undefined,
                ' ',
              )
            } else {
              const endText = newState.doc.textBetween(newRange.from, newRange.to, ' ', ' ')
              if (!/\s$/.test(endText)) continue
              textBeforeWhitespace = newState.doc.textBetween(
                textBlock.pos + 1,
                newRange.to,
                undefined,
                ' ',
              )
            }
            const trimmed = textBeforeWhitespace.replace(/\s+$/, '')
            if (!trimmed) continue
            const words = trimmed.split(/\s+/)
            const lastWord = words[words.length - 1]
            if (!lastWord) continue
            const match = extractTrailingPunctuationLink(lastWord)
            if (!match) continue
            const wordOffset = textBlock.pos + 1 + trimmed.length - lastWord.length
            const from = wordOffset + match.start
            const to = wordOffset + match.end
            if (
              newState.schema.marks.code &&
              newState.doc.rangeHasMark(from, to, newState.schema.marks.code)
            )
              continue
            if (newState.doc.rangeHasMark(from, to, linkType)) continue
            tr.addMark(from, to, linkType.create({ href: match.href }))
          }
          return tr.steps.length ? tr : null
        },
      }),
    ]
  },
})
