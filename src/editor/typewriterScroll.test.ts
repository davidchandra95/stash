// @vitest-environment jsdom
import { Editor } from '@tiptap/core'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { writingExtensions } from './extensions'
import { centerCaretInScrollPane, setTypewriterScroll } from './typewriterScroll'

describe('TypewriterScroll', () => {
  let host: HTMLDivElement | null = null
  let editor: Editor | null = null

  afterEach(() => {
    vi.restoreAllMocks()
    editor?.destroy()
    editor = null
    host?.remove()
    host = null
  })

  function setup(scrollTop = 200, caretTop = 520) {
    host = document.createElement('div')
    host.className = 'note-scroll'
    const body = document.createElement('div')
    host.append(body)
    document.body.append(host)

    Object.defineProperty(host, 'clientHeight', { configurable: true, value: 800 })
    host.scrollTop = scrollTop
    host.getBoundingClientRect = () =>
      ({
        left: 0,
        top: 0,
        right: 900,
        bottom: 800,
        width: 900,
        height: 800,
        x: 0,
        y: 0,
        toJSON: () => {},
      }) as DOMRect

    editor = new Editor({
      element: body,
      extensions: writingExtensions,
      content: {
        type: 'doc',
        content: [{ type: 'paragraph', content: [{ type: 'text', text: 'Hello world' }] }],
      },
    })
    editor.view.dom.focus()
    editor.commands.setTextSelection(4)
    vi.spyOn(editor.view, 'coordsAtPos').mockReturnValue({
      left: 100,
      right: 100,
      top: caretTop,
      bottom: caretTop + 20,
    })
    return { scroll: host, editor }
  }

  it('centers the active line near 45% of the scroll pane height', () => {
    const { scroll, editor: ed } = setup(200, 520)
    // Caret midpoint = 530, targetY = 0 + 800 * 0.45 = 360 => delta = +170 => scrollTop = 370
    centerCaretInScrollPane(ed)
    expect(scroll.scrollTop).toBe(370)
  })

  it('ignores tiny offsets within the deadzone and clamps scrollTop at 0', () => {
    const { scroll, editor: ed } = setup(200, 351)
    // Caret midpoint = 361, targetY = 360 => delta = 1 (<= 4)
    centerCaretInScrollPane(ed)
    expect(scroll.scrollTop).toBe(200)

    // Caret near top when scrollTop is small clamps at 0
    vi.spyOn(ed.view, 'coordsAtPos').mockReturnValue({ left: 100, right: 100, top: 40, bottom: 60 })
    centerCaretInScrollPane(ed)
    expect(scroll.scrollTop).toBe(0)
  })

  it('auto-centers on document edits only when enabled', () => {
    const rafQueue: FrameRequestCallback[] = []
    vi.spyOn(globalThis, 'requestAnimationFrame').mockImplementation((cb) => {
      rafQueue.push(cb)
      return rafQueue.length
    })
    const { scroll, editor: ed } = setup(200, 520)

    // Disabled by default
    ed.commands.insertContent('!')
    while (rafQueue.length) rafQueue.shift()!(0)
    expect(scroll.scrollTop).toBe(200)

    // Enabled
    setTypewriterScroll(ed, true)
    ed.commands.insertContent('!')
    while (rafQueue.length) rafQueue.shift()!(0)
    expect(scroll.scrollTop).toBe(370)
  })
})
