import {
  useCallback,
  useEffect,
  useRef,
  useState,
  type KeyboardEvent,
  type PointerEvent as ReactPointerEvent,
  type RefObject,
} from 'react'
import { createPortal } from 'react-dom'
import { holdResizeCursor } from '../dragCursor'
import { Ruler } from '../icons'
import AppTooltip from './AppTooltip'

export const MIN_WRITING_WIDTH = 40
export const MAX_WRITING_WIDTH = 100
export const COMFORTABLE_COLUMN_PX = 720

export function clampWritingWidth(width: number): number {
  if (!Number.isFinite(width)) return MIN_WRITING_WIDTH
  return Math.min(MAX_WRITING_WIDTH, Math.max(MIN_WRITING_WIDTH, Math.round(width)))
}

/** Percentage of `contentWidth` that yields a comfortable ~720px reading measure. */
export function comfortableWritingWidth(contentWidth: number): number {
  if (!Number.isFinite(contentWidth) || contentWidth <= 0) return 80
  return clampWritingWidth((COMFORTABLE_COLUMN_PX / contentWidth) * 100)
}

/**
 * The note article is centered inside the scroll pane's content box, so moving its right edge
 * by `deltaX` changes the total column width by `2 * deltaX`.
 */
export function computeDraggedWidth(
  startWidth: number,
  deltaX: number,
  contentWidth: number,
): number {
  if (!Number.isFinite(contentWidth) || contentWidth <= 0) return clampWritingWidth(startWidth)
  const deltaPercent = ((deltaX * 2) / contentWidth) * 100
  return clampWritingWidth(startWidth + deltaPercent)
}

interface GuideRect {
  left: number
  top: number
  height: number
}

interface NoteWidthRulerProps {
  width: number
  onChange: (width: number) => void
  articleRef: RefObject<HTMLElement | null>
  scrollRef: RefObject<HTMLDivElement | null>
  disabled?: boolean
}

export default function NoteWidthRuler({
  width,
  onChange,
  articleRef,
  scrollRef,
  disabled = false,
}: NoteWidthRulerProps) {
  const buttonRef = useRef<HTMLButtonElement>(null)
  const cleanupRef = useRef<(() => void) | null>(null)
  const [dragWidth, setDragWidth] = useState<number | null>(null)
  const [guide, setGuide] = useState<GuideRect | null>(null)

  const measureGuide = useCallback((): GuideRect | null => {
    const button = buttonRef.current
    const article = articleRef.current
    const scroll = scrollRef.current
    if (!button || !article || !scroll) return null
    const buttonRect = button.getBoundingClientRect()
    const articleRect = article.getBoundingClientRect()
    const scrollRect = scroll.getBoundingClientRect()
    const top = Math.round(buttonRect.bottom + 2)
    const height = Math.max(0, Math.round(scrollRect.bottom - top))
    return {
      left: Math.round(articleRect.right),
      top,
      height,
    }
  }, [articleRef, scrollRef])

  useEffect(() => () => cleanupRef.current?.(), [])

  const onPointerDown = (event: ReactPointerEvent<HTMLButtonElement>) => {
    if (disabled || event.button !== 0) return
    const scroll = scrollRef.current
    const article = articleRef.current
    if (!scroll || !article) return

    const cs = getComputedStyle(scroll)
    const padLeft = parseFloat(cs.paddingLeft) || 0
    const padRight = parseFloat(cs.paddingRight) || 0
    const contentWidth = scroll.clientWidth - padLeft - padRight
    if (contentWidth <= 0) return

    event.preventDefault()
    cleanupRef.current?.()

    const startX = event.clientX
    const startWidth = clampWritingWidth(width)
    let currentWidth = startWidth
    const releaseCursor = holdResizeCursor('ew')

    setDragWidth(startWidth)
    setGuide(measureGuide())

    const finish = (commit: boolean) => {
      window.removeEventListener('pointermove', onMove)
      window.removeEventListener('pointerup', onUp)
      window.removeEventListener('pointercancel', onCancel)
      window.removeEventListener('keydown', onKeyDown)
      releaseCursor()
      article.style.removeProperty('--writing-width')
      cleanupRef.current = null
      setDragWidth(null)
      setGuide(null)
      if (commit && currentWidth !== startWidth) {
        onChange(currentWidth)
      }
    }

    const onMove = (moveEvent: PointerEvent) => {
      const next = computeDraggedWidth(startWidth, moveEvent.clientX - startX, contentWidth)
      if (next !== currentWidth) {
        currentWidth = next
        article.style.setProperty('--writing-width', `${next}%`)
        setDragWidth(next)
      }
      setGuide(measureGuide())
    }

    const onUp = () => finish(true)
    const onCancel = () => finish(false)
    const onKeyDown = (keyEvent: globalThis.KeyboardEvent) => {
      if (keyEvent.key === 'Escape') {
        keyEvent.preventDefault()
        finish(false)
      }
    }

    window.addEventListener('pointermove', onMove)
    window.addEventListener('pointerup', onUp)
    window.addEventListener('pointercancel', onCancel)
    window.addEventListener('keydown', onKeyDown)
    cleanupRef.current = () => finish(false)
  }

  const onKeyDown = (event: KeyboardEvent<HTMLButtonElement>) => {
    if (disabled) return
    const step = event.shiftKey ? 5 : 2
    let next: number | null = null
    if (event.key === 'ArrowRight' || event.key === 'ArrowUp') next = clampWritingWidth(width + step)
    else if (event.key === 'ArrowLeft' || event.key === 'ArrowDown') next = clampWritingWidth(width - step)
    else if (event.key === 'Home') next = MIN_WRITING_WIDTH
    else if (event.key === 'End') next = MAX_WRITING_WIDTH
    if (next === null) return
    event.preventDefault()
    if (next !== width) onChange(next)
  }

  const onDoubleClick = () => {
    if (disabled) return
    const scroll = scrollRef.current
    if (!scroll) return
    const cs = getComputedStyle(scroll)
    const contentWidth =
      scroll.clientWidth - (parseFloat(cs.paddingLeft) || 0) - (parseFloat(cs.paddingRight) || 0)
    const target = comfortableWritingWidth(contentWidth)
    const current = clampWritingWidth(width)
    const next = Math.abs(current - target) <= 2 ? MAX_WRITING_WIDTH : target
    if (next !== current) onChange(next)
  }

  const displayWidth = dragWidth ?? clampWritingWidth(width)
  const dragging = dragWidth !== null

  return (
    <span className={`note-width-ruler-wrap${dragging ? ' is-dragging' : ''}`}>
      {dragging && (
        <span className="note-width-readout" aria-live="polite">
          {displayWidth}%
        </span>
      )}
      <AppTooltip
        instant
        label={`Drag to adjust writing width (${displayWidth}%) · Double-click for comfortable width`}
        disabled={disabled || dragging}
      >
        <button
          ref={buttonRef}
          type="button"
          role="slider"
          className={`note-width-ruler${dragging ? ' is-dragging' : ''}`}
          aria-label="Writing width"
          aria-valuemin={MIN_WRITING_WIDTH}
          aria-valuemax={MAX_WRITING_WIDTH}
          aria-valuenow={displayWidth}
          aria-valuetext={`${displayWidth}%`}
          disabled={disabled}
          onPointerDown={onPointerDown}
          onDoubleClick={onDoubleClick}
          onKeyDown={onKeyDown}
        >
          <Ruler aria-hidden="true" />
        </button>
      </AppTooltip>
      {dragging &&
        guide &&
        createPortal(
          <div
            className="note-width-guide"
            aria-hidden="true"
            style={{
              left: `${guide.left}px`,
              top: `${guide.top}px`,
              height: `${guide.height}px`,
            }}
          />,
          document.body,
        )}
    </span>
  )
}
