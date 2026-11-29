import {
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type CSSProperties,
  type KeyboardEvent,
  type PointerEvent,
  type RefObject,
} from 'react'
import {
  clamp,
  effectivePaneWidths,
  normalizePaneWidths,
  paneBounds,
  type PaneKind,
  type PaneLayoutContext,
  type PaneWidths,
} from './paneLayout'

type Measurements = PaneWidths & {
  app: number
  rail: number
  defaultSidebar: number
  defaultNoteList: number
}

type ResizeSession = {
  pane: PaneKind
  pointerId: number
  startX: number
  startWidth: number
  original: PaneWidths | undefined
  draft: PaneWidths
  element: HTMLElement
}

const emptyMeasurements: Measurements = {
  app: 0,
  rail: 0,
  sidebar: 0,
  noteList: 0,
  defaultSidebar: 0,
  defaultNoteList: 0,
}

function sameMeasurements(a: Measurements, b: Measurements) {
  return (
    a.app === b.app &&
    a.rail === b.rail &&
    a.sidebar === b.sidebar &&
    a.noteList === b.noteList &&
    a.defaultSidebar === b.defaultSidebar &&
    a.defaultNoteList === b.defaultNoteList
  )
}

function width(element: HTMLElement | null) {
  return Math.round(element?.getBoundingClientRect().width ?? 0)
}

export function usePaneResize({
  appRef,
  savedWidths,
  sidebarVisible,
  noteListVisible,
  disabled,
  onCommit,
}: {
  appRef: RefObject<HTMLElement | null>
  savedWidths: PaneWidths | undefined
  sidebarVisible: boolean
  noteListVisible: boolean
  disabled: boolean
  onCommit: (widths: PaneWidths) => void
}) {
  const [preferred, setPreferred] = useState<PaneWidths | undefined>(() =>
    normalizePaneWidths(savedWidths),
  )
  const preferredRef = useRef(preferred)
  const [measurements, setMeasurements] = useState<Measurements>(emptyMeasurements)
  const measurementsRef = useRef<Measurements>(emptyMeasurements)
  const [resizing, setResizing] = useState(false)
  const session = useRef<ResizeSession | null>(null)
  const latest = useRef({
    sidebarVisible,
    noteListVisible,
    disabled,
    onCommit,
  })
  latest.current = {
    sidebarVisible,
    noteListVisible,
    disabled,
    onCommit,
  }
  const savedKey = savedWidths ? `${savedWidths.sidebar}:${savedWidths.noteList}` : ''

  const updatePreferred = (next: PaneWidths | undefined) => {
    preferredRef.current = next
    setPreferred(next)
  }

  useLayoutEffect(() => {
    if (!session.current) updatePreferred(normalizePaneWidths(savedWidths))
  }, [savedKey])

  const measure = () => {
    const app = appRef.current
    const defaults = app ? getComputedStyle(app) : undefined
    const sidebar = width(app?.querySelector<HTMLElement>(':scope > .sidebar') ?? null)
    const noteList = width(app?.querySelector<HTMLElement>(':scope > .note-list') ?? null)
    const current = measurementsRef.current
    // Hidden tracks measure zero, but their last width remains the restore target.
    const measured: Measurements = {
      app: width(app),
      rail: width(app?.querySelector<HTMLElement>(':scope > .activity-rail') ?? null),
      sidebar: sidebar || current.sidebar,
      noteList: noteList || current.noteList,
      defaultSidebar: Number.parseFloat(defaults?.getPropertyValue('--sidebar-width') ?? '') || 0,
      defaultNoteList: Number.parseFloat(defaults?.getPropertyValue('--list-width') ?? '') || 0,
    }
    if (sameMeasurements(current, measured)) return
    measurementsRef.current = measured
    setMeasurements(measured)
  }

  useLayoutEffect(() => {
    measure()
    const app = appRef.current
    const observer =
      app && typeof ResizeObserver !== 'undefined' ? new ResizeObserver(() => measure()) : undefined
    if (observer && app) observer.observe(app)
    window.addEventListener('resize', measure)
    return () => {
      observer?.disconnect()
      window.removeEventListener('resize', measure)
    }
  }, [appRef])

  useLayoutEffect(() => {
    measure()
  }, [sidebarVisible, noteListVisible])

  const contextFor = (widths: PaneWidths, current = measurements): PaneLayoutContext => ({
    // The fixed activity rail is never available to resizable panes or the editor.
    appWidth: current.app - current.rail,
    sidebarVisible: latest.current.sidebarVisible,
    noteListVisible: latest.current.noteListVisible,
    sidebarWidth: widths.sidebar,
    noteListWidth: widths.noteList,
  })

  const visibleWidths = (current = measurements) => {
    // Grid targets include card margins and survive a collapsed zero-width track.
    const measured: PaneWidths = {
      sidebar: current.defaultSidebar || current.sidebar || 208,
      noteList: current.defaultNoteList || current.noteList || 272,
    }
    if (!preferredRef.current) return measured
    return effectivePaneWidths(preferredRef.current, contextFor(preferredRef.current, current))
  }

  const boundsFor = (widths: PaneWidths, current = measurements) =>
    paneBounds(contextFor(widths, current))

  const paint = (widths: PaneWidths | undefined, current = measurementsRef.current) => {
    const style = appRef.current?.style
    if (!style) return undefined
    if (!widths) {
      style.removeProperty('--sidebar-override')
      style.removeProperty('--list-override')
      return undefined
    }
    const effective = effectivePaneWidths(widths, contextFor(widths, current))
    style.setProperty('--sidebar-override', `${effective.sidebar}px`)
    style.setProperty('--list-override', `${effective.noteList}px`)
    return effective
  }

  const move = (clientX: number) => {
    const active = session.current
    if (!active) return
    const current = measurementsRef.current
    const visible = effectivePaneWidths(active.draft, contextFor(active.draft, current))
    const bounds = boundsFor(visible, current)[active.pane]
    const next = {
      ...active.draft,
      [active.pane]: clamp(Math.round(active.startWidth + clientX - active.startX), bounds),
    }
    active.draft = next
    // Dragging paints the grid directly; React state changes once, when the drag ends.
    preferredRef.current = next
    const effective = paint(next, current) ?? effectivePaneWidths(next, contextFor(next, current))
    const pane = effective[active.pane]
    active.element.setAttribute('aria-valuenow', String(pane))
    active.element.setAttribute('aria-valuetext', `${pane} pixels`)
  }

  const finish = (cancelled: boolean) => {
    const active = session.current
    if (!active) return
    session.current = null
    if (active.element.hasPointerCapture?.(active.pointerId))
      active.element.releasePointerCapture(active.pointerId)
    setResizing(false)
    if (cancelled) {
      // React may already hold these values, so restore what the drag painted directly too.
      paint(active.original, measurementsRef.current)
      updatePreferred(active.original)
      const pane = visibleWidths(measurementsRef.current)[active.pane]
      active.element.setAttribute('aria-valuenow', String(pane))
      active.element.setAttribute('aria-valuetext', `${pane} pixels`)
      return
    }
    updatePreferred(active.draft)
    latest.current.onCommit(active.draft)
  }

  useEffect(() => {
    const cancel = () => finish(true)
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

  const resizeWithKeyboard = (pane: PaneKind, event: KeyboardEvent<HTMLElement>) => {
    if (latest.current.disabled || !['ArrowLeft', 'ArrowRight'].includes(event.key)) return
    event.preventDefault()
    measure()
    const current = measurementsRef.current
    const visible = visibleWidths(current)
    const step = event.shiftKey ? 32 : 8
    const direction = event.key === 'ArrowLeft' ? -1 : 1
    const next = {
      ...(preferredRef.current ?? visible),
      [pane]: clamp(visible[pane] + direction * step, boundsFor(visible, current)[pane]),
    }
    updatePreferred(next)
    latest.current.onCommit(next)
  }

  const dividerProps = (pane: PaneKind) => {
    const visible = visibleWidths()
    const bounds = boundsFor(visible)[pane]
    const label = pane === 'sidebar' ? 'Resize notebooks sidebar' : 'Resize notes list'
    return {
      className: `pane-resizer pane-resizer--${pane}`,
      role: 'separator' as const,
      'aria-orientation': 'vertical' as const,
      'aria-label': label,
      'aria-valuemin': bounds.min,
      'aria-valuemax': bounds.max,
      'aria-valuenow': visible[pane],
      'aria-valuetext': `${visible[pane]} pixels`,
      'aria-disabled': latest.current.disabled || undefined,
      tabIndex: latest.current.disabled ? -1 : 0,
      onKeyDown: (event: KeyboardEvent<HTMLElement>) => resizeWithKeyboard(pane, event),
      onPointerDown: (event: PointerEvent<HTMLElement>) => {
        if (latest.current.disabled || event.button !== 0) return
        event.preventDefault()
        measure()
        const currentVisible = visibleWidths(measurementsRef.current)
        const element = event.currentTarget
        const initial = preferredRef.current ?? currentVisible
        session.current = {
          pane,
          pointerId: event.pointerId,
          startX: event.clientX,
          startWidth: currentVisible[pane],
          original: preferredRef.current,
          draft: initial,
          element,
        }
        element.setPointerCapture?.(event.pointerId)
        setResizing(true)
      },
      onPointerMove: (event: PointerEvent<HTMLElement>) => {
        if (session.current?.pointerId === event.pointerId) move(event.clientX)
      },
      onPointerUp: (event: PointerEvent<HTMLElement>) => {
        if (session.current?.pointerId === event.pointerId) finish(false)
      },
      onPointerCancel: (event: PointerEvent<HTMLElement>) => {
        if (session.current?.pointerId === event.pointerId) finish(true)
      },
      onLostPointerCapture: () => finish(true),
    }
  }

  const effective = preferred ? effectivePaneWidths(preferred, contextFor(preferred)) : undefined
  const cssVariables = effective
    ? ({
        '--sidebar-override': `${effective.sidebar}px`,
        '--list-override': `${effective.noteList}px`,
      } as CSSProperties)
    : ({} as CSSProperties)

  return { cssVariables, dividerProps, resizing }
}
