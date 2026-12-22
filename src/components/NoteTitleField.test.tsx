// @vitest-environment jsdom
import { Editor } from '@tiptap/core'
import { act, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { writingExtensions } from '../editor/extensions'
import NoteTitleField from './NoteTitleField'

;(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true

describe('NoteTitleField and editor ArrowUp navigation', () => {
  let host: HTMLDivElement | null = null
  let editor: Editor | null = null
  let root: ReturnType<typeof createRoot> | null = null

  afterEach(async () => {
    if (root) {
      await act(async () => root!.unmount())
      root = null
    }
    editor?.destroy()
    editor = null
    host?.remove()
    host = null
  })

  it('renders a wrapping textarea, strips newlines, and moves focus to editor on Enter/ArrowDown', async () => {
    host = document.createElement('div')
    document.body.appendChild(host)
    root = createRoot(host)
    const onEnterEditor = vi.fn()
    const onChange = vi.fn()

    function Harness() {
      const [value, setValue] = useState('Initial title')
      return (
        <NoteTitleField
          value={value}
          onChange={(next) => {
            setValue(next)
            onChange(next)
          }}
          onEnterEditor={onEnterEditor}
        />
      )
    }

    await act(async () => root!.render(<Harness />))
    const textarea = host.querySelector('textarea.note-title') as HTMLTextAreaElement
    expect(textarea).not.toBeNull()

    await act(async () => {
      const setter = Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value')!.set!
      setter.call(textarea, 'Line one\nLine two')
      textarea.dispatchEvent(new Event('input', { bubbles: true }))
    })
    expect(onChange).toHaveBeenCalledWith('Line one Line two')

    await act(async () => {
      textarea.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }))
      textarea.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowDown', bubbles: true }))
    })
    expect(onEnterEditor).toHaveBeenCalledTimes(2)
  })

  it('moves focus back to the end of the title on ArrowUp from the start of the editor body', async () => {
    host = document.createElement('div')
    const article = document.createElement('article')
    article.className = 'note-article'
    const titleHost = document.createElement('div')
    const editorHost = document.createElement('div')
    article.append(titleHost, editorHost)
    host.append(article)
    document.body.appendChild(host)

    root = createRoot(titleHost)
    await act(async () => {
      root!.render(
        <NoteTitleField value="My Note" onChange={() => {}} onEnterEditor={() => {}} />,
      )
    })

    editor = new Editor({
      element: editorHost,
      extensions: writingExtensions,
      content: {
        type: 'doc',
        content: [{ type: 'paragraph', content: [{ type: 'text', text: 'Body text' }] }],
      },
    })

    editor.view.dom.focus()
    editor.commands.setTextSelection(1)
    expect(document.activeElement).toBe(editor.view.dom)

    await act(async () => {
      editor!.view.dom.dispatchEvent(
        new KeyboardEvent('keydown', { key: 'ArrowUp', bubbles: true, cancelable: true }),
      )
    })

    const textarea = titleHost.querySelector('textarea.note-title') as HTMLTextAreaElement
    expect(document.activeElement).toBe(textarea)
    expect(textarea.selectionStart).toBe('My Note'.length)
  })
})
