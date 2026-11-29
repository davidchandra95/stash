// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { Editor } from '@tiptap/core'
import { EditorContent } from '@tiptap/react'
import { writingExtensions } from '../editor/extensions'
import BlockHandle from './BlockHandle'
import AppErrorBoundary from './AppErrorBoundary'
import { AppTooltipProvider } from './AppTooltip'

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
Element.prototype.scrollIntoView = vi.fn()
Range.prototype.getClientRects = () => [] as unknown as DOMRectList
Range.prototype.getBoundingClientRect = () => new DOMRect()

const cleanups: (() => void)[] = []
afterEach(() => {
  while (cleanups.length) cleanups.pop()!()
  localStorage.clear()
})

describe('BlockHandle crash regression', () => {
  it('does not crash when deleting across hovered numbered headings shrinks the document', () => {
    const host = document.createElement('div')
    document.body.append(host)
    const editor = new Editor({
      extensions: writingExtensions,
      content:
        '<h3 data-numbered="true">this is a test</h3><h3 data-numbered="true">This is another one</h3>',
    })
    let root: Root
    act(() => {
      root = createRoot(host)
      root.render(
        <AppTooltipProvider>
          <div className="note-scroll">
            <div className="editor-body">
              <EditorContent editor={editor} />
              <BlockHandle editor={editor} />
            </div>
          </div>
        </AppTooltipProvider>,
      )
    })
    cleanups.push(() => {
      act(() => root.unmount())
      editor.destroy()
      host.remove()
    })

    const headings = editor.view.dom.querySelectorAll('h3')
    expect(headings).toHaveLength(2)
    vi.spyOn(editor.view.dom, 'getBoundingClientRect').mockReturnValue(
      new DOMRect(0, 0, 500, 300),
    )

    // Hover the second heading so BlockHandle tracks its document position.
    act(() => {
      headings[1].dispatchEvent(
        new MouseEvent('mousemove', { clientX: 50, clientY: 50, bubbles: true }),
      )
    })

    // Select across both headings and delete; doc shrinks below the second heading's old pos.
    expect(() => {
      act(() => {
        editor
          .chain()
          .setTextSelection({ from: 1, to: editor.state.doc.content.size - 1 })
          .deleteSelection()
          .run()
      })
    }).not.toThrow()
    expect(editor.getText().trim()).toBe('')
  })
})

describe('AppErrorBoundary', () => {
  it('catches render errors, records a crash log, and shows recovery UI instead of a blank screen', () => {
    const consoleError = vi.spyOn(console, 'error').mockImplementation(() => {})
    const host = document.createElement('div')
    document.body.append(host)
    function Boom(): never {
      throw new RangeError('Position 18 out of range')
    }
    let root: Root
    act(() => {
      root = createRoot(host)
      root.render(
        <AppErrorBoundary>
          <Boom />
        </AppErrorBoundary>,
      )
    })
    cleanups.push(() => {
      act(() => root.unmount())
      host.remove()
      consoleError.mockRestore()
    })

    expect(host.textContent).toContain('Stash ran into a problem')
    expect(host.textContent).toContain('Position 18 out of range')
    const saved = JSON.parse(localStorage.getItem('stash:crash-log') ?? '[]') as string[]
    expect(saved.length).toBeGreaterThan(0)
    expect(saved[saved.length - 1]).toContain('Position 18 out of range')
  })
})
