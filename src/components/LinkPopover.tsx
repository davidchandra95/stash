import { getMarkRange, type Editor } from '@tiptap/core'
import { TextSelection } from '@tiptap/pm/state'
import { useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { runCommand } from '../editor/commands'
import { captureLinkTarget, removeLink } from '../editor/links'
import { Check, Copy, ExternalLink, Pencil, Unlink2 } from '../icons'
import { isPdfLink } from '../pdf/citations'
import { openExternalUrl, platform } from '../platform'
import AppTooltip from './AppTooltip'

const EXTERNAL_LINK = /^(https?:|mailto:)/i
const HOVER_OPEN_MS = 220
const HOVER_CLOSE_MS = 180
const VIEWPORT_MARGIN = 10
const POPOVER_GAP = 6

interface ActiveLink {
  anchor: HTMLAnchorElement
  href: string
  top: number
  left: number
  placement: 'below' | 'above'
}

function displayUrl(href: string) {
  return href.replace(/^https?:\/\//i, '').replace(/^mailto:/i, '').replace(/\/$/, '')
}

function measureLink(anchor: HTMLAnchorElement): Omit<ActiveLink, 'anchor' | 'href'> {
  const rect = anchor.getBoundingClientRect()
  const spaceBelow = window.innerHeight - rect.bottom
  const placement = spaceBelow < 52 && rect.top > 52 ? 'above' : 'below'
  const top = placement === 'below' ? rect.bottom + POPOVER_GAP : rect.top - POPOVER_GAP
  const left = Math.max(
    VIEWPORT_MARGIN,
    Math.min(rect.left, window.innerWidth - 280 - VIEWPORT_MARGIN),
  )
  return { top, left, placement }
}

function selectionForAnchor(editor: Editor, anchor: HTMLAnchorElement) {
  try {
    const pos = editor.view.posAtDOM(anchor, 0)
    const clamped = Math.max(0, Math.min(pos, editor.state.doc.content.size))
    const resolved = editor.state.doc.resolve(clamped)
    const range =
      getMarkRange(resolved, editor.schema.marks.link) ??
      (clamped + 1 <= editor.state.doc.content.size
        ? getMarkRange(editor.state.doc.resolve(clamped + 1), editor.schema.marks.link)
        : undefined)
    if (range) return TextSelection.create(editor.state.doc, range.from, range.to)
  } catch {
    // Anchor may have been detached by a concurrent edit.
  }
  return null
}

/**
 * Quiet floating action bar for external links in desktop notes.
 * Opens on hover or plain click so links can be inspected, opened, copied, edited, or removed
 * without interfering with normal text editing.
 */
export default function LinkPopover({
  editor,
  readOnly,
  linked,
}: {
  editor: Editor
  readOnly: boolean
  linked: boolean
}) {
  const [active, setActive] = useState<ActiveLink | null>(null)
  const [copied, setCopied] = useState(false)
  const popoverRef = useRef<HTMLDivElement>(null)
  const openTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined)
  const closeTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined)
  const copiedTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined)

  useEffect(() => {
    const dom = editor.view.dom
    const scroll = dom.closest<HTMLElement>('.note-scroll')

    const clearTimers = () => {
      clearTimeout(openTimer.current)
      clearTimeout(closeTimer.current)
    }

    const show = (anchor: HTMLAnchorElement) => {
      const href = anchor.getAttribute('href')
      if (!href || isPdfLink(href) || !EXTERNAL_LINK.test(href)) return
      setCopied(false)
      setActive({ anchor, href, ...measureLink(anchor) })
    }

    const scheduleClose = () => {
      clearTimeout(openTimer.current)
      clearTimeout(closeTimer.current)
      closeTimer.current = setTimeout(() => setActive(null), HOVER_CLOSE_MS)
    }

    const onMouseOver = (event: MouseEvent) => {
      const anchor = (event.target as Element | null)?.closest<HTMLAnchorElement>('a[href]')
      if (!anchor || !dom.contains(anchor)) return
      const href = anchor.getAttribute('href')
      if (!href || isPdfLink(href) || !EXTERNAL_LINK.test(href)) return
      clearTimeout(closeTimer.current)
      clearTimeout(openTimer.current)
      openTimer.current = setTimeout(() => show(anchor), HOVER_OPEN_MS)
    }

    const onMouseOut = (event: MouseEvent) => {
      const anchor = (event.target as Element | null)?.closest<HTMLAnchorElement>('a[href]')
      if (!anchor) return
      const next = event.relatedTarget as Node | null
      if (next && (anchor.contains(next) || popoverRef.current?.contains(next))) return
      scheduleClose()
    }

    const onClick = (event: MouseEvent) => {
      const anchor = (event.target as Element | null)?.closest<HTMLAnchorElement>('a[href]')
      if (!anchor || !dom.contains(anchor)) {
        clearTimers()
        setActive(null)
        return
      }
      if (event.metaKey || event.ctrlKey || readOnly) {
        clearTimers()
        setActive(null)
        return
      }
      const href = anchor.getAttribute('href')
      if (!href || isPdfLink(href) || !EXTERNAL_LINK.test(href)) return
      clearTimers()
      show(anchor)
    }

    const dismiss = () => {
      clearTimers()
      setActive(null)
    }

    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape' || !['Meta', 'Control', 'Alt', 'Shift'].includes(event.key)) {
        dismiss()
      }
    }

    dom.addEventListener('mouseover', onMouseOver)
    dom.addEventListener('mouseout', onMouseOut)
    dom.addEventListener('click', onClick)
    dom.addEventListener('keydown', onKeyDown)
    dom.addEventListener('writing-deactivate', dismiss)
    scroll?.addEventListener('scroll', dismiss, { passive: true })
    return () => {
      clearTimers()
      clearTimeout(copiedTimer.current)
      dom.removeEventListener('mouseover', onMouseOver)
      dom.removeEventListener('mouseout', onMouseOut)
      dom.removeEventListener('click', onClick)
      dom.removeEventListener('keydown', onKeyDown)
      dom.removeEventListener('writing-deactivate', dismiss)
      scroll?.removeEventListener('scroll', dismiss)
    }
  }, [editor, readOnly])

  if (!active) return null

  const openShortcut = platform.platform === 'macos' ? '⌘+Click' : 'Ctrl+Click'
  const handleOpen = () => {
    const href = active.href
    setActive(null)
    void openExternalUrl(href).catch((error) =>
      editor.view.dom.dispatchEvent(
        new CustomEvent('writing-error', { bubbles: true, detail: String(error) }),
      ),
    )
  }

  const handleCopy = () => {
    void navigator.clipboard?.writeText(active.href).then(() => {
      setCopied(true)
      clearTimeout(copiedTimer.current)
      copiedTimer.current = setTimeout(() => setCopied(false), 1500)
    })
  }

  const handleEdit = () => {
    const selection = selectionForAnchor(editor, active.anchor)
    setActive(null)
    if (selection) {
      editor.view.dispatch(editor.state.tr.setSelection(selection))
    }
    editor.view.focus()
    runCommand(editor, 'link')
  }

  const handleUnlink = () => {
    const selection = selectionForAnchor(editor, active.anchor)
    setActive(null)
    if (!selection) return
    const target = captureLinkTarget(editor, selection)
    removeLink(editor.chain().focus(), target).run()
  }

  return createPortal(
    <div
      ref={popoverRef}
      className="link-popover"
      role="toolbar"
      aria-label="Link actions"
      data-placement={active.placement}
      style={{ top: `${active.top}px`, left: `${active.left}px` }}
      onMouseEnter={() => clearTimeout(closeTimer.current)}
      onMouseLeave={(event) => {
        const next = event.relatedTarget as Node | null
        if (next && active.anchor.contains(next)) return
        clearTimeout(closeTimer.current)
        closeTimer.current = setTimeout(() => setActive(null), HOVER_CLOSE_MS)
      }}
      onMouseDown={(event) => event.preventDefault()}
    >
      <AppTooltip instant label={`Open ${active.href} (${openShortcut})`}>
        <button
          type="button"
          className="link-popover-open"
          onClick={handleOpen}
          aria-label={`Open link ${active.href}`}
        >
          <ExternalLink aria-hidden="true" className="ui-icon" />
          <span className="truncate">{displayUrl(active.href)}</span>
        </button>
      </AppTooltip>
      <span className="link-popover-sep" aria-hidden="true" />
      <AppTooltip instant label={copied ? 'Copied' : 'Copy link'}>
        <button
          type="button"
          className="icon-btn icon-btn-sm"
          aria-label="Copy link"
          onClick={handleCopy}
        >
          {copied ? <Check aria-hidden="true" /> : <Copy aria-hidden="true" />}
        </button>
      </AppTooltip>
      {!readOnly && !linked && (
        <>
          <AppTooltip instant label="Edit link">
            <button
              type="button"
              className="icon-btn icon-btn-sm"
              aria-label="Edit link"
              onClick={handleEdit}
            >
              <Pencil aria-hidden="true" />
            </button>
          </AppTooltip>
          <AppTooltip instant label="Remove link">
            <button
              type="button"
              className="icon-btn icon-btn-sm"
              aria-label="Remove link"
              onClick={handleUnlink}
            >
              <Unlink2 aria-hidden="true" />
            </button>
          </AppTooltip>
        </>
      )}
    </div>,
    document.body,
  )
}
