import { expect, it, vi } from 'vitest'
import { Editor } from '@tiptap/core'
import { closeHistory, redoDepth } from '@tiptap/pm/history'
import { AllSelection, NodeSelection, Selection, TextSelection } from '@tiptap/pm/state'
import { writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { CellSelection, findTable, handlePaste, selectionCell } from '@tiptap/pm/tables'
import { setBodyTagContext } from '../../src/editor/bodyTags'
import { writingExtensions } from '../../src/editor/extensions'

/**
 * Runs random edits through the current editor and records every result, so the
 * native editor can be checked against real behavior rather than a description.
 *
 * STASH_FIXTURE_CASES, STASH_FIXTURE_SEED and STASH_FIXTURE_OUT produce a larger
 * private run without changing the committed file.
 */
const cases = Number(process.env.STASH_FIXTURE_CASES ?? 150)
const seed = Number(process.env.STASH_FIXTURE_SEED ?? 20261223)
const out = process.env.STASH_FIXTURE_OUT ?? resolve('fixtures/editor/edits.json')
const typingOut = process.env.STASH_TYPING_OUT ?? resolve('fixtures/editor/typing.json')
const tablesOut = process.env.STASH_TABLES_OUT ?? resolve('fixtures/editor/tables.json')
const wordsOut = process.env.STASH_WORDS_OUT ?? resolve('fixtures/editor/words.json')

Element.prototype.scrollIntoView = vi.fn()
Range.prototype.getClientRects = () => [] as unknown as DOMRectList
Range.prototype.getBoundingClientRect = () => new DOMRect()

function random(seed: number) {
  let a = seed >>> 0
  const next = () => {
    a = (a + 0x6d2b79f5) >>> 0
    let t = a
    t = Math.imul(t ^ (t >>> 15), t | 1)
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
  const int = (n: number) => Math.floor(next() * n)
  const pick = <T>(list: readonly T[]) => list[int(list.length)]
  return { next, int, pick, chance: (p: number) => next() < p }
}
type Random = ReturnType<typeof random>

const words = ['alpha', 'beta', 'gamma', 'delta', 'echo', 'naïve', '日本', '🙂', 'one two']
const simpleMarks = ['bold', 'italic', 'strike', 'underline', 'code', 'subscript', 'superscript']

function inline(r: Random): any[] {
  if (r.chance(0.22)) return []
  return Array.from({ length: 1 + r.int(3) }, () => {
    if (r.chance(0.07)) return { type: 'hardBreak' }
    if (r.chance(0.05)) return { type: 'inlineCheckbox', attrs: { checked: r.chance(0.5) } }
    const marks = simpleMarks.filter(() => r.chance(0.1)).map((type) => ({ type }) as any)
    if (r.chance(0.08)) marks.push({ type: 'link', attrs: { href: 'https://example.com' } })
    if (r.chance(0.08)) marks.push({ type: 'highlight', attrs: { color: '#ffee88' } })
    return { type: 'text', text: r.pick(words) + (r.chance(0.3) ? ' ' : ''), marks }
  })
}
const paragraph = (r: Random) => ({
  type: 'paragraph',
  ...(r.chance(0.08) ? { attrs: { textAlign: 'center' } } : {}),
  content: inline(r),
})
function list(r: Random, depth: number): any {
  return {
    type: 'mixedList',
    attrs: { start: r.chance(0.15) ? 2 + r.int(6) : 1 },
    content: Array.from({ length: 1 + r.int(3) }, () => {
      const kind = r.pick(['bullet', 'number', 'task'])
      const checked = kind === 'task' && r.chance(0.3)
      return {
        type: 'mixedListItem',
        attrs: { kind, checked, doing: kind === 'task' && !checked && r.chance(0.2) },
        content: [
          paragraph(r),
          ...(r.chance(0.12) ? [paragraph(r)] : []),
          ...(depth < 3 && r.chance(0.4) ? [list(r, depth + 1)] : []),
          ...(r.chance(0.05) ? [block(r, depth + 1)] : []),
        ],
      }
    }),
  }
}
function block(r: Random, depth: number): any {
  const n = r.next()
  if (n < 0.36) return paragraph(r)
  if (n < 0.5) return { type: 'heading', attrs: { level: 1 + r.int(3) }, content: inline(r) }
  if (n < 0.8) return list(r, depth)
  if (n < 0.88 && depth < 3)
    return {
      type: 'blockquote',
      content: Array.from({ length: 1 + r.int(2) }, () => block(r, depth + 1)),
    }
  if (n < 0.93)
    return {
      type: 'codeBlock',
      content: r.chance(0.8) ? [{ type: 'text', text: 'let a\n\tb' }] : [],
    }
  if (n < 0.97) return { type: 'horizontalRule' }
  if (depth < 1)
    return {
      type: 'collapsible',
      attrs: { collapsed: false },
      content: [
        { type: 'collapsibleHeader', content: [paragraph(r)] },
        { type: 'collapsibleBody', content: [block(r, 2)] },
      ],
    }
  return paragraph(r)
}

const press = (e: Editor, key: string, extra: KeyboardEventInit = {}) =>
  !!e.view.someProp('handleKeyDown', (f) =>
    f(e.view, new KeyboardEvent('keydown', { key, ...extra })),
  )
const graphemes = new Intl.Segmenter('en', { granularity: 'grapheme' })

/** Deletes one character when no key binding handles it, which the browser does natively. */
function nativeDelete(e: Editor, dir: -1 | 1) {
  const { selection } = e.state
  if (!(selection instanceof TextSelection) || !selection.empty) return
  const { $from } = selection
  const node = dir < 0 ? $from.nodeBefore : $from.nodeAfter
  if (!node || !$from.parent.inlineContent) return
  let size = node.nodeSize
  if (node.isText) {
    const parts = [...graphemes.segment(node.text!)]
    size = (dir < 0 ? parts.at(-1)! : parts[0]).segment.length
  }
  e.view.dispatch(
    dir < 0
      ? e.state.tr.delete($from.pos - size, $from.pos)
      : e.state.tr.delete($from.pos, $from.pos + size),
  )
}

let skippedEmptyUndo = false
/**
 * Toggling a mark at the caret leaves an empty entry in the current editor's undo
 * history, which then costs one undo that changes nothing. The native editor skips those.
 */
function travel(e: Editor, dir: 'undo' | 'redo') {
  const { doc, selection } = e.state
  while (e.commands[dir]()) {
    if (!e.state.doc.eq(doc)) return
    skippedEmptyUndo = true
  }
  if (!e.state.selection.eq(selection)) e.view.dispatch(e.state.tr.setSelection(selection))
}

const operations: Record<string, (e: Editor) => void> = {
  enter: (e) => void press(e, 'Enter'),
  backspace: (e) => void (press(e, 'Backspace') || nativeDelete(e, -1)),
  delete: (e) => void (press(e, 'Delete') || nativeDelete(e, 1)),
  tab: (e) => void press(e, 'Tab'),
  shiftTab: (e) => void press(e, 'Tab', { shiftKey: true }),
  shiftEnter: (e) => void press(e, 'Enter', { shiftKey: true }),
  type: (e) => e.view.dispatch(e.state.tr.insertText('zed')),
  undo: (e) => travel(e, 'undo'),
  redo: (e) => travel(e, 'redo'),
  bullet: (e) => void e.commands.toggleListKind('bullet'),
  number: (e) => void e.commands.toggleListKind('number'),
  task: (e) => void e.commands.toggleListKind('task'),
  heading1: (e) => void e.commands.toggleHeading({ level: 1 }),
  heading2: (e) => void e.commands.toggleHeading({ level: 2 }),
  paragraph: (e) => void e.commands.setParagraph(),
  quote: (e) => void e.commands.toggleBlockquote(),
  bold: (e) => void e.commands.toggleBold(),
  italic: (e) => void e.commands.toggleItalic(),
  code: (e) => void e.commands.toggleCode(),
}
// Repeats weight the common keys.
const weighted = [
  ...['enter', 'enter', 'enter', 'enter', 'backspace', 'backspace', 'backspace', 'backspace'],
  ...['delete', 'delete', 'tab', 'tab', 'shiftTab', 'shiftTab', 'type', 'type', 'undo', 'redo'],
  ...Object.keys(operations),
]

/**
 * Faults in the current editor that the native editor does not copy. A case ends
 * before one of these, because there is no correct result to record.
 */
function hitsKnownFault(e: Editor, op: string) {
  // The empty entries skipped above also changed the caret and formatting for later edits.
  if (skippedEmptyUndo) return true
  const { $from, $to, empty } = e.state.selection
  // A table inserted where text is formatted leaves a blank line above it.
  if (op === 'insertTable')
    return !!(e.state.storedMarks ?? $from.marksAcross($to) ?? $from.marks()).length
  if (e.state.selection instanceof CellSelection) {
    const { selection } = e.state
    // Tab with the last column selected adds two rows and does not move.
    if (op === 'tab' && selection.isColSelection()) return true
    // Text styles leave lists and quotes in place when several cells are selected.
    if (op === 'paragraph' || op.startsWith('heading')) return true
    // Nothing is colored when the last of the selected cells already has the color.
    if (op === 'cellColor') return selectionCell(e.state).nodeAfter!.attrs.backgroundColor !== null
  }
  const table = findTable($from)?.node
  if (table) {
    const cells: any[] = []
    table.descendants((node) => {
      if (/cell/.test(node.type.spec.tableRole ?? '')) cells.push(node.attrs)
    })
    // Adding a row next to a wide merged cell loses track of the columns after it.
    if (op.startsWith('row') && cells.some((a) => a.colspan > 1 && a.rowspan > 1)) return true
    // Pasting over the edge of a tall merged cell puts the cut off part in the wrong place.
    if (op === 'paste' && cells.some((a) => a.rowspan > 1)) return true
  }
  // After a list that ends with a divider, Backspace also removes the divider.
  if (op === 'backspace' && empty && !$from.parentOffset && $from.depth === 1) {
    let last = $from.doc.resolve($from.before()).nodeBefore
    if (last?.type.name === 'mixedList') {
      while (last?.lastChild) last = last.lastChild
      if (last?.type.name === 'horizontalRule') return true
    }
  }
  // Enter after a lone # in a list makes a heading instead of a new item.
  if (op === 'enter' && empty && $from.node(-1)?.type.name === 'mixedListItem')
    if (/^#{1,6}$/.test($from.parent.textBetween(0, $from.parentOffset))) return true
  const indent = op === 'tab' || op === 'shiftTab'
  const parent = $from.parent
  // Indenting a selection that runs past a code block flattens every block in it into code.
  if (indent && !$from.sameParent($to) && (parent.type.spec.code || e.isActive('codeBlock')))
    return true
  // Undoing back to an empty note while everything is selected also resets its block type.
  if ((op === 'undo' || op === 'redo') && !empty)
    return (
      $from.pos <= Selection.atStart(e.state.doc).from && $to.pos >= Selection.atEnd(e.state.doc).to
    )
  // From an empty first line of code, the second line is outdented instead.
  if (op === 'shiftTab' && parent.type.spec.code)
    return !$from.parentOffset && parent.textContent.startsWith('\n')
  // After a tab and a line break, the break is deleted instead of the tab.
  if (op === 'shiftTab') return !!$from.nodeBefore && !$from.nodeBefore.isText
  // Leaving a list from a line that holds only a line break leaves the item half lifted.
  if (op === 'enter' && empty && parent.childCount && $from.depth > 1)
    return $from.node(-1).type.name === 'mixedListItem' && !parent.textContent.trim()
  // Turning one format off at the caret also drops the others waiting for the next typed text.
  return empty && !!e.state.storedMarks && ['bold', 'italic', 'code'].includes(op)
}

const selectionOf = (e: Editor) => {
  const s = e.state.selection
  if (s instanceof NodeSelection) return { node: s.from }
  if (s instanceof AllSelection) return { all: true }
  if (s instanceof CellSelection)
    return { anchorCell: s.$anchorCell.pos, headCell: s.$headCell.pos }
  return { anchor: s.anchor, head: s.head }
}

it('writes edits.json', () => {
  const r = random(seed)
  const recorded: any[] = []
  const failures = new Map<string, number>()
  for (let index = 0; index < cases; index++) {
    const doc = { type: 'doc', content: Array.from({ length: 1 + r.int(4) }, () => block(r, 0)) }
    const e = new Editor({ extensions: writingExtensions, content: doc })
    e.state.doc.check()
    const steps: any[] = []
    skippedEmptyUndo = false
    const start = e.getJSON()
    for (let i = 0; i < 8; i++) {
      if (i === 0 || r.chance(0.35)) {
        const spots: number[] = []
        e.state.doc.descendants((node, pos) => {
          if (!node.isTextblock) return
          // Block edges are where behavior differs, so choose them more often.
          spots.push(pos + 1, pos + 1 + node.content.size, pos + 1 + node.content.size)
          let offset = 0
          node.forEach((child) => {
            if (child.isText)
              for (const part of graphemes.segment(child.text!))
                spots.push(pos + 1 + offset + part.index)
            offset += child.nodeSize
          })
        })
        if (!spots.length) break // Nothing but dividers.
        const anchor = r.pick(spots)
        const head = r.chance(0.3) ? r.pick(spots) : anchor
        e.view.dispatch(e.state.tr.setSelection(TextSelection.create(e.state.doc, anchor, head)))
        steps.push({ select: selectionOf(e) })
      }
      const op = r.pick(weighted)
      if (hitsKnownFault(e, op)) break
      e.view.dispatch(closeHistory(e.state.tr))
      const before = e.state.doc
      const redos = redoDepth(e.state)
      try {
        operations[op](e)
        e.state.doc.check()
      } catch (error) {
        // The current editor fails here, so there is no correct result to record.
        const key = `${op}: ${(error as Error).message}`
        failures.set(key, (failures.get(key) ?? 0) + 1)
        break
      }
      // A command that changes nothing still discards what could be redone.
      if (op !== 'redo' && e.state.doc.eq(before) && redoDepth(e.state) < redos) break
      steps.push({
        op,
        ...(e.state.doc.eq(before) ? {} : { doc: e.getJSON() }),
        selection: selectionOf(e),
      })
    }
    recorded.push({ doc: start, steps })
    e.destroy()
  }
  if (failures.size) console.log('Current editor failures', Object.fromEntries(failures))
  expect(recorded).toHaveLength(cases)
  writeFileSync(out, '[\n' + recorded.map((c) => JSON.stringify(c)).join(',\n') + '\n]\n')
})

/** Text that completes a shortcut, and text that nearly does. */
const snippets = [
  ...[
    '- ',
    '+ ',
    '* ',
    '1. ',
    '3) ',
    '[] ',
    '[ ] ',
    '[x] ',
    '[/] ',
    '# ',
    '## ',
    '#### ',
    '> ',
    '``` ',
    '~~~ ',
  ],
  ...[
    '```swift ',
    '---',
    '*** ',
    '___ ',
    '**bold**',
    '__bold__',
    '*it*',
    '_it_',
    '~~old~~',
    '==mark==',
    '`code`',
  ],
  ...[
    '** no **',
    '***x***',
    '"hi"',
    "it's",
    "'a'",
    '--',
    '...',
    '->',
    '<-',
    '(c)',
    '(tm)',
    '1/2 ',
    '3/4 ',
  ],
  ...[
    '+/-',
    '!=',
    '<<',
    '>>',
    '2x3',
    '4 * 5',
    'x^2',
    'word ',
    ' ',
    'a',
    '- - ',
    '1. 2. ',
    '**a *b* c**',
  ],
]
/** Runs a key the way the browser reports typed text. */
function typeKey(e: Editor, text: string) {
  const { from, to } = e.state.selection
  const insert = () => e.state.tr.insertText(text, from, to)
  if (!e.view.someProp('handleTextInput', (f) => f(e.view, from, to, text, insert)))
    e.view.dispatch(insert())
}

it('writes typing.json', () => {
  const r = random(seed + 1)
  const recorded: any[] = []
  const failures = new Map<string, number>()
  for (let index = 0; index < cases; index++) {
    const doc = { type: 'doc', content: Array.from({ length: 1 + r.int(3) }, () => block(r, 0)) }
    const e = new Editor({ extensions: writingExtensions, content: doc })
    skippedEmptyUndo = false
    const start = e.getJSON()
    const steps: any[] = []
    const ends: number[] = []
    e.state.doc.descendants((node, pos) => {
      // Shortcuts mostly apply at the start of a line, so choose it more often.
      if (node.isTextblock) ends.push(pos + 1, pos + 1, pos + 1 + node.content.size)
    })
    const at = ends.length ? r.pick(ends) : 0
    if (!ends.length) continue
    e.view.dispatch(e.state.tr.setSelection(TextSelection.create(e.state.doc, at)))
    steps.push({ select: selectionOf(e) })
    const run = (op: string, edit: () => void) => {
      const { $from } = e.state.selection
      // Writing a #tag has its own rules, recorded in words.json.
      if (/#\S*$/.test($from.parent.textBetween(0, $from.parentOffset)) && !/^key:[# ]$/.test(op))
        return false
      // The browser places the caret itself when typing replaces a selected block.
      if (op.startsWith('key:') && e.state.selection instanceof NodeSelection) return false
      e.view.dispatch(closeHistory(e.state.tr))
      const before = e.state.doc
      try {
        edit()
        e.state.doc.check()
      } catch (error) {
        const key = `${op}: ${(error as Error).message}`
        failures.set(key, (failures.get(key) ?? 0) + 1)
        return false
      }
      const doc = e.state.doc.eq(before) ? {} : { doc: e.getJSON() }
      steps.push({ op, ...doc, selection: selectionOf(e) })
      return true
    }
    let afterEnter = false
    for (let i = 0; i < 3; i++) {
      if (![...r.pick(snippets)].every((key) => run(`key:${key}`, () => typeKey(e, key)))) break
      afterEnter = false
      const op = r.pick(['backspace', 'backspace', 'undo', 'redo', 'enter', '', ''])
      if (!op) continue
      if (hitsKnownFault(e, op)) break
      // Backspace after a shortcut finished with Enter types a stray line break.
      if (op === 'backspace' && afterEnter) break
      if (!run(op, () => operations[op](e))) break
      afterEnter = op === 'enter'
    }
    recorded.push({ doc: start, steps })
    e.destroy()
  }
  if (failures.size) console.log('Current editor failures', Object.fromEntries(failures))
  writeFileSync(typingOut, '[\n' + recorded.map((c) => JSON.stringify(c)).join(',\n') + '\n]\n')
})

/** A table with merged cells, header cells, column widths and mixed cell content. */
function table(r: Random): any {
  const rows = 1 + r.int(4)
  const cols = 1 + r.int(4)
  const taken = new Set<string>()
  const widths = Array.from({ length: cols }, () => (r.chance(0.2) ? 60 + r.int(100) : 0))
  const header = r.chance(0.5)
  const content = Array.from({ length: rows }, (_, row) => {
    const cells: any[] = []
    for (let col = 0; col < cols; col++) {
      if (taken.has(`${row},${col}`)) continue
      let colspan = r.chance(0.15) ? 1 + r.int(cols - col) : 1
      for (let c = 1; c < colspan; c++) if (taken.has(`${row},${col + c}`)) colspan = c
      const rowspan = r.chance(0.15) ? 1 + r.int(rows - row) : 1
      for (let y = 0; y < rowspan; y++)
        for (let x = 0; x < colspan; x++) taken.add(`${row + y},${col + x}`)
      const own = widths.slice(col, col + colspan)
      cells.push({
        type: header && !row ? 'tableHeader' : 'tableCell',
        attrs: {
          colspan,
          rowspan,
          colwidth: own.some(Boolean) ? own : null,
          backgroundColor: r.chance(0.1) ? '#ffeecc' : null,
        },
        content: [
          r.chance(0.12) ? list(r, 3) : paragraph(r),
          ...(r.chance(0.1) ? [paragraph(r)] : []),
        ],
      })
    }
    return { type: 'tableRow', content: cells }
  })
  return { type: 'table', content }
}
const tableOperations: Record<string, (e: Editor) => void> = {
  rowBefore: (e) => void e.commands.addRowBefore(),
  rowAfter: (e) => void e.commands.addRowAfter(),
  columnBefore: (e) => void e.commands.addColumnBefore(),
  columnAfter: (e) => void e.commands.addColumnAfter(),
  deleteRow: (e) => void e.commands.deleteRow(),
  deleteColumn: (e) => void e.commands.deleteColumn(),
  deleteTable: (e) => void e.commands.deleteTable(),
  mergeCells: (e) => void e.commands.mergeCells(),
  splitCell: (e) => void e.commands.splitCell(),
  headerRow: (e) => void e.commands.toggleHeaderRow(),
  headerColumn: (e) => void e.commands.toggleHeaderColumn(),
  headerCell: (e) => void e.commands.toggleHeaderCell(),
  cellColor: (e) => void e.commands.setCellAttribute('backgroundColor', '#ddeeff'),
  insertTable: (e) => void e.commands.insertTable({ rows: 2, cols: 3, withHeaderRow: true }),
}
const cellAt = (e: Editor, pos: number) => {
  const $pos = e.state.doc.resolve(pos)
  for (let d = $pos.depth; d > 0; d--)
    if (/cell/.test($pos.node(d).type.spec.tableRole ?? ''))
      return { pos: $pos.before(d), table: $pos.before(d - 2) }
  return null
}

/** The text of every cell in the note except the one that holds the caret. */
const otherCells = (e: Editor) => {
  const { selection, doc } = e.state
  const own = selection instanceof CellSelection ? null : cellAt(e, selection.from)
  if (!own) return null
  const cells: string[] = []
  doc.descendants((node, pos) => {
    if (
      /cell/.test(node.type.spec.tableRole ?? '') &&
      doc.resolve(pos).depth === doc.resolve(own.pos).depth
    )
      cells.push(pos === own.pos ? '' : JSON.stringify(node))
  })
  return cells.join()
}

it('writes tables.json', () => {
  const r = random(seed + 2)
  const recorded: any[] = []
  const failures = new Map<string, number>()
  const names = Object.keys(tableOperations)
  for (let index = 0; index < cases; index++) {
    const content = [
      ...(r.chance(0.6) ? [block(r, 1)] : []),
      table(r),
      ...(r.chance(0.6) ? [block(r, 1)] : []),
      ...(r.chance(0.2) ? [table(r)] : []),
    ]
    const e = new Editor({ extensions: writingExtensions, content: { type: 'doc', content } })
    e.state.doc.check()
    skippedEmptyUndo = false
    const start = e.getJSON()
    const steps: any[] = []
    let copied: any = null
    for (let i = 0; i < 8; i++) {
      if (i === 0 || r.chance(0.5)) {
        const spots: number[] = []
        e.state.doc.descendants((node, pos) => {
          if (!node.isTextblock) return
          const ends = [pos + 1, pos + 1 + node.content.size]
          spots.push(...ends)
          // Most edits should happen inside tables.
          if (cellAt(e, pos + 1)) spots.push(...ends, ...ends)
        })
        const anchor = r.pick(spots)
        const head = r.chance(0.5) ? r.pick(spots) : anchor
        const from = cellAt(e, anchor)
        const to = cellAt(e, head)
        const selection =
          from && to && from.table === to.table && from.pos !== to.pos
            ? CellSelection.create(e.state.doc, from.pos, to.pos)
            : // Text cannot be selected from inside a cell to outside it.
              TextSelection.create(e.state.doc, anchor, from?.pos === to?.pos ? head : anchor)
        e.view.dispatch(e.state.tr.setSelection(selection))
        steps.push({ select: selectionOf(e) })
      }
      const op = r.pick([...names, ...names, 'copy', 'copy', 'paste', 'paste', ...weighted])
      if (hitsKnownFault(e, op)) break
      if (op === 'copy') {
        copied = e.state.selection.content()
        continue
      }
      if (op === 'paste' && !copied) continue
      e.view.dispatch(closeHistory(e.state.tr))
      const before = e.state.doc
      const redos = redoDepth(e.state)
      const others = otherCells(e)
      try {
        if (op === 'paste') {
          if (!handlePaste(e.view, new Event('paste') as ClipboardEvent, copied))
            e.view.dispatch(e.state.tr.replaceSelection(copied))
        } else (operations[op] ?? tableOperations[op])(e)
        e.state.doc.check()
      } catch (error) {
        const key = `${op}: ${(error as Error).message}`
        failures.set(key, (failures.get(key) ?? 0) + 1)
        break
      }
      if (op !== 'redo' && e.state.doc.eq(before) && redoDepth(e.state) < redos) break
      // Enter in a list can split the cell.
      if (['enter', 'backspace'].includes(op) && others !== null && otherCells(e) !== others) break
      steps.push({
        op,
        ...(op === 'paste' ? { slice: { openStart: 0, openEnd: 0, ...copied.toJSON() } } : {}),
        ...(e.state.doc.eq(before) ? {} : { doc: e.getJSON() }),
        selection: selectionOf(e),
      })
    }
    recorded.push({ doc: start, steps })
    e.destroy()
  }
  if (failures.size) console.log('Current editor failures', Object.fromEntries(failures))
  writeFileSync(tablesOut, '[\n' + recorded.map((c) => JSON.stringify(c)).join(',\n') + '\n]\n')
})

const typedWords = [
  ...[
    '#gar',
    '#garden',
    '#Garden',
    '#new',
    '#two_words',
    '#a--b',
    '#x.',
    'a#b',
    '##',
    '#**b**',
    '#',
  ],
  ...['https://example.com', 'example.com', 'me@example.com', '(example.com)', 'https://a.dev/b.'],
  ...['x', 's', ' ', ' ', ' ', '. ', 'word ', '- ', '# '],
]
/** Writing tags and addresses, and editing text that has them. */
it('writes words.json', () => {
  const r = random(seed + 3)
  const recorded: any[] = []
  const failures = new Map<string, number>()
  const tags = ['garden', 'gardening', 'two_words']
  const marked = (text: string, mark: any) => {
    const at = r.chance(0.3) ? 1 + r.int(text.length - 1) : text.length
    return [text.slice(0, at), text.slice(at)].filter(Boolean).map((part, index) => ({
      type: 'text',
      text: part,
      marks: index ? [mark, { type: 'bold' }] : [mark],
    }))
  }
  const tagged = () => {
    const tag = r.pick(tags)
    const text = '#' + (r.chance(0.3) ? tag.toUpperCase() : tag)
    return marked(text, { type: 'bodyTag', attrs: { tag } })
  }
  const linked = () => {
    const mark = { type: 'link', attrs: { href: 'https://example.com' } }
    return marked(r.pick(['here', 'https://example.com']), mark)
  }
  const line = (): any => ({
    type: 'paragraph',
    content: [
      ...(r.chance(0.6) ? [{ type: 'text', text: 'one ' }] : []),
      ...(r.chance(0.5) ? tagged() : []),
      ...(r.chance(0.5) ? [{ type: 'text', text: r.pick([' ', ' two ', ', ']) }] : []),
      ...(r.chance(0.4) ? linked() : []),
      ...(r.chance(0.3) ? [{ type: 'text', text: ' three' }] : []),
      ...(r.chance(0.2) ? tagged() : []),
    ],
  })
  const part = () =>
    r.chance(0.6)
      ? line()
      : r.chance(0.5)
        ? {
            type: 'mixedList',
            attrs: { start: 1 },
            content: [1, 2].map(() => ({
              type: 'mixedListItem',
              attrs: { kind: 'bullet' },
              content: [line()],
            })),
          }
        : block(r, 1)
  for (let index = 0; index < cases / 3; index++) {
    const doc = { type: 'doc', content: Array.from({ length: 1 + r.int(3) }, part) }
    const e = new Editor({ extensions: writingExtensions, content: doc })
    e.state.doc.check()
    e.view.coordsAtPos = () => ({ left: 0, right: 0, top: 0, bottom: 0 })
    setBodyTagContext(e, { open: () => {}, tags: () => tags })
    skippedEmptyUndo = false
    const start = e.getJSON()
    const steps: any[] = []
    const isOffered = () =>
      document.querySelector<HTMLElement>('.body-tag-menu:not([hidden])') !== null
    const run = (op: string, edit: () => string | void) => {
      if (op.startsWith('key:') && e.state.selection instanceof NodeSelection) return false
      // Choosing a tag also replaces the line break, checkbox or mention that touches it.
      const { parent } = e.state.selection.$from
      if (/#\S*\ufffc/.test(parent.textBetween(0, parent.content.size, '', '\ufffc'))) return false
      if (!op.startsWith('key:') && hitsKnownFault(e, op)) return false
      e.view.dispatch(closeHistory(e.state.tr))
      const before = e.state.doc
      try {
        op = edit() ?? op
        // Words such as #a#b are offered, but choosing one does nothing.
        if (op === 'tag:undefined') return false
        e.state.doc.check()
      } catch (error) {
        const key = `${op}: ${(error as Error).message}`
        failures.set(key, (failures.get(key) ?? 0) + 1)
        return false
      }
      steps.push({
        op,
        ...(e.state.doc.eq(before) ? {} : { doc: e.getJSON() }),
        selection: selectionOf(e),
      })
      return true
    }
    for (let i = 0; i < 6; i++) {
      if (i === 0 || r.chance(0.35)) {
        const spots: number[] = []
        e.state.doc.descendants((node, pos) => {
          if (node.isTextblock)
            for (let at = 0; at <= node.content.size; at++)
              if (!/^[\udc00-\udfff]/.test(node.textBetween(at, node.content.size)))
                spots.push(pos + 1 + at)
        })
        if (!spots.length) break
        const anchor = r.pick(spots)
        const head = r.chance(0.25) ? r.pick(spots) : anchor
        e.view.dispatch(e.state.tr.setSelection(TextSelection.create(e.state.doc, anchor, head)))
        steps.push({ select: selectionOf(e) })
      }
      if (![...r.pick(typedWords)].every((key) => run(`key:${key}`, () => typeKey(e, key)))) break
      if (isOffered()) {
        if (r.chance(0.6)) {
          const choose = () => {
            press(e, 'Enter')
            const marks = e.state.selection.$from.nodeBefore?.marks
            return `tag:${marks?.find((mark) => mark.type.name === 'bodyTag')?.attrs.tag}`
          }
          if (!run('tag', choose)) break
        } else press(e, 'Escape')
      }
      const op = r.pick([
        'backspace',
        'delete',
        'enter',
        'undo',
        'redo',
        'type',
        'bold',
        '',
        '',
        '',
      ])
      if (op && !run(op, () => operations[op](e))) break
    }
    recorded.push({ doc: start, steps })
    e.destroy()
  }
  if (failures.size) console.log('Current editor failures', Object.fromEntries(failures))
  writeFileSync(wordsOut, '[\n' + recorded.map((c) => JSON.stringify(c)).join(',\n') + '\n]\n')
})
