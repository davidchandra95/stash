import {
  useCallback,
  useLayoutEffect,
  useRef,
  type ReactNode,
  type RefObject,
  type SyntheticEvent,
} from 'react'
import * as Popover from '@radix-ui/react-popover'
import { ArrowLeft, Check } from '../icons'
import { animate, motion } from '../motion'

/** Track the invoking control for actions reached through an icon, a row hold or the keyboard.
 * Nested choices stay attached to the original trigger when the first menu is replaced. */
export function usePopupAnchor() {
  const anchor = useRef<HTMLElement>(null)
  const capture = (event: SyntheticEvent) => {
    if (!(event.target instanceof Element) || event.target.closest('.mobile-popup')) return
    anchor.current = event.target.closest<HTMLElement>('button,.mobile-task-row,.mobile-note-row')
  }
  return { anchor, capture }
}

export function PopupChoice({
  selected,
  disabled,
  onClick,
  children,
}: {
  selected: boolean
  disabled?: boolean
  onClick: () => void
  children: ReactNode
}) {
  return (
    <Popover.Close
      aria-pressed={selected}
      className="mobile-choice"
      disabled={disabled}
      onClick={onClick}
    >
      {children}
      {selected && <Check aria-hidden="true" className="mobile-choice-check" />}
    </Popover.Close>
  )
}

/** Short actions open at their source. Radix flips and clamps the menu to the visual viewport. */
export default function MobilePopup({
  anchor,
  title,
  close,
  children,
  onBack,
  backLabel = 'Back',
  keepInput = false,
  side = 'bottom',
  sideOffset = 4,
}: {
  anchor: RefObject<HTMLElement | null>
  title: string
  close: () => void
  children: ReactNode
  onBack?: () => void
  backLabel?: string
  keepInput?: boolean
  side?: 'top' | 'bottom'
  sideOffset?: number
}) {
  const content = useRef<HTMLDivElement>(null)
  const closing = useRef(false)
  const previous = useRef(title)
  // Placement runs after autofocus. The keyboard can also change the available height.
  // Reveal the checked row once the menu has its actual bounds, without scrolling on every render.
  const attachMenu = useCallback((menu: HTMLDivElement | null) => {
    content.current = menu
    if (!menu || typeof ResizeObserver === 'undefined') return
    const observer = new ResizeObserver(() => {
      menu
        .querySelector<HTMLElement>('.mobile-choice[aria-pressed="true"]')
        ?.scrollIntoView?.({ block: 'center', inline: 'nearest', behavior: 'instant' })
    })
    observer.observe(menu)
    return () => {
      observer.disconnect()
      content.current = null
    }
  }, [])
  useLayoutEffect(() => {
    if (previous.current === title) return
    previous.current = title
    const body = content.current?.lastElementChild
    if (!(body instanceof HTMLElement)) return
    body.scrollTop = 0
    const animation = animate(
      body,
      [
        { opacity: 0.3, translate: '0 5px' },
        { opacity: 1, translate: '0 0' },
      ],
      motion.menu,
    )
    return () => animation?.cancel()
  }, [title])
  const dismiss = () => {
    const element = content.current
    if (!element || closing.current) return
    closing.current = true
    element.setAttribute('inert', '')
    animate(
      element,
      [
        { opacity: 1, scale: 1 },
        { opacity: 0, scale: 0.95 },
      ],
      motion.menu,
      () => {
        if (element.isConnected) close()
      },
      'forwards',
    )
  }
  return (
    <Popover.Root
      open
      modal
      onOpenChange={(open) => {
        if (!open) dismiss()
      }}
    >
      <Popover.Anchor virtualRef={anchor} />
      <Popover.Portal>
        <Popover.Content
          ref={attachMenu}
          className="mobile-popup"
          aria-label={title}
          align="start"
          side={side}
          sideOffset={sideOffset}
          collisionPadding={10}
          onMouseDown={keepInput ? (event) => event.preventDefault() : undefined}
          onOpenAutoFocus={(event) => {
            const keyboard = document.documentElement.dataset.mobileFocusInput === 'keyboard'
            const selected = content.current?.querySelector<HTMLElement>(
              '.mobile-choice[aria-pressed="true"]',
            )
            if (!keyboard || selected) event.preventDefault()
            if (keyboard) selected?.focus({ preventScroll: true })
          }}
          onCloseAutoFocus={(event) => {
            event.preventDefault()
            if (document.documentElement.dataset.mobileFocusInput === 'keyboard')
              anchor.current?.focus({ preventScroll: true })
          }}
        >
          {onBack && (
            <button
              type="button"
              className="mobile-popup-back"
              aria-label={backLabel}
              onClick={onBack}
            >
              <ArrowLeft aria-hidden="true" />
              {title}
            </button>
          )}
          {children}
        </Popover.Content>
      </Popover.Portal>
    </Popover.Root>
  )
}
