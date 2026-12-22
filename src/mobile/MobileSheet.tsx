import { useRef, type PointerEvent, type ReactNode } from 'react'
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
  const drag = useRef<{ id: number; start: number; at: number; time: number; speed: number }>(
    undefined,
  )
  // The header is the handle, so the sheet's scrolling content keeps its own gestures.
  const offset = (event: PointerEvent) => Math.max(0, event.clientY - drag.current!.start)
  const place = (value: number) => {
    content.current!.style.transform = value ? `translateY(${value}px)` : ''
  }
  const onPointerDown = (event: PointerEvent<HTMLElement>) => {
    if (!event.isPrimary || (event.target as Element).closest('button')) return
    event.currentTarget.setPointerCapture(event.pointerId)
    drag.current = { id: event.pointerId, start: event.clientY, at: 0, time: event.timeStamp, speed: 0 }
    content.current!.style.animation = 'none'
  }
  const onPointerMove = (event: PointerEvent<HTMLElement>) => {
    const current = drag.current
    if (!current || current.id !== event.pointerId) return
    const at = offset(event)
    const elapsed = event.timeStamp - current.time
    if (elapsed > 0) current.speed = Math.abs(at - current.at) / elapsed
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
    const distance = Math.abs(current.at)
    const from = { transform: `translateY(${current.at}px)` }
    place(0)
    if (
      event.type === 'pointerup' &&
      (distance > size * dismissFraction || (distance > 24 && current.speed > flickSpeed))
    ) {
      element.style.transform = `translateY(${size}px)`
      animate(
        element,
        [from, { transform: `translateY(${size}px)` }],
        motion.sheet,
        close,
      )
    } else if (distance) {
      animate(element, [from, { transform: 'translateY(0)' }], motion.sheet)
    }
  }
  return (
    <Dialog.Root
      open
      onOpenChange={(open) => {
        if (!open) close()
      }}
    >
      <Dialog.Portal>
        <Dialog.Overlay className="mobile-scrim" />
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
          <Dialog.Description className="sr-only">
            {`${title} options`}
          </Dialog.Description>
          {children}
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  )
}
