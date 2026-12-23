import { useLayoutEffect, useRef, type PointerEvent, type ReactNode } from 'react'
import * as Dialog from '@radix-ui/react-dialog'
import { ArrowLeft, X } from '../icons'
import { animate, motion } from '../motion'

/** Dragging the header this far (or flicking it) dismisses the sheet. */
const dismissFraction = 0.3
const flickSpeed = 0.5 // px per ms

/** A bottom sheet. Theme comes from <html data-theme>. */
export default function MobileSheet({
  title,
  close,
  children,
  onBack,
  backLabel = 'Back',
  done,
}: {
  title: string
  close: () => void
  children: ReactNode
  /** Returns from a page inside the sheet to its first page. */
  onBack?: () => void
  backLabel?: string
  /** Edits save as they are made, so closing reads as Done instead of a cross. */
  done?: boolean
}) {
  const content = useRef<HTMLDivElement>(null)
  const scrim = useRef<HTMLDivElement>(null)
  const closing = useRef(false)
  const previous = useRef(title)
  useLayoutEffect(() => {
    if (previous.current === title) return
    previous.current = title
    const body = content.current?.lastElementChild
    if (!(body instanceof HTMLElement)) return
    body.scrollTop = 0
    const animation = animate(
      body,
      [
        { opacity: 0.4, translate: '0 8px' },
        { opacity: 1, translate: '0 0' },
      ],
      motion.row,
    )
    return () => animation?.cancel()
  }, [title])
  const dismiss = (distance = 0) => {
    const element = content.current
    if (!element || closing.current) return
    closing.current = true
    element.setAttribute('inert', '')
    element.style.animation = 'none'
    if (scrim.current) {
      animate(scrim.current, [{ opacity: 1 }, { opacity: 0 }], motion.press, undefined, 'forwards')
    }
    animate(
      element,
      [{ transform: `translateY(${distance}px)` }, { transform: 'translateY(100%)' }],
      motion.press,
      () => {
        if (element.isConnected) close()
      },
      'forwards',
    )
  }
  const drag = useRef<{ id: number; start: number; at: number; time: number; speed: number }>(
    undefined,
  )
  // The header is the handle, so the sheet's scrolling content keeps its own gestures.
  const offset = (event: PointerEvent) => Math.max(0, event.clientY - drag.current!.start)
  const place = (value: number) => {
    content.current!.style.transform = value ? `translateY(${value}px)` : ''
  }
  const onPointerDown = (event: PointerEvent<HTMLElement>) => {
    if (closing.current || !event.isPrimary || (event.target as Element).closest('button')) return
    event.currentTarget.setPointerCapture(event.pointerId)
    drag.current = {
      id: event.pointerId,
      start: event.clientY,
      at: 0,
      time: event.timeStamp,
      speed: 0,
    }
    content.current!.style.animation = 'none'
  }
  const onPointerMove = (event: PointerEvent<HTMLElement>) => {
    const current = drag.current
    if (!current || current.id !== event.pointerId) return
    const at = offset(event)
    const elapsed = event.timeStamp - current.time
    if (elapsed > 0) current.speed = (at - current.at) / elapsed
    current.at = at
    current.time = event.timeStamp
    place(at)
  }
  const onPointerUp = (event: PointerEvent<HTMLElement>) => {
    const current = drag.current
    if (!current || current.id !== event.pointerId) return
    drag.current = undefined
    const element = content.current!
    const size = element.offsetHeight
    const distance = current.at
    const from = { transform: `translateY(${current.at}px)` }
    place(0)
    if (
      event.type === 'pointerup' &&
      (distance > size * dismissFraction ||
        (distance > 24 && event.timeStamp - current.time < 100 && current.speed > flickSpeed))
    ) {
      dismiss(distance)
    } else if (distance) {
      animate(element, [from, { transform: 'translateY(0)' }], motion.sheet)
    }
  }
  return (
    <Dialog.Root
      open
      onOpenChange={(open) => {
        if (!open) dismiss()
      }}
    >
      <Dialog.Portal>
        <Dialog.Overlay ref={scrim} className="mobile-scrim" />
        <Dialog.Content
          ref={content}
          className="mobile-sheet"
          onOpenAutoFocus={(e) => {
            e.preventDefault()
          }}
          onCloseAutoFocus={(e) => e.preventDefault()}
        >
          <header
            className="mobile-sheet-handle"
            onPointerDown={onPointerDown}
            onPointerMove={onPointerMove}
            onPointerUp={onPointerUp}
            onPointerCancel={onPointerUp}
          >
            {onBack && (
              <button className="icon-btn" aria-label={backLabel} onClick={onBack}>
                <ArrowLeft aria-hidden="true" />
              </button>
            )}
            <Dialog.Title>{title}</Dialog.Title>
            {done ? (
              <Dialog.Close className="mobile-sheet-done">Done</Dialog.Close>
            ) : (
              <Dialog.Close className="icon-btn" aria-label={`Close ${title}`}>
                <X aria-hidden="true" />
              </Dialog.Close>
            )}
          </header>
          <Dialog.Description className="sr-only">{`${title} options`}</Dialog.Description>
          {children}
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  )
}
