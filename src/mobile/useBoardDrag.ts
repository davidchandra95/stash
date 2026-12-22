import { useEffect, useRef, useState, type MouseEvent, type PointerEvent as ReactPointerEvent } from 'react'

/** A finger held this long without moving lifts the card; moving sooner is a scroll. */
const holdMs = 350
/** Pixels a finger may drift during the hold before the press counts as a scroll. */
const drift = 8
/** Pixels a mouse must travel before a press becomes a drag (a mouse has no scroll to protect). */
const threshold = 6
/** Distance from a scroller's edge where it starts scrolling under the finger. */
const edge = 56
const maxStep = 14

export interface BoardTarget {
  column: string
  /** Where the card would land among the column's other cards: 0 is before the first. */
  index: number
}
export interface BoardDrag {
  /** The lifted card, from the end of the hold until the finger is released. */
  id: string | null
  target: BoardTarget | null
  /** How far the card follows the finger, scrolling of the board and the page included. */
  dx: number
  dy: number
  /** Spread on a card: a long press (a mouse drag) on it lifts it. */
  handle: (id: string) => {
    onPointerDown: (event: ReactPointerEvent<HTMLElement>) => void
    onContextMenu: (event: MouseEvent<HTMLElement>) => void
  }
}

interface Latest {
  board: () => HTMLElement | null
  onDrop: (id: string, target: BoardTarget) => void
  onHold?: (id: string) => void
}
interface Session {
  id: string
  el: HTMLElement
  pointer: number
  touch: boolean
  startX: number
  startY: number
  x: number
  y: number
  startLeft: number
  startTop: number
  lifted: boolean
  /** The finger has carried the card past the drift allowed during the hold. */
  carried: boolean
  target: BoardTarget | null
  board: HTMLElement | null
  page: HTMLElement | null
  timer: number
  frame: number
}
type Position = { id: string; target: BoardTarget | null; dx: number; dy: number } | null

const blockScroll = (event: TouchEvent) => {
  if (event.cancelable) event.preventDefault()
}

/** One drag at a time; the handlers are created once so their listeners can always be removed. */
function createDrag(latest: { current: Latest }, show: (position: Position) => void) {
  let session: Session | null = null
  const aim = (s: Session) => {
    const board = s.board
    if (!board) return s.target
    const columns = [...board.querySelectorAll<HTMLElement>('[data-column]')]
    const over = columns.find((el) => {
      const rect = el.getBoundingClientRect()
      return s.x >= rect.left && s.x <= rect.right
    })
    // Between two columns the card keeps the one it was last over.
    if (!over) return s.target
    const cards = [...over.querySelectorAll<HTMLElement>('[data-task-id]')].filter(
      (card) => card.dataset.taskId !== s.id,
    )
    const index = cards.filter((card) => {
      const rect = card.getBoundingClientRect()
      return s.y > rect.top + rect.height / 2
    }).length
    return { column: over.dataset.column!, index }
  }
  const measure = () => {
    const s = session
    if (!s?.lifted) return
    s.target = aim(s)
    show({
      id: s.id,
      target: s.target,
      dx: s.x - s.startX + ((s.board?.scrollLeft ?? 0) - s.startLeft),
      dy: s.y - s.startY + ((s.page?.scrollTop ?? 0) - s.startTop),
    })
  }
  const steer = (scroller: HTMLElement | null, axis: 'x' | 'y', s: Session) => {
    if (!scroller) return
    const rect = scroller.getBoundingClientRect()
    const [at, from, to] = axis === 'x' ? [s.x, rect.left, rect.right] : [s.y, rect.top, rect.bottom]
    const step =
      at < from + edge
        ? -Math.min(maxStep, (from + edge - at) / 4 + 2)
        : at > to - edge
          ? Math.min(maxStep, (at - (to - edge)) / 4 + 2)
          : 0
    if (!step) return false
    const key = axis === 'x' ? 'scrollLeft' : 'scrollTop'
    const before = scroller[key]
    scroller[key] += step
    return scroller[key] !== before
  }
  const tick = () => {
    const s = session
    if (!s) return
    const moved = [steer(s.board, 'x', s), steer(s.page, 'y', s)]
    if (moved.some(Boolean)) measure()
    s.frame = requestAnimationFrame(tick)
  }
  const lift = () => {
    const s = session
    if (!s || s.lifted) return
    s.lifted = true
    s.el.setPointerCapture?.(s.pointer)
    if (s.touch) window.addEventListener('touchmove', blockScroll, { passive: false })
    navigator.vibrate?.(12)
    s.frame = requestAnimationFrame(tick)
    measure()
  }
  const swallowClick = (card: HTMLElement) => {
    // Letting go over the card would otherwise open it. The click follows at once, so the guard
    // goes after the click, or when another press begins. It only takes clicks on the card or
    // an ancestor of it, which is where the browser sends the click after a drag.
    const stop = (event: Event) => {
      const target = event.target as Node
      if (!card.contains(target) && !target.contains(card)) return
      event.stopPropagation()
      event.preventDefault()
    }
    const off = () => {
      window.clearTimeout(timer)
      window.removeEventListener('click', stop, true)
      window.removeEventListener('pointerdown', off, true)
    }
    const timer = window.setTimeout(off, 60)
    window.addEventListener('click', stop, true)
    window.addEventListener('pointerdown', off, { capture: true, once: true })
  }
  const end = (commit: boolean) => {
    const s = session
    if (!s) return
    session = null
    window.clearTimeout(s.timer)
    cancelAnimationFrame(s.frame)
    window.removeEventListener('pointermove', move)
    window.removeEventListener('pointerup', up)
    window.removeEventListener('pointercancel', cancel)
    window.removeEventListener('touchmove', blockScroll)
    if (s.lifted) {
      swallowClick(s.el)
      if (commit && s.touch && !s.carried) latest.current.onHold?.(s.id)
      else if (commit && s.target) latest.current.onDrop(s.id, s.target)
    }
    show(null)
  }
  const move = (event: PointerEvent) => {
    const s = session
    if (!s || event.pointerId !== s.pointer) return
    s.x = event.clientX
    s.y = event.clientY
    if (!s.lifted) {
      const far = Math.hypot(s.x - s.startX, s.y - s.startY)
      if (s.touch) {
        // The finger left before the hold ended: the browser takes it as a scroll.
        if (far > drift) end(false)
        return
      }
      if (far < threshold) return
      lift()
    }
    s.carried ||= Math.hypot(s.x - s.startX, s.y - s.startY) > drift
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
      const el = event.currentTarget
      const board = latest.current.board()
      const touch = event.pointerType !== 'mouse'
      session = {
        id,
        el,
        pointer: event.pointerId,
        touch,
        startX: event.clientX,
        startY: event.clientY,
        x: event.clientX,
        y: event.clientY,
        startLeft: board?.scrollLeft ?? 0,
        startTop: el.closest<HTMLElement>('.mobile-project-scroll')?.scrollTop ?? 0,
        lifted: false,
        carried: false,
        target: null,
        board,
        page: el.closest<HTMLElement>('.mobile-project-scroll'),
        timer: touch ? window.setTimeout(lift, holdMs) : 0,
        frame: 0,
      }
      window.addEventListener('pointermove', move)
      window.addEventListener('pointerup', up)
      window.addEventListener('pointercancel', cancel)
    },
    /** Android opens a context menu on a long press; while a card is lifted it must not. */
    menu(event: MouseEvent<HTMLElement>) {
      if (session?.touch) event.preventDefault()
    },
    dispose: () => end(false),
  }
}

/**
 * Drag cards between the board's columns. A touch lifts a card after a short hold (so the
 * board and page still scroll under a swipe); a mouse drags straight away. `board` returns the
 * element of `[data-column]` sections holding `[data-task-id]` cards; `onDrop` receives the card
 * and where it landed. `onHold` receives a card that was held and let go without moving. The board and the page scroll under the finger near their edges.
 */
export function useBoardDrag(
  board: () => HTMLElement | null,
  onDrop: (id: string, target: BoardTarget) => void,
  onHold?: (id: string) => void,
): BoardDrag {
  const [position, setPosition] = useState<Position>(null)
  const latest = useRef<Latest>({ board, onDrop, onHold })
  latest.current = { board, onDrop, onHold }
  const drag = useRef<ReturnType<typeof createDrag> | null>(null)
  drag.current ??= createDrag(latest, setPosition)
  useEffect(() => {
    const current = drag.current!
    return () => current.dispose()
  }, [])
  return {
    id: position?.id ?? null,
    target: position?.target ?? null,
    dx: position?.dx ?? 0,
    dy: position?.dy ?? 0,
    handle: (id) => ({
      onPointerDown: (event) => drag.current!.start(id, event),
      onContextMenu: (event) => drag.current!.menu(event),
    }),
  }
}
