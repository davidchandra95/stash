// @vitest-environment jsdom
import { Editor } from '@tiptap/core'
import StarterKit from '@tiptap/starter-kit'
import { afterEach, describe, expect, it } from 'vitest'
import { computeSymmetricImageSize } from './imageResize'
import { SessionImage } from './richNodes'

describe('computeSymmetricImageSize', () => {
  it('stops both width and height once maxWidth is reached', () => {
    const bounds = {
      startWidth: 400,
      startHeight: 200,
      aspectRatio: 2,
      minWidth: 32,
      minHeight: 24,
      maxWidth: 600,
      maxHeight: Infinity,
    }
    expect(computeSymmetricImageSize('bottom-right', 200, 100, bounds)).toEqual({
      width: 600,
      height: 300,
    })
    // Dragging much further horizontally or vertically must not increase height or width.
    expect(computeSymmetricImageSize('bottom-right', 500, 600, bounds)).toEqual({
      width: 600,
      height: 300,
    })
    expect(computeSymmetricImageSize('bottom-right', 0, 800, bounds)).toEqual({
      width: 600,
      height: 300,
    })
  })

  it('stops both width and height once maxHeight is reached', () => {
    const bounds = {
      startWidth: 200,
      startHeight: 400,
      aspectRatio: 0.5,
      minWidth: 32,
      minHeight: 24,
      maxWidth: 600,
      maxHeight: 500,
    }
    expect(computeSymmetricImageSize('bottom-right', 400, 400, bounds)).toEqual({
      width: 250,
      height: 500,
    })
    expect(computeSymmetricImageSize('top-left', -400, -400, bounds)).toEqual({
      width: 250,
      height: 500,
    })
  })

  it('resizes symmetrically on vertical-only corner drags and respects min bounds', () => {
    const bounds = {
      startWidth: 300,
      startHeight: 150,
      aspectRatio: 2,
      minWidth: 32,
      minHeight: 24,
      maxWidth: 600,
      maxHeight: Infinity,
    }
    // Dragging straight down on bottom-right grows both width and height proportionally.
    expect(computeSymmetricImageSize('bottom-right', 0, 50, bounds)).toEqual({
      width: 400,
      height: 200,
    })
    // Shrinking past minHeight stops both dimensions symmetrically (48x24 for 2:1).
    expect(computeSymmetricImageSize('bottom-right', -400, -400, bounds)).toEqual({
      width: 48,
      height: 24,
    })
  })

  it('handles top-right and bottom-left corner directions', () => {
    const bounds = {
      startWidth: 200,
      startHeight: 200,
      aspectRatio: 1,
      minWidth: 32,
      minHeight: 24,
      maxWidth: 500,
      maxHeight: 500,
    }
    expect(computeSymmetricImageSize('top-right', 50, -50, bounds)).toEqual({
      width: 250,
      height: 250,
    })
    expect(computeSymmetricImageSize('bottom-left', -50, 50, bounds)).toEqual({
      width: 250,
      height: 250,
    })
  })
})

describe('SessionImage NodeView resizing', () => {
  let editor: Editor | null = null
  let mount: HTMLDivElement | null = null

  afterEach(() => {
    editor?.destroy()
    editor = null
    mount?.remove()
    mount = null
    document.documentElement.removeAttribute('data-resize-cursor')
  })

  function mountImageEditor({
    containerWidth = 500,
    naturalWidth = 1000,
    naturalHeight = 500,
    initialWidth = 300,
  } = {}) {
    mount = document.createElement('div')
    document.body.appendChild(mount)
    editor = new Editor({
      element: mount,
      extensions: [StarterKit, SessionImage],
      content: {
        type: 'doc',
        content: [
          {
            type: 'paragraph',
            content: [
              {
                type: 'image',
                attrs: {
                  src: 'data:image/png;base64,iVBORw0KGgo=',
                  alt: 'demo',
                  width: initialWidth,
                },
              },
            ],
          },
        ],
      },
    })

    const container = mount.querySelector<HTMLElement>('[data-resize-container]')!
    const img = container.querySelector<HTMLImageElement>('img')!
    const paragraph = container.parentElement!
    Object.defineProperty(paragraph, 'clientWidth', { configurable: true, value: containerWidth })
    Object.defineProperty(img, 'naturalWidth', { configurable: true, value: naturalWidth })
    Object.defineProperty(img, 'naturalHeight', { configurable: true, value: naturalHeight })
    Object.defineProperty(img, 'offsetWidth', { configurable: true, value: initialWidth })
    Object.defineProperty(img, 'offsetHeight', {
      configurable: true,
      value: initialWidth / (naturalWidth / naturalHeight),
    })
    return { container, img }
  }

  it('clamps symmetrically at container max width and sets the global resize cursor', () => {
    const { container, img } = mountImageEditor({
      containerWidth: 500,
      naturalWidth: 1000,
      naturalHeight: 500,
      initialWidth: 300,
    })
    const handle = container.querySelector<HTMLElement>('[data-resize-handle="bottom-right"]')!

    handle.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, button: 0, clientX: 300, clientY: 150 }))
    expect(container.dataset.resizeState).toBe('true')
    expect(document.documentElement.getAttribute('data-resize-cursor')).toBe('nwse')

    // Drag far past the 500px container width and vertically downward.
    document.dispatchEvent(new MouseEvent('mousemove', { clientX: 900, clientY: 700 }))
    expect(img.style.width).toBe('500px')
    expect(img.style.height).toBe('250px')

    document.dispatchEvent(new MouseEvent('mouseup'))
    expect(container.dataset.resizeState).toBe('false')
    expect(document.documentElement.hasAttribute('data-resize-cursor')).toBe(false)
    expect(img.style.width).toBe('500px')
    expect(img.style.height).toBe('auto')

    const imageNode = editor!.state.doc.firstChild?.firstChild
    expect(imageNode?.attrs.width).toBe(500)
    expect(imageNode?.attrs.height).toBe(250)
  })

  it('uses nesw cursor on top-right/bottom-left handles and cancels cleanly on Escape', () => {
    const { container, img } = mountImageEditor({ initialWidth: 300 })
    const handle = container.querySelector<HTMLElement>('[data-resize-handle="top-right"]')!

    handle.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, button: 0, clientX: 300, clientY: 100 }))
    expect(document.documentElement.getAttribute('data-resize-cursor')).toBe('nesw')

    document.dispatchEvent(new MouseEvent('mousemove', { clientX: 400, clientY: 50 }))
    expect(img.style.width).toBe('400px')

    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }))
    expect(container.dataset.resizeState).toBe('false')
    expect(document.documentElement.hasAttribute('data-resize-cursor')).toBe(false)
    expect(img.style.width).toBe('300px')
    expect(editor!.state.doc.firstChild?.firstChild?.attrs.width).toBe(300)
  })
})
