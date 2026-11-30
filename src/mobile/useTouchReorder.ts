import { useEffect, useRef, useState, type PointerEvent as ReactPointerEvent } from 'react'

/** Pixels the finger must travel before a press on the grip becomes a drag. */
const threshold = 6
/** Distance from the scroller's edge where the list starts scrolling under the finger. */
const edge = 56
const maxStep = 14

export interface TouchReorder {
  /** The row being dragged once the finger has moved past the threshold. */
  id: string | null
  /** Where it would land among the other rows: 0 is before the first. */
  index: number
  /** Vertical distance the dragged row follows the finger, scrolling included. */
  offset: number
  /** Spread on the grip: a press on it starts a drag. */
  handle: (id: string) => { onPointerDown: (event: ReactPointerEvent<HTMLElement>) => void }
}

interface Latest {
  rows: () => HTMLElement[]
  onDrop: (id: string, index: number) => void
}
interface Session {
  id: string
  pointer: number
  startY: number
  startScroll: number
  y: number
  active: boolean
  scroller: HTMLElement | null
  frame: number
}
type Position = { id: string; index: number; offset: number } | null

/** One drag at a time; the handlers are created once so their listeners can always be removed. */
function createDrag(latest: { current: Latest }, show: (position: Position) => void) {
  let session: Session | null = null
  const landing = (s: Session) =>
    latest.current
      .rows()
      .filter((row) => row.dataset.taskId !== s.id)
      .filter((row) => {
        const rect = row.getBoundingClientRect()
        return s.y > rect.top + rect.height / 2
      }).length
  const measure = () => {
    const s = session
    if (!s?.active) return
    const scrolled = (s.scroller?.scrollTop ?? 0) - s.startScroll
    show({ id: s.id, index: landing(s), offset: s.y - s.startY + scrolled })
  }
  const tick = () => {
    const s = session
    if (!s) return
    if (s.active && s.scroller) {
      const rect = s.scroller.getBoundingClientRect()
      const step =
        s.y < rect.top + edge
          ? -Math.min(maxStep, (rect.top + edge - s.y) / 4 + 2)
          : s.y > rect.bottom - edge
            ? Math.min(maxStep, (s.y - (rect.bottom - edge)) / 4 + 2)
            : 0
      if (step) {
        const before = s.scroller.scrollTop
        s.scroller.scrollTop += step
        if (s.scroller.scrollTop !== before) measure()
      }
    }
    s.frame = requestAnimationFrame(tick)
  }
  const end = (commit: boolean) => {
    const s = session
    if (!s) return
    session = null
    cancelAnimationFrame(s.frame)
    window.removeEventListener('pointermove', move)
    window.removeEventListener('pointerup', up)
    window.removeEventListener('pointercancel', cancel)
    if (commit && s.active) latest.current.onDrop(s.id, landing(s))
    show(null)
  }
  const move = (event: PointerEvent) => {
    const s = session
    if (!s || event.pointerId !== s.pointer) return
    s.y = event.clientY
    if (!s.active) {
      if (Math.abs(s.y - s.startY) < threshold) return
      s.active = true
    }
    event.preventDefault()
    measure()
  }
  const up = (event: PointerEvent) => {
    if (event.pointerId === session?.pointer) end(true)
  }
  const cancel = (event: PointerEvent) => {
    if (event.pointerId === session?.pointer) end(false)
  }
  return {
    start(id: string, event: ReactPointerEvent<HTMLElement>) {
      if (event.button !== 0 || session) return
      const scroller = event.currentTarget.closest<HTMLElement>('.mobile-project-scroll')
      event.currentTarget.setPointerCapture?.(event.pointerId)
      session = {
        id,
        pointer: event.pointerId,
        startY: event.clientY,
        startScroll: scroller?.scrollTop ?? 0,
        y: event.clientY,
        active: false,
        scroller,
        frame: requestAnimationFrame(tick),
      }
      window.addEventListener('pointermove', move)
      window.addEventListener('pointerup', up)
      window.addEventListener('pointercancel', cancel)
    },
    dispose: () => end(false),
  }
}

/**
 * Drag-to-reorder for rows with a grip. Only the grip has `touch-action: none`, so scrolling
 * the list anywhere else is unaffected. `rows` returns the group's row elements (each with
 * `data-task-id`); `onDrop` receives the row and its new index among the others.
 */
export function useTouchReorder(
  rows: () => HTMLElement[],
  onDrop: (id: string, index: number) => void,
): TouchReorder {
  const [position, setPosition] = useState<Position>(null)
  const latest = useRef<Latest>({ rows, onDrop })
  latest.current = { rows, onDrop }
  const drag = useRef<ReturnType<typeof createDrag> | null>(null)
  drag.current ??= createDrag(latest, setPosition)
  useEffect(() => {
    const current = drag.current!
    return () => current.dispose()
  }, [])
  return {
    id: position?.id ?? null,
    index: position?.index ?? 0,
    offset: position?.offset ?? 0,
    handle: (id) => ({ onPointerDown: (event) => drag.current!.start(id, event) }),
  }
}
