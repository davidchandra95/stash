import {
  useEffect,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
  type CSSProperties,
  type KeyboardEvent,
  type PointerEvent,
  type RefObject,
} from 'react'
import {
  contentsLimits,
  normalizeContentsWidth,
  visibleContentsWidth,
  type SidePanelLimits,
} from './contentsWidth'

type Session = {
  pointerId: number
  startX: number
  startWidth: number
  original: number
  element: HTMLElement
}

export function useContentsResize({
  workspaceRef,
  paintTargetRef,
  onPaint,
  savedWidth,
  disabled,
  onCommit,
  side = 'right',
  reserveWidth,
  adaptive = false,
  workspaceKey,
  limits = contentsLimits,
  label = 'Resize table of contents',
  className = 'contents-resizer',
}: {
  workspaceRef: RefObject<HTMLElement | null>
  /** Element receiving `--contents-width` during pointer drags. Defaults to `workspaceRef`. */
  paintTargetRef?: RefObject<HTMLElement | null>
  /** Custom direct DOM painter during pointer drags (e.g. for inline `width` slots). */
  onPaint?: (width: number) => void
  savedWidth: number | undefined
  disabled: boolean
  onCommit: (width: number) => void
  side?: 'left' | 'right'
  reserveWidth?: (workspaceWidth: number) => number
  /** Notes can overlay instead of reducing the surrounding workspace panes. */
  adaptive?: boolean
  /** Changes when `workspaceRef` moves to another element. */
  workspaceKey?: unknown
  limits?: SidePanelLimits
  label?: string
  className?: string
}) {
  const [preferred, setPreferred] = useState(
    () => normalizeContentsWidth(savedWidth, limits) ?? limits.initial,
  )
  const preferredRef = useRef(preferred)
  // The live width is kept in a ref. State changes only when it changes the layout below,
  // so resizing neighbouring panes does not re-render the workspace on every pixel.
  const workspaceWidth = useRef(0)
  const [, setLayoutWidth] = useState(0)
  const [resizing, setResizing] = useState(false)
  const session = useRef<Session | null>(null)
  const latest = useRef({ disabled, onCommit, onPaint })
  latest.current = { disabled, onCommit, onPaint }

  const setWidth = (width: number) => {
    preferredRef.current = width
    setPreferred(width)
  }

  useLayoutEffect(() => {
    if (!session.current) setWidth(normalizeContentsWidth(savedWidth, limits) ?? limits.initial)
  }, [savedWidth])

  const documentSpace = (width: number) => width - (reserveWidth?.(width) ?? 0)
  const layoutFor = (width: number, preferredWidth: number) => {
    const overlay =
      adaptive && width > 0 && documentSpace(width) < preferredWidth + limits.minimumContent
    const shown = overlay
      ? Math.min(preferredWidth, documentSpace(width))
      : visibleContentsWidth(preferredWidth, documentSpace(width), limits)
    return { overlay, shown }
  }
  const latestLayout = useRef(layoutFor)
  latestLayout.current = layoutFor

  const paint = (width: number) => {
    if (latest.current.onPaint) {
      latest.current.onPaint(width)
      return
    }
    ;(paintTargetRef?.current ?? workspaceRef.current)?.style.setProperty(
      '--contents-width',
      `${width}px`,
    )
  }

  const updateAria = (element: HTMLElement, width: number) => {
    element.setAttribute('aria-valuenow', String(width))
    element.setAttribute('aria-valuetext', `${width} pixels`)
  }

  const finish = (cancelled: boolean) => {
    const active = session.current
    if (!active) return
    session.current = null
    if (active.element.hasPointerCapture?.(active.pointerId))
      active.element.releasePointerCapture(active.pointerId)
    setResizing(false)
    if (cancelled) {
      const restored = latestLayout.current(workspaceWidth.current, active.original).shown
      // React may already hold these values, so restore what the drag painted directly too.
      paint(restored)
      updateAria(active.element, restored)
      setWidth(active.original)
      return
    }
    const committed = preferredRef.current
    const shownAfter = latestLayout.current(workspaceWidth.current, committed).shown
    paint(shownAfter)
    updateAria(active.element, shownAfter)
    setWidth(committed)
    latest.current.onCommit(committed)
  }
  const latestFinish = useRef(finish)
  latestFinish.current = finish

  useLayoutEffect(() => {
    const workspace = workspaceRef.current
    if (!workspace) return
    const measure = () => {
      const width = Math.round(workspace.getBoundingClientRect().width)
      const computeLayout = latestLayout.current
      const firstMeasure = workspaceWidth.current === 0
      const previous = computeLayout(workspaceWidth.current, preferredRef.current)
      workspaceWidth.current = width
      const next = computeLayout(width, preferredRef.current)
      if (session.current && next.overlay) latestFinish.current(true)
      const settled = computeLayout(width, preferredRef.current)
      // The first render had no width, so the divider's maximum needs this one too.
      if (
        firstMeasure ||
        previous.overlay !== settled.overlay ||
        previous.shown !== settled.shown
      )
        setLayoutWidth(width)
    }
    measure()
    const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(measure)
    observer?.observe(workspace)
    window.addEventListener('resize', measure)
    return () => {
      observer?.disconnect()
      window.removeEventListener('resize', measure)
    }
  }, [workspaceRef, workspaceKey])

  const measureAvailableWidth = () => {
    const measured = Math.round(workspaceRef.current?.getBoundingClientRect().width ?? 0)
    if (measured) workspaceWidth.current = measured
    return workspaceWidth.current
  }
  const maximum = (width = workspaceWidth.current) =>
    Math.max(
      limits.minimum,
      Math.min(limits.maximum, documentSpace(width) - limits.minimumContent),
    )
  const { overlay, shown } = layoutFor(workspaceWidth.current, preferred)
  const direction = side === 'left' ? 1 : -1

  useEffect(() => {
    const cancel = () => latestFinish.current(true)
    const keydown = (event: globalThis.KeyboardEvent) => {
      if (event.key === 'Escape' && session.current) {
        event.preventDefault()
        cancel()
      }
    }
    window.addEventListener('blur', cancel)
    window.addEventListener('keydown', keydown)
    return () => {
      window.removeEventListener('blur', cancel)
      window.removeEventListener('keydown', keydown)
      cancel()
    }
  }, [])

  useEffect(() => {
    if (disabled || overlay) finish(true)
  }, [disabled, overlay])

  const handlers = {
    onKeyDown: (event: KeyboardEvent<HTMLElement>) => {
      if (event.key === 'Escape' && session.current) {
        event.preventDefault()
        event.stopPropagation()
        finish(true)
        return
      }
      if (latest.current.disabled || !['ArrowLeft', 'ArrowRight'].includes(event.key)) return
      event.preventDefault()
      const currentWidth = measureAvailableWidth()
      const currentShown = layoutFor(currentWidth, preferredRef.current).shown
      const step = (event.key === 'ArrowRight' ? direction : -direction) * (event.shiftKey ? 32 : 8)
      const width = Math.max(limits.minimum, Math.min(maximum(currentWidth), currentShown + step))
      setWidth(width)
      latest.current.onCommit(width)
    },
    onPointerDown: (event: PointerEvent<HTMLElement>) => {
      if (latest.current.disabled || event.button !== 0) return
      event.preventDefault()
      const currentWidth = measureAvailableWidth()
      const currentShown = layoutFor(currentWidth, preferredRef.current).shown
      session.current = {
        pointerId: event.pointerId,
        startX: event.clientX,
        startWidth: currentShown,
        original: preferredRef.current,
        element: event.currentTarget,
      }
      event.currentTarget.setPointerCapture?.(event.pointerId)
      event.currentTarget.focus({ preventScroll: true })
      setResizing(true)
    },
    onPointerMove: (event: PointerEvent<HTMLElement>) => {
      const active = session.current
      if (!active || active.pointerId !== event.pointerId) return
      const next = Math.max(
        limits.minimum,
        Math.min(
          maximum(workspaceWidth.current),
          Math.round(active.startWidth + direction * (event.clientX - active.startX)),
        ),
      )
      // Dragging paints directly; React state updates once when the drag ends.
      preferredRef.current = next
      paint(next)
      updateAria(active.element, next)
    },
    onPointerUp: (event: PointerEvent<HTMLElement>) => {
      if (session.current?.pointerId === event.pointerId) finish(false)
    },
    onPointerCancel: (event: PointerEvent<HTMLElement>) => {
      if (session.current?.pointerId === event.pointerId) finish(true)
    },
    onLostPointerCapture: () => finish(true),
  }
  // Stable props, so views holding them re-render only when the divider's values change.
  const latestHandlers = useRef(handlers)
  latestHandlers.current = handlers
  const stableHandlers = useMemo(
    () => ({
      onKeyDown: (event: KeyboardEvent<HTMLElement>) => latestHandlers.current.onKeyDown(event),
      onPointerDown: (event: PointerEvent<HTMLElement>) =>
        latestHandlers.current.onPointerDown(event),
      onPointerMove: (event: PointerEvent<HTMLElement>) =>
        latestHandlers.current.onPointerMove(event),
      onPointerUp: (event: PointerEvent<HTMLElement>) => latestHandlers.current.onPointerUp(event),
      onPointerCancel: (event: PointerEvent<HTMLElement>) =>
        latestHandlers.current.onPointerCancel(event),
      onLostPointerCapture: () => latestHandlers.current.onLostPointerCapture(),
    }),
    [],
  )
  const maximumWidth = maximum()
  const dividerProps = useMemo(
    () => ({
      className,
      role: 'separator' as const,
      'aria-orientation': 'vertical' as const,
      'aria-label': label,
      'aria-valuemin': limits.minimum,
      'aria-valuemax': maximumWidth,
      'aria-valuenow': shown,
      'aria-valuetext': `${shown} pixels`,
      'aria-disabled': disabled || undefined,
      tabIndex: disabled ? -1 : 0,
      ...stableHandlers,
    }),
    [className, label, limits.minimum, maximumWidth, shown, disabled, stableHandlers],
  )

  return {
    cssVariables: { '--contents-width': `${shown}px` } as CSSProperties,
    dividerProps,
    resizing,
    visibleWidth: shown,
    overlay,
  }
}
