// @vitest-environment jsdom
import * as Tooltip from '@radix-ui/react-tooltip'
import { act, useRef } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, describe, expect, it, vi } from 'vitest'
import NoteWidthRuler, {
  clampWritingWidth,
  computeDraggedWidth,
  MAX_WRITING_WIDTH,
  MIN_WRITING_WIDTH,
} from './NoteWidthRuler'

;(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true

function pointer(type: string, clientX: number, button = 0) {
  const event = new MouseEvent(type, { bubbles: true, cancelable: true, clientX, button })
  return event
}

describe('NoteWidthRuler math', () => {
  it('clamps writing width to 40..100', () => {
    expect(clampWritingWidth(10)).toBe(MIN_WRITING_WIDTH)
    expect(clampWritingWidth(73.4)).toBe(73)
    expect(clampWritingWidth(130)).toBe(MAX_WRITING_WIDTH)
    expect(clampWritingWidth(Number.NaN)).toBe(MIN_WRITING_WIDTH)
  })

  it('doubles horizontal drag delta for a centered note column', () => {
    // 1000px content box, starting at 70% (700px wide). Dragging right edge +50px adds 100px => 80%.
    expect(computeDraggedWidth(70, 50, 1000)).toBe(80)
    expect(computeDraggedWidth(70, -100, 1000)).toBe(50)
    expect(computeDraggedWidth(70, 500, 1000)).toBe(100)
    expect(computeDraggedWidth(70, -500, 1000)).toBe(40)
    expect(computeDraggedWidth(70, 50, 0)).toBe(70)
  })
})

describe('NoteWidthRuler interaction', () => {
  let container: HTMLDivElement | null = null
  let root: ReturnType<typeof createRoot> | null = null

  afterEach(async () => {
    if (root) {
      await act(async () => root!.unmount())
      root = null
    }
    container?.remove()
    container = null
    document.documentElement.removeAttribute('data-resize-cursor')
  })

  async function renderRuler(width: number, onChange: (next: number) => void) {
    container = document.createElement('div')
    document.body.appendChild(container)
    root = createRoot(container)
    function Harness() {
      const scrollRef = useRef<HTMLDivElement>(null)
      const articleRef = useRef<HTMLElement>(null)
      return (
        <Tooltip.Provider>
          <div ref={scrollRef} style={{ paddingLeft: '40px', paddingRight: '40px' }}>
            <article ref={articleRef}>
              <NoteWidthRuler
                width={width}
                onChange={onChange}
                articleRef={articleRef}
                scrollRef={scrollRef}
              />
            </article>
          </div>
        </Tooltip.Provider>
      )
    }
    await act(async () => root!.render(<Harness />))
    const scroll = container.firstElementChild as HTMLDivElement
    const article = scroll.firstElementChild as HTMLElement
    const button = container.querySelector('button.note-width-ruler') as HTMLButtonElement
    Object.defineProperty(scroll, 'clientWidth', { configurable: true, value: 1080 })
    scroll.getBoundingClientRect = () =>
      ({ left: 0, top: 0, right: 1080, bottom: 800, width: 1080, height: 800, x: 0, y: 0, toJSON: () => {} })
    article.getBoundingClientRect = () =>
      ({ left: 190, top: 28, right: 890, bottom: 400, width: 700, height: 372, x: 190, y: 28, toJSON: () => {} })
    button.getBoundingClientRect = () =>
      ({ left: 868, top: 28, right: 890, bottom: 50, width: 22, height: 22, x: 868, y: 28, toJSON: () => {} })
    return { scroll, article, button }
  }

  it('shows the vertical dotted guide while dragging and commits on pointerup', async () => {
    const onChange = vi.fn()
    const { article, button } = await renderRuler(70, onChange)

    await act(async () => {
      button.dispatchEvent(pointer('pointerdown', 890))
    })

    expect(document.documentElement.getAttribute('data-resize-cursor')).toBe('ew')
    const guide = document.body.querySelector('.note-width-guide') as HTMLDivElement | null
    expect(guide).not.toBeNull()
    expect(guide?.style.left).toBe('890px')
    expect(guide?.style.top).toBe('52px')
    expect(guide?.style.height).toBe('748px')

    await act(async () => {
      window.dispatchEvent(pointer('pointermove', 940))
    })
    expect(article.style.getPropertyValue('--writing-width')).toBe('80%')
    expect(container!.querySelector('.note-width-readout')?.textContent).toBe('80%')
    expect(onChange).not.toHaveBeenCalled()

    await act(async () => {
      window.dispatchEvent(pointer('pointerup', 940))
    })
    expect(onChange).toHaveBeenCalledWith(80)
    expect(article.style.getPropertyValue('--writing-width')).toBe('')
    expect(document.body.querySelector('.note-width-guide')).toBeNull()
    expect(document.documentElement.hasAttribute('data-resize-cursor')).toBe(false)
  })

  it('cancels the drag on Escape without committing', async () => {
    const onChange = vi.fn()
    const { article, button } = await renderRuler(70, onChange)

    await act(async () => {
      button.dispatchEvent(pointer('pointerdown', 890))
      window.dispatchEvent(pointer('pointermove', 940))
    })
    expect(article.style.getPropertyValue('--writing-width')).toBe('80%')

    await act(async () => {
      window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))
    })
    expect(onChange).not.toHaveBeenCalled()
    expect(article.style.getPropertyValue('--writing-width')).toBe('')
    expect(document.body.querySelector('.note-width-guide')).toBeNull()
    expect(document.documentElement.hasAttribute('data-resize-cursor')).toBe(false)
  })

  it('adjusts width via keyboard arrow keys', async () => {
    const onChange = vi.fn()
    const { button } = await renderRuler(70, onChange)

    await act(async () => {
      button.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true }))
      button.dispatchEvent(
        new KeyboardEvent('keydown', { key: 'ArrowLeft', shiftKey: true, bubbles: true }),
      )
      button.dispatchEvent(new KeyboardEvent('keydown', { key: 'Home', bubbles: true }))
      button.dispatchEvent(new KeyboardEvent('keydown', { key: 'End', bubbles: true }))
    })

    expect(onChange.mock.calls).toEqual([[72], [65], [40], [100]])
  })

  it('toggles between comfortable reading width (~720px) and 100% on double-click', async () => {
    const onChange = vi.fn()
    // Content width is 1000px (1080 - 40 - 40), so comfortable width is 72%.
    const { button } = await renderRuler(100, onChange)
    await act(async () => {
      button.dispatchEvent(new MouseEvent('dblclick', { bubbles: true }))
    })
    expect(onChange).toHaveBeenCalledWith(72)

    onChange.mockClear()
    const { button: atComfortable } = await renderRuler(72, onChange)
    await act(async () => {
      atComfortable.dispatchEvent(new MouseEvent('dblclick', { bubbles: true }))
    })
    expect(onChange).toHaveBeenCalledWith(100)
  })
})
