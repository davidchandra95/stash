// @vitest-environment jsdom
import * as Tooltip from '@radix-ui/react-tooltip'
import { Editor } from '@tiptap/core'
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { writingExtensions } from '../editor/extensions'
import * as platformModule from '../platform'
import LinkPopover from './LinkPopover'

;(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true

describe('LinkPopover', () => {
  let host: HTMLDivElement | null = null
  let editor: Editor | null = null
  let root: ReturnType<typeof createRoot> | null = null

  afterEach(async () => {
    vi.restoreAllMocks()
    if (root) {
      await act(async () => root!.unmount())
      root = null
    }
    editor?.destroy()
    editor = null
    host?.remove()
    host = null
  })

  async function mount(readOnly = false) {
    host = document.createElement('div')
    host.className = 'note-scroll'
    const editorHost = document.createElement('div')
    const popHost = document.createElement('div')
    host.append(editorHost, popHost)
    document.body.appendChild(host)

    editor = new Editor({
      element: editorHost,
      extensions: writingExtensions,
      editable: !readOnly,
      content: {
        type: 'doc',
        content: [
          {
            type: 'paragraph',
            content: [
              {
                type: 'text',
                text: 'Example',
                marks: [{ type: 'link', attrs: { href: 'https://example.com/docs' } }],
              },
            ],
          },
        ],
      },
    })

    root = createRoot(popHost)
    await act(async () => {
      root!.render(
        <Tooltip.Provider>
          <LinkPopover editor={editor!} readOnly={readOnly} linked={false} />
        </Tooltip.Provider>,
      )
    })

    const anchor = editorHost.querySelector('a[href]') as HTMLAnchorElement
    anchor.getBoundingClientRect = () =>
      ({
        left: 120,
        top: 200,
        right: 190,
        bottom: 220,
        width: 70,
        height: 20,
        x: 120,
        y: 200,
        toJSON: () => {},
      }) as DOMRect
    return { anchor }
  }

  it('opens on plain click in an editable note, opens external URL, and can remove the link', async () => {
    const openSpy = vi.spyOn(platformModule, 'openExternalUrl').mockResolvedValue()
    const { anchor } = await mount(false)

    await act(async () => {
      anchor.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true }))
    })

    const popover = document.body.querySelector('.link-popover')
    expect(popover).not.toBeNull()
    expect(popover?.querySelector('.link-popover-open')?.textContent).toBe('example.com/docs')
    expect(popover?.querySelector('[aria-label="Edit link"]')).not.toBeNull()
    expect(popover?.querySelector('[aria-label="Remove link"]')).not.toBeNull()

    await act(async () => {
      ;(popover!.querySelector('.link-popover-open') as HTMLButtonElement).click()
    })
    expect(openSpy).toHaveBeenCalledWith('https://example.com/docs')
    expect(document.body.querySelector('.link-popover')).toBeNull()

    // Re-open and remove link
    await act(async () => {
      anchor.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true }))
    })
    await act(async () => {
      ;(document.body.querySelector('[aria-label="Remove link"]') as HTMLButtonElement).click()
    })
    expect(editor!.view.dom.querySelector('a[href]')).toBeNull()
  })

  it('does not open on Cmd+Click (which opens the URL directly)', async () => {
    const { anchor } = await mount(false)

    await act(async () => {
      anchor.dispatchEvent(
        new MouseEvent('click', { bubbles: true, cancelable: true, metaKey: true }),
      )
    })

    expect(document.body.querySelector('.link-popover')).toBeNull()
  })

  it('hides edit and remove actions in read-only notes when hovered', async () => {
    vi.useFakeTimers()
    try {
      const { anchor } = await mount(true)
      await act(async () => {
        anchor.dispatchEvent(new MouseEvent('mouseover', { bubbles: true }))
        vi.advanceTimersByTime(250)
      })
      const popover = document.body.querySelector('.link-popover')
      expect(popover).not.toBeNull()
      expect(popover?.querySelector('[aria-label="Edit link"]')).toBeNull()
      expect(popover?.querySelector('[aria-label="Remove link"]')).toBeNull()
      expect(popover?.querySelector('[aria-label="Copy link"]')).not.toBeNull()
    } finally {
      vi.useRealTimers()
    }
  })
})
