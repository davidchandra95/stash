import * as Popover from '@radix-ui/react-popover'
import type { Editor } from '@tiptap/core'
import { useEffect, useMemo, useRef, useState } from 'react'
import { ListOrdered, Pencil, RotateCcw } from '../icons'
import { blockAtElement } from '../editor/blocks'
import { headingNumberInfo, setHeadingNumberStart } from '../editor/headingNumbers'
import { listItemNumberInfo, setListItemNumberStart } from '../editor/mixedLists'

interface NumberingTarget {
  kind: 'heading' | 'list'
  pos: number
  current: number
  canContinue: boolean
  canRestart: boolean
  rect: DOMRect
}

/**
 * Click or context menu on a heading number or numbered list marker to continue, restart,
 * or customize its starting value.
 */
export default function NumberingMenu({ editor }: { editor: Editor }) {
  const [target, setTarget] = useState<NumberingTarget | null>(null)
  const [customizing, setCustomizing] = useState(false)
  const [draft, setDraft] = useState('')
  const inputRef = useRef<HTMLInputElement>(null)
  const rectRef = useRef<DOMRect>(new DOMRect(0, 0, 0, 0))
  const virtualAnchor = useMemo(
    () => ({
      current: {
        getBoundingClientRect: () => rectRef.current,
      },
    }),
    [],
  )

  const close = (restoreFocus = false) => {
    setTarget(null)
    setCustomizing(false)
    if (restoreFocus && !editor.isDestroyed && editor.isEditable) editor.view.focus()
  }

  useEffect(() => {
    const dom = editor.view.dom
    const scroll = dom.closest<HTMLElement>('.note-scroll')

    const openFor = (event: MouseEvent) => {
      if (!editor.isEditable) return
      const element = event.target instanceof Element ? event.target : null
      if (!element) return

      const headingNumber = element.closest('.heading-number')
      if (headingNumber && dom.contains(headingNumber)) {
        const heading = headingNumber.closest('h1, h2, h3, h4, h5, h6')
        if (!heading) return
        const block = blockAtElement(editor.view, heading)
        if (!block || block.listItem) return
        const info = headingNumberInfo(editor.state.doc, block.pos)
        if (!info) return
        event.preventDefault()
        event.stopPropagation()
        const rect = headingNumber.getBoundingClientRect()
        rectRef.current = rect
        setCustomizing(false)
        setDraft(String(info.current))
        setTarget({ kind: 'heading', pos: block.pos, ...info, rect })
        return
      }

      const listMarker = element.closest('li[data-kind="number"] > .list-marker')
      if (listMarker && dom.contains(listMarker)) {
        const item = listMarker.closest('li[data-type="mixedListItem"]')
        if (!item) return
        const block = blockAtElement(editor.view, item)
        if (!block || !block.listItem) return
        const info = listItemNumberInfo(editor.state.doc, block.pos)
        if (!info) return
        event.preventDefault()
        event.stopPropagation()
        const rect = listMarker.getBoundingClientRect()
        rectRef.current = rect
        setCustomizing(false)
        setDraft(String(info.current))
        setTarget({ kind: 'list', pos: block.pos, ...info, rect })
      }
    }

    const onUpdate = () => setTarget(null)
    const onScroll = () => setTarget(null)

    dom.addEventListener('click', openFor)
    dom.addEventListener('contextmenu', openFor)
    editor.on('update', onUpdate)
    scroll?.addEventListener('scroll', onScroll, { passive: true })
    return () => {
      dom.removeEventListener('click', openFor)
      dom.removeEventListener('contextmenu', openFor)
      editor.off('update', onUpdate)
      scroll?.removeEventListener('scroll', onScroll)
    }
  }, [editor])

  useEffect(() => {
    if (!customizing) return
    const input = inputRef.current
    if (!input) return
    input.focus()
    input.select()
  }, [customizing])

  const apply = (value: number | null) => {
    if (!target) return
    const current = target
    close()
    if (current.kind === 'heading') setHeadingNumberStart(editor, current.pos, value)
    else setListItemNumberStart(editor, current.pos, value)
  }

  const submitCustom = (event: React.FormEvent) => {
    event.preventDefault()
    const parsed = Number.parseInt(draft.trim(), 10)
    if (!Number.isInteger(parsed) || parsed < 1) return
    apply(parsed)
  }

  const parsedDraft = Number.parseInt(draft.trim(), 10)
  const validDraft = Number.isInteger(parsedDraft) && parsedDraft >= 1

  return (
    <Popover.Root
      open={!!target}
      modal={false}
      onOpenChange={(open) => {
        if (!open) close()
      }}
    >
      <Popover.Anchor virtualRef={virtualAnchor} />
      <Popover.Portal>
        <Popover.Content
          className="menu numbering-menu"
          side="bottom"
          align="start"
          sideOffset={4}
          collisionPadding={8}
          onEscapeKeyDown={(event) => {
            event.preventDefault()
            close(true)
          }}
          onCloseAutoFocus={(event) => event.preventDefault()}
        >
          {!customizing ? (
            <div role="menu" aria-label="Numbering options">
              <button
                type="button"
                role="menuitem"
                className="menu-item"
                disabled={!target?.canContinue}
                onClick={() => apply(null)}
              >
                <ListOrdered className="menu-icon" aria-hidden="true" />
                <span className="menu-text">Continue numbering</span>
              </button>
              <button
                type="button"
                role="menuitem"
                className="menu-item"
                disabled={!target?.canRestart}
                onClick={() => apply(1)}
              >
                <RotateCcw className="menu-icon" aria-hidden="true" />
                <span className="menu-text">Restart numbering</span>
              </button>
              <button
                type="button"
                role="menuitem"
                className="menu-item"
                onClick={() => {
                  setDraft(String(target?.current ?? 1))
                  setCustomizing(true)
                }}
              >
                <Pencil className="menu-icon" aria-hidden="true" />
                <span className="menu-text">Customize numbering value</span>
              </button>
            </div>
          ) : (
            <form className="numbering-custom" onSubmit={submitCustom}>
              <label className="field-label" htmlFor="numbering-start-input">
                Start numbering at
              </label>
              <input
                ref={inputRef}
                id="numbering-start-input"
                type="number"
                min={1}
                step={1}
                className="field"
                value={draft}
                onChange={(event) => setDraft(event.target.value)}
              />
              <div className="numbering-custom-actions">
                <button
                  type="button"
                  className="btn btn-sm"
                  onClick={() => close(true)}
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  className="btn btn-primary btn-sm"
                  disabled={!validDraft}
                >
                  Apply
                </button>
              </div>
            </form>
          )}
        </Popover.Content>
      </Popover.Portal>
    </Popover.Root>
  )
}
