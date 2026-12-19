import {
  createContext,
  useCallback,
  useContext,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
  type CSSProperties,
  type ReactNode,
  type RefObject,
} from 'react'
import { useApp, useBlocked } from '../app/context'
import AppTooltip from '../components/AppTooltip'
import { calendarSplitLimits } from '../contentsWidth'
import { CalendarDays } from '../icons'
import { animate, motion, useMotionEnabled } from '../motion'
import { library as libraryStore } from '../storage/useLibrary'
import { useContentsResize } from '../useContentsResize'
import type { Task } from './model'

export interface CalendarDropTarget {
  /** True when `(x, y)` sits over a droppable calendar grid, all-day row, or month cell. */
  contains: (x: number, y: number) => boolean
  /** Renders the calendar ghost preview at `(x, y)` for the dragged task. */
  preview: (task: Task, x: number, y: number) => void
  /** Clears any active ghost preview. */
  clear: () => void
  /** Drops the task onto the calendar at `(x, y)`. Returns true if scheduled. */
  drop: (task: Task, x: number, y: number) => boolean
  /** Auto-scrolls the calendar if `y` is near its top/bottom edge; returns true if scrolled. */
  edgeScroll: (y: number) => boolean
}

export interface TaskListDropTarget {
  /** True when `(x, y)` sits over the side-by-side task list surface. */
  contains: (x: number, y: number) => boolean
  /** Shows the list drop indicator for the dragged calendar task and auto-scrolls near edges. */
  preview: (task: Task, x: number, y: number) => void
  /** Clears any active drop indicator on the task list. */
  clear: () => void
  /** Drops a calendar task onto the task list at `(x, y)`. Returns true if handled. */
  drop: (task: Task, x: number, y: number) => boolean
  /** Auto-scrolls the task list if `y` is near its top/bottom edge; returns true if scrolled. */
  edgeScroll: (x: number, y: number) => boolean
}

export interface CalendarSplitContextValue {
  calendarRef: RefObject<CalendarDropTarget | null>
  listRef: RefObject<TaskListDropTarget | null>
  /** Set while a task is being dragged from the calendar pane. */
  externalDragTask: Task | null
  setExternalDragTask: (task: Task | null) => void
  open: boolean
  setOpen: (open: boolean) => void
}

const CalendarSplitContext = createContext<CalendarSplitContextValue | null>(null)

export function useCalendarSplit(): CalendarSplitContextValue | null {
  return useContext(CalendarSplitContext)
}

/** Provider wrapping the task list and side-by-side calendar so pointer drags cross seamlessly. */
export function CalendarSplitProvider({
  open,
  setOpen,
  children,
}: {
  open: boolean
  setOpen: (open: boolean) => void
  children: ReactNode
}) {
  const calendarRef = useRef<CalendarDropTarget | null>(null)
  const listRef = useRef<TaskListDropTarget | null>(null)
  const [externalDragTask, setExternalDragTask] = useState<Task | null>(null)

  const value = useMemo<CalendarSplitContextValue>(
    () => ({
      calendarRef,
      listRef,
      externalDragTask,
      setExternalDragTask,
      open,
      setOpen,
    }),
    [externalDragTask, open, setOpen],
  )

  return (
    <CalendarSplitContext.Provider value={value}>{children}</CalendarSplitContext.Provider>
  )
}

/** Header button that toggles the side-by-side calendar split. */
export function CalendarSplitToggle() {
  const app = useApp()
  const open = app.calendarSplit
  return (
    <AppTooltip instant label={open ? 'Hide calendar' : 'Show calendar'}>
      <button
        type="button"
        className={`icon-btn calendar-split-toggle${open ? ' is-active' : ''}`}
        aria-pressed={open}
        aria-label={open ? 'Hide calendar' : 'Show calendar'}
        onClick={() => app.setCalendarSplit(!open)}
      >
        <CalendarDays aria-hidden="true" />
      </button>
    </AppTooltip>
  )
}

/**
 * Resizable side-by-side calendar slot positioned to the right of the task list.
 * Mirrors `ResizableDetail` width persistence, keyboard resizing, and smooth open/close motion.
 */
export function ResizableCalendarSplit({
  open,
  children,
}: {
  open: boolean
  children: ReactNode
}) {
  const { library } = useApp()
  const active = useMotionEnabled()
  const paneRef = useRef<HTMLElement | null>(null)
  const slotRef = useRef<HTMLDivElement | null>(null)
  const [present, setPresent] = useState(open)
  const lastChildren = useRef<ReactNode>(null)
  const first = useRef(true)
  const generation = useRef(0)
  const animation = useRef<Animation | undefined>(undefined)

  if (open && children != null) lastChildren.current = children

  const attach = useCallback((slot: HTMLDivElement | null) => {
    slotRef.current = slot
    paneRef.current = slot?.parentElement ?? null
  }, [])
  const onPaint = useCallback((width: number) => {
    if (!slotRef.current) return
    slotRef.current.style.width = `${width}px`
    slotRef.current.style.setProperty('--calendar-split-width', `${width}px`)
  }, [])
  const resize = useContentsResize({
    workspaceRef: paneRef,
    workspaceKey: open || present,
    onPaint,
    savedWidth: library.workspace?.calendarSplitWidth,
    disabled: useBlocked(),
    onCommit: libraryStore.setCalendarSplitWidth,
    limits: calendarSplitLimits,
    label: 'Resize calendar split',
    className: 'pane-resizer calendar-split-resizer',
  })
  const visibleWidthRef = useRef(resize.visibleWidth)
  visibleWidthRef.current = resize.visibleWidth

  useLayoutEffect(() => {
    const slot = slotRef.current
    const version = ++generation.current
    const currentWidth = slot?.getBoundingClientRect().width ?? 0
    const currentOpacity = slot ? getComputedStyle(slot).opacity : '1'
    animation.current?.cancel()
    animation.current = undefined
    const entering = !present
    const skip = first.current
    first.current = false
    if (!slot || !active || skip) {
      if (slot) delete slot.dataset.motionState
      setPresent(open)
      return
    }
    if (open) setPresent(true)
    const targetWidth = visibleWidthRef.current
    slot.dataset.motionState = open ? 'opening' : 'closing'
    const from: Keyframe = {
      width: open && entering ? '0px' : `${currentWidth}px`,
      opacity: open ? (entering ? 0 : currentOpacity) : currentOpacity,
    }
    const to: Keyframe = {
      width: open ? `${targetWidth}px` : '0px',
      opacity: open ? 1 : 0,
    }
    animation.current = animate(
      slot,
      [from, to],
      open ? motion.contents : Math.round(motion.contents * 0.85),
      () => {
        if (version !== generation.current) return
        if (open) {
          if (slotRef.current) delete slotRef.current.dataset.motionState
        } else {
          lastChildren.current = null
        }
        setPresent(open)
      },
      open ? undefined : 'forwards',
    )
  }, [open, active])

  useLayoutEffect(
    () => () => {
      ++generation.current
      animation.current?.cancel()
    },
    [],
  )

  if (!open && (!present || !active)) return null
  const content = open ? children : lastChildren.current
  if (content == null) return null

  return (
    <div
      ref={attach}
      className="calendar-split-slot"
      data-calendar-split=""
      inert={!open || undefined}
      aria-hidden={!open || undefined}
      style={
        {
          width: resize.visibleWidth,
          '--calendar-split-width': `${resize.visibleWidth}px`,
        } as CSSProperties
      }
    >
      <div {...resize.dividerProps} />
      {content}
    </div>
  )
}
