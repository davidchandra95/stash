import {
  useCallback,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
  type CSSProperties,
  type ReactNode,
} from 'react'
import { useApp, useBlocked } from '../app/context'
import { taskDetailLimits } from '../contentsWidth'
import { animate, motion, useMotionEnabled } from '../motion'
import { library as libraryStore } from '../storage/useLibrary'
import { useContentsResize } from '../useContentsResize'
import TaskDetail from './TaskDetail'
import type { Task } from './model'

/**
 * An inspector beside a Projects page, with the divider on its left edge. Task and habit
 * inspectors share the saved width, always leave the main view its minimum width, and
 * smoothly slide open and closed when motion is enabled.
 */
export function ResizableDetail({
  open = true,
  label,
  children,
}: {
  open?: boolean
  label: string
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

  // The slot's ref attaches before this component's effects, unlike a ref owned by the pane.
  const attach = useCallback((slot: HTMLDivElement | null) => {
    slotRef.current = slot
    paneRef.current = slot?.parentElement ?? null
  }, [])
  const onPaint = useCallback((width: number) => {
    if (!slotRef.current) return
    slotRef.current.style.width = `${width}px`
    slotRef.current.style.setProperty('--detail-width', `${width}px`)
  }, [])
  const resize = useContentsResize({
    workspaceRef: paneRef,
    workspaceKey: open || present,
    onPaint,
    savedWidth: library.workspace?.taskDetailWidth,
    disabled: useBlocked(),
    onCommit: libraryStore.setTaskDetailWidth,
    limits: taskDetailLimits,
    label,
    className: 'pane-resizer task-detail-resizer',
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
      className="task-detail-slot"
      inert={!open || undefined}
      aria-hidden={!open || undefined}
      style={
        {
          width: resize.visibleWidth,
          '--detail-width': `${resize.visibleWidth}px`,
        } as CSSProperties
      }
    >
      <div {...resize.dividerProps} />
      {content}
    </div>
  )
}

/** The task inspector and the divider on its left edge. */
export default function ResizableTaskDetail({ task }: { task: Task | undefined }) {
  // Dragging changes the wrapper's state on every move; the form doesn't depend on it.
  const detail = useMemo(() => (task ? <TaskDetail task={task} /> : null), [task])
  return (
    <ResizableDetail open={!!task} label="Resize task details">
      {detail}
    </ResizableDetail>
  )
}
