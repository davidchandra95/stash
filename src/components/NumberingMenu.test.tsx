// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { Editor } from '@tiptap/core'
import { EditorContent } from '@tiptap/react'
import { writingExtensions } from '../editor/extensions'
import { headingNumbers } from '../editor/headingNumbers'
import NumberingMenu from './NumberingMenu'

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
Element.prototype.scrollIntoView = vi.fn()
Range.prototype.getClientRects = () => [] as unknown as DOMRectList
Range.prototype.getBoundingClientRect = () => new DOMRect()

const cleanups: (() => void)[] = []
afterEach(() => {
  while (cleanups.length) cleanups.pop()!()
})

function setup(content: string) {
  const host = document.createElement('div')
  document.body.append(host)
  const editor = new Editor({ extensions: writingExtensions, content })
  let root: Root
  act(() => {
    root = createRoot(host)
    root.render(
      <div className="note-scroll">
        <EditorContent editor={editor} />
        <NumberingMenu editor={editor} />
      </div>,
    )
  })
  cleanups.push(() => {
    act(() => root.unmount())
    editor.destroy()
    host.remove()
  })
  return editor
}

function menuButton(label: string) {
  const buttons = Array.from(document.querySelectorAll<HTMLButtonElement>('[role="menuitem"]'))
  const found = buttons.find((b) => b.textContent?.trim() === label)
  if (!found) throw new Error(`Menu item "${label}" not found`)
  return found
}

describe('NumberingMenu', () => {
  it('opens on clicking a heading number and supports Restart, Customize, and Continue', () => {
    const editor = setup(
      '<h3 data-numbered="true">One</h3><h3 data-numbered="true">Two</h3><h3 data-numbered="true">Three</h3>',
    )
    const numbers = () => editor.view.dom.querySelectorAll<HTMLElement>('.heading-number')
    expect([...numbers()].map((el) => el.textContent)).toEqual(['1.', '2.', '3.'])

    // Click the 3rd heading's number ("3.")
    act(() => {
      numbers()[2].dispatchEvent(new MouseEvent('click', { bubbles: true }))
    })
    expect(menuButton('Continue numbering').disabled).toBe(true)
    expect(menuButton('Restart numbering').disabled).toBe(false)

    // Restart numbering -> becomes "1."
    act(() => {
      menuButton('Restart numbering').click()
    })
    expect([...headingNumbers(editor.state.doc).values()]).toEqual(['1.', '2.', '1.'])

    // Click again -> Continue is now enabled, Restart is disabled
    act(() => {
      numbers()[2].dispatchEvent(new MouseEvent('click', { bubbles: true }))
    })
    expect(menuButton('Continue numbering').disabled).toBe(false)
    expect(menuButton('Restart numbering').disabled).toBe(true)

    // Customize numbering value -> set to 9
    act(() => {
      menuButton('Customize numbering value').click()
    })
    const input = document.getElementById('numbering-start-input') as HTMLInputElement
    expect(input).toBeTruthy()
    act(() => {
      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!
      setter.call(input, '9')
      input.dispatchEvent(new Event('input', { bubbles: true }))
    })
    act(() => {
      const apply = Array.from(document.querySelectorAll<HTMLButtonElement>('button')).find(
        (b) => b.textContent?.trim() === 'Apply',
      )!
      apply.click()
    })
    expect([...headingNumbers(editor.state.doc).values()]).toEqual(['1.', '2.', '9.'])

    // Click again and choose Continue numbering -> back to "3."
    act(() => {
      numbers()[2].dispatchEvent(new MouseEvent('click', { bubbles: true }))
    })
    act(() => {
      menuButton('Continue numbering').click()
    })
    expect([...headingNumbers(editor.state.doc).values()]).toEqual(['1.', '2.', '3.'])
  })

  it('opens on clicking a numbered list marker and restarts/continues the list', () => {
    const editor = setup('<ol><li><p>First</p></li><li><p>Second</p></li></ol>')
    const markers = () =>
      editor.view.dom.querySelectorAll<HTMLButtonElement>('li[data-kind="number"] > .list-marker')

    act(() => {
      markers()[1].dispatchEvent(new MouseEvent('click', { bubbles: true }))
    })
    act(() => {
      menuButton('Restart numbering').click()
    })
    const lists = editor.state.doc.content.content.filter((n) => n.type.name === 'mixedList')
    expect(lists.map((l) => l.attrs.start)).toEqual([1, 1])

    act(() => {
      markers()[1].dispatchEvent(new MouseEvent('click', { bubbles: true }))
    })
    act(() => {
      menuButton('Continue numbering').click()
    })
    const joined = editor.state.doc.content.content.filter((n) => n.type.name === 'mixedList')
    expect(joined).toHaveLength(1)
  })
})
