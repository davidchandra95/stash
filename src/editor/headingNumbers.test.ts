// @vitest-environment jsdom
import { afterEach, describe, expect, it } from 'vitest'
import { Editor, Extension } from '@tiptap/core'
import { writingExtensions } from './extensions'
import {
  headingNumberInfo,
  headingNumbers,
  setHeadingNumberStart,
} from './headingNumbers'
import { listItemNumberInfo, setListItemNumberStart } from './mixedLists'
import { runCommand } from './commands'
import { blockAt, turnBlockInto } from './blocks'
import { toolActive, toolbarTools } from '../components/writingToolbar'

const editors: Editor[] = []
const make = (content = '<p></p>', extra: Extension[] = []) => {
  const e = new Editor({ extensions: [...writingExtensions, ...extra], content })
  editors.push(e)
  return e
}
afterEach(() => editors.splice(0).forEach((e) => e.destroy()))

function typeWithSpace(e: Editor, prefix: string) {
  e.commands.insertContent(prefix)
  const handled = e.view.someProp('handleTextInput', (f) =>
    f(e.view, e.state.selection.from, e.state.selection.to, ' ', () => e.state.tr.insertText(' ')),
  )
  if (!handled) e.commands.insertContent(' ')
}

function key(e: Editor, k: string) {
  e.view.dom.dispatchEvent(new KeyboardEvent('keydown', { key: k, bubbles: true }))
}

describe('numbered headings and list interactions', () => {
  it('turns a numbered list item into a numbered heading when typing ### + space', () => {
    const e = make('<h3 data-numbered="true">One</h3><h3 data-numbered="true">Two</h3><p></p>')
    e.commands.focus('end')
    typeWithSpace(e, '1.')
    expect(e.isActive('mixedListItem', { kind: 'number' })).toBe(true)

    typeWithSpace(e, '###')
    expect(e.isActive('mixedListItem')).toBe(false)
    expect(e.isActive('heading', { level: 3, numbered: true })).toBe(true)
    expect([...headingNumbers(e.state.doc).values()]).toEqual(['1.', '2.', '3.'])
    expect(e.state.doc.lastChild?.textContent).toBe('')
  })

  it('numbers a heading when typing 1. + space, and leaves already-numbered headings intact', () => {
    const e = make('<p></p>')
    e.commands.focus('end')
    typeWithSpace(e, '###')
    expect(e.isActive('heading', { level: 3, numbered: false })).toBe(true)

    typeWithSpace(e, '1.')
    expect(e.isActive('heading', { level: 3, numbered: true })).toBe(true)
    expect(e.isActive('mixedListItem')).toBe(false)
    expect([...headingNumbers(e.state.doc).values()]).toEqual(['1.'])

    // Typing "1. " again inside an already-numbered heading must not destroy the heading.
    typeWithSpace(e, '1.')
    expect(e.isActive('heading', { level: 3, numbered: true })).toBe(true)
    expect(e.state.doc.firstChild?.textContent).toBe('1. ')
  })

  it('preserves numbering when changing heading level via markdown prefix or command', () => {
    const e = make('<h3 data-numbered="true">Title</h3>')
    e.commands.setTextSelection(1)
    typeWithSpace(e, '##')
    expect(e.state.doc.firstChild?.attrs).toMatchObject({ level: 2, numbered: true })
    expect(e.isActive('heading', { level: 2, numbered: true })).toBe(true)
    expect(e.state.doc.firstChild?.textContent).toBe('Title')

    expect(runCommand(e, 'h1')).toBe(true)
    expect(e.isActive('heading', { level: 1, numbered: true })).toBe(true)
  })

  it('unwraps a bullet item into an unnumbered heading when typing ### + space', () => {
    const e = make('<p></p>')
    e.commands.focus('end')
    typeWithSpace(e, '-')
    expect(e.isActive('mixedListItem', { kind: 'bullet' })).toBe(true)

    typeWithSpace(e, '###')
    expect(e.isActive('mixedListItem')).toBe(false)
    expect(e.isActive('heading', { level: 3, numbered: false })).toBe(true)
  })

  it('splits a numbered list cleanly when a middle item becomes a numbered heading', () => {
    const e = make(
      '<ol><li><p>First</p></li><li><p></p></li><li><p>Third</p></li></ol>',
    )
    let middle = 0
    e.state.doc.descendants((node, pos) => {
      if (node.type.name === 'paragraph' && !node.content.size) middle = pos + 1
    })
    e.commands.setTextSelection(middle)
    typeWithSpace(e, '###')
    expect(e.state.doc.content.content.slice(0, 3).map((n) => n.type.name)).toEqual([
      'mixedList',
      'heading',
      'mixedList',
    ])
    expect(e.state.doc.child(1).attrs).toMatchObject({ level: 3, numbered: true })
    expect(e.state.doc.child(2).attrs.start).toBe(3)
  })

  it('removes heading numbering on Backspace at the start of a numbered heading', () => {
    const e = make('<h3 data-numbered="true">Section</h3>')
    e.commands.setTextSelection(1)
    key(e, 'Backspace')
    expect(e.isActive('heading', { level: 3, numbered: false })).toBe(true)
    expect(e.state.doc.firstChild?.textContent).toBe('Section')
  })

  it('keeps numbering when converting a numbered list item to a heading via command or block menu', () => {
    const e = make('<ol><li><p>Alpha</p></li><li><p>Beta</p></li></ol>')
    e.commands.setTextSelection(3)
    expect(runCommand(e, 'h3')).toBe(true)
    expect(e.state.doc.firstChild?.type.name).toBe('heading')
    expect(e.state.doc.firstChild?.attrs).toMatchObject({ level: 3, numbered: true })

    let betaPos = 0
    e.state.doc.descendants((node, pos) => {
      if (node.isTextblock && node.textContent === 'Beta') betaPos = pos + 1
    })
    const block = blockAt(e.state.doc, betaPos)!
    expect(turnBlockInto(e, block, 'h2')).toBe(true)
    expect(e.state.doc.child(1).type.name).toBe('heading')
    expect(e.state.doc.child(1).attrs).toMatchObject({ level: 2, numbered: true })
  })

  it('toggles heading numbering when running the number command on a heading and reflects active state', () => {
    const e = make('<h3>Topic</h3>')
    e.commands.setTextSelection(2)
    const numberTool = toolbarTools.find((t) => t.id === 'number')!
    expect(toolActive(e, numberTool)).toBe(false)

    expect(runCommand(e, 'number')).toBe(true)
    expect(e.isActive('heading', { level: 3, numbered: true })).toBe(true)
    expect(toolActive(e, numberTool)).toBe(true)

    expect(runCommand(e, 'number')).toBe(true)
    expect(e.isActive('heading', { level: 3, numbered: false })).toBe(true)
    expect(toolActive(e, numberTool)).toBe(false)
  })

  it('does not number headings in markdown notes', () => {
    const e = make('<p></p>', [Extension.create({ name: 'markdownSource' })])
    e.commands.focus('end')
    typeWithSpace(e, '1.')
    typeWithSpace(e, '###')
    expect(e.isActive('heading', { level: 3, numbered: false })).toBe(true)
    expect(e.isActive('mixedListItem')).toBe(false)
  })

  it('restarts, customizes, and continues heading numbering across subsequent headings', () => {
    const e = make(
      '<h3 data-numbered="true">A</h3><h3 data-numbered="true">B</h3><h3 data-numbered="true">C</h3><h3 data-numbered="true">D</h3>',
    )
    const positions = [...headingNumbers(e.state.doc).keys()]
    expect([...headingNumbers(e.state.doc).values()]).toEqual(['1.', '2.', '3.', '4.'])

    // Heading C (index 2) is currently 3.: can restart, cannot continue.
    expect(headingNumberInfo(e.state.doc, positions[2])).toEqual({
      current: 3,
      canContinue: false,
      canRestart: true,
    })

    // Restart at 1 -> C becomes 1., D becomes 2.
    expect(setHeadingNumberStart(e, positions[2], 1)).toBe(true)
    expect([...headingNumbers(e.state.doc).values()]).toEqual(['1.', '2.', '1.', '2.'])
    expect(headingNumberInfo(e.state.doc, positions[2])).toEqual({
      current: 1,
      canContinue: true,
      canRestart: false,
    })

    // Customize to 7 -> C becomes 7., D becomes 8.
    expect(setHeadingNumberStart(e, positions[2], 7)).toBe(true)
    expect([...headingNumbers(e.state.doc).values()]).toEqual(['1.', '2.', '7.', '8.'])
    expect(headingNumberInfo(e.state.doc, positions[2])).toEqual({
      current: 7,
      canContinue: true,
      canRestart: true,
    })

    // Continue -> back to 3., 4.
    expect(setHeadingNumberStart(e, positions[2], null)).toBe(true)
    expect([...headingNumbers(e.state.doc).values()]).toEqual(['1.', '2.', '3.', '4.'])
    expect(headingNumberInfo(e.state.doc, positions[2])).toEqual({
      current: 3,
      canContinue: false,
      canRestart: true,
    })
  })

  it('restarts, customizes, and continues numbered list items', () => {
    const e = make('<ol><li><p>One</p></li><li><p>Two</p></li><li><p>Three</p></li></ol>')
    const itemPos = (text: string) => {
      let found = -1
      e.state.doc.descendants((node, pos) => {
        if (found < 0 && node.type.name === 'mixedListItem' && node.textContent === text)
          found = pos
      })
      return found
    }

    // Item "Two" is 2. inside the list: can restart, cannot continue.
    expect(listItemNumberInfo(e.state.doc, itemPos('Two'))).toEqual({
      current: 2,
      continuedStart: 2,
      canContinue: false,
      canRestart: true,
    })

    // Restart "Two" at 1 -> splits into two lists: [1] and [1, 2].
    expect(setListItemNumberStart(e, itemPos('Two'), 1)).toBe(true)
    expect(listItemNumberInfo(e.state.doc, itemPos('Two'))).toEqual({
      current: 1,
      continuedStart: 2,
      canContinue: true,
      canRestart: false,
    })
    expect(listItemNumberInfo(e.state.doc, itemPos('Three'))?.current).toBe(2)

    // Customize "Two" to 5 -> [1] and [5, 6].
    expect(setListItemNumberStart(e, itemPos('Two'), 5)).toBe(true)
    expect(listItemNumberInfo(e.state.doc, itemPos('Two'))?.current).toBe(5)
    expect(listItemNumberInfo(e.state.doc, itemPos('Three'))?.current).toBe(6)

    // Continue "Two" -> rejoins with [1] into [1, 2, 3].
    expect(setListItemNumberStart(e, itemPos('Two'), null)).toBe(true)
    expect(e.state.doc.content.content.filter((n) => n.type.name === 'mixedList')).toHaveLength(1)
    expect(listItemNumberInfo(e.state.doc, itemPos('Three'))?.current).toBe(3)
  })

  it('keeps numbered heading widgets anchored during inline typing', () => {
    const e = make('<p>Intro</p><h2 data-numbered="true">First</h2><h2 data-numbered="true">Second</h2>')
    // Type into paragraph above, shifting both headings.
    e.view.dispatch(e.state.tr.insertText(' text', 6, 6))
    // Type at the very start of the first numbered heading.
    const firstPos = [...headingNumbers(e.state.doc).keys()][0]
    e.view.dispatch(e.state.tr.insertText('New ', firstPos + 1, firstPos + 1))
    const headings = [...e.view.dom.querySelectorAll('h2')]
    expect(headings.map((h) => h.querySelector('.heading-number')?.textContent)).toEqual([
      '1.',
      '2.',
    ])
    expect(headings[0].textContent).toBe('1.New First')
  })
})
