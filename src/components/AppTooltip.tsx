import * as Tooltip from '@radix-ui/react-tooltip'
import {
  createContext,
  forwardRef,
  useCallback,
  useContext,
  useImperativeHandle,
  useLayoutEffect,
  useRef,
  useState,
  type HTMLAttributes,
  type ReactElement,
  type ReactNode,
} from 'react'
import { flushSync } from 'react-dom'
import { createRoot, type Root } from 'react-dom/client'

const HasTooltipProvider = createContext(false)

export function AppTooltipProvider({ children }: { children: ReactNode }) {
  return (
    <HasTooltipProvider.Provider value={true}>
      <Tooltip.Provider delayDuration={700} skipDelayDuration={0}>
        {children}
      </Tooltip.Provider>
    </HasTooltipProvider.Provider>
  )
}

function portalFor(trigger: HTMLElement | null) {
  // Modal portals must stay inside their interactive, themed surface.
  return (
    trigger?.closest<HTMLElement>(
      '[role="dialog"], [role="alertdialog"], [data-radix-popper-content-wrapper] > [data-theme], .app, .mobile-app',
    ) ?? document.body
  )
}

type TooltipLabel = {
  label?: string
  shortcut?: string
  side?: 'top' | 'bottom' | 'left' | 'right'
}

function TooltipContent({
  label,
  shortcut,
  side = 'bottom',
  container,
}: TooltipLabel & {
  container?: HTMLElement
}) {
  return (
    <Tooltip.Portal container={container}>
      <Tooltip.Content
        className="app-tooltip"
        side={side}
        sideOffset={6}
        collisionPadding={8}
        hideWhenDetached
      >
        <span className="app-tooltip-label">{label}</span>
        {shortcut && shortcut !== 'Unassigned' && (
          <span className="app-tooltip-shortcut">{shortcut}</span>
        )}
      </Tooltip.Content>
    </Tooltip.Portal>
  )
}

export default function AppTooltip({
  label,
  shortcut,
  side,
  instant = false,
  disabled = false,
  suppressed,
  children,
}: TooltipLabel & {
  instant?: boolean
  disabled?: boolean
  suppressed?: boolean
  children: ReactElement
}) {
  const hasProvider = useContext(HasTooltipProvider)
  const triggerRef = useRef<HTMLElement | null>(null)
  const setTriggerRef = useCallback((node: HTMLElement | null) => {
    triggerRef.current = node
  }, [])
  const [open, setOpen] = useState(false)
  const [container, setContainer] = useState<HTMLElement | undefined>(undefined)
  useLayoutEffect(() => {
    if (suppressed) setOpen(false)
  }, [suppressed])
  if (!label) return children
  const delayDuration = instant ? 0 : 700
  const root = (
    <Tooltip.Root
      delayDuration={delayDuration}
      open={suppressed === undefined ? undefined : open && !suppressed}
      onOpenChange={(next) => {
        if (next) setContainer(portalFor(triggerRef.current))
        if (suppressed !== undefined) setOpen(next)
      }}
    >
      <Tooltip.Trigger
        asChild
        ref={setTriggerRef}
        data-app-tooltip-trigger=""
        onPointerMove={(event) => {
          // A nested action's tooltip takes precedence over its row's hint.
          if (
            (event.target as Element).closest('[data-app-tooltip-trigger]') !== event.currentTarget
          )
            event.preventDefault()
        }}
        onFocus={(event) => {
          if (
            (event.target as Element).closest('[data-app-tooltip-trigger]') !== event.currentTarget
          )
            event.preventDefault()
        }}
      >
        {disabled ? <span className="app-tooltip-disabled">{children}</span> : children}
      </Tooltip.Trigger>
      <TooltipContent label={label} shortcut={shortcut} side={side} container={container} />
    </Tooltip.Root>
  )
  // Reuse the app's single root provider in production; keep a local fallback for isolated renders.
  return hasProvider ? (
    root
  ) : (
    <Tooltip.Provider delayDuration={delayDuration} skipDelayDuration={0}>
      {root}
    </Tooltip.Provider>
  )
}

type DomTriggerHandlers = {
  onPointerMove?: HTMLAttributes<HTMLElement>['onPointerMove']
  onFocus?: HTMLAttributes<HTMLElement>['onFocus']
}
type ActiveDomTooltip = {
  id: number
  target: HTMLElement
  label: string
}

let sharedDomTooltipRoot: Root | null = null
let activeDomTooltip: ActiveDomTooltip | null = null
let activeDomHandlers: DomTriggerHandlers | null = null
let nextDomTooltipId = 0

// ProseMirror owns these DOM elements. Attach Radix behavior without inserting
// wrappers or changing the node view's content, selection, or saved document.
const DomTrigger = forwardRef<HTMLElement, HTMLAttributes<HTMLElement> & { target: HTMLElement }>(
  function DomTrigger({ target, ...props }, ref) {
    useImperativeHandle(ref, () => target, [target])
    useLayoutEffect(() => {
      activeDomHandlers = {
        onPointerMove: props.onPointerMove,
        onFocus: props.onFocus,
      }
      const events = {
        pointermove: props.onPointerMove,
        pointerleave: props.onPointerLeave,
        pointerdown: props.onPointerDown,
        focus: props.onFocus,
        blur: props.onBlur,
        click: props.onClick,
      }
      const cleanups: (() => void)[] = []
      for (const [name, handler] of Object.entries(events)) {
        if (!handler) continue
        const listener = (event: Event) => handler(event as never)
        target.addEventListener(name, listener)
        cleanups.push(() => target.removeEventListener(name, listener))
      }
      const description = props['aria-describedby']
      if (description) target.setAttribute('aria-describedby', description)
      return () => {
        if (activeDomTooltip?.target !== target) activeDomHandlers = null
        cleanups.forEach((cleanup) => cleanup())
        if (target.getAttribute('aria-describedby') === description)
          target.removeAttribute('aria-describedby')
      }
    }, [
      target,
      props.onPointerMove,
      props.onPointerLeave,
      props.onPointerDown,
      props.onFocus,
      props.onBlur,
      props.onClick,
      props['aria-describedby'],
    ])
    return null
  },
)

function renderSharedDomTooltip(sync: boolean) {
  if (!activeDomTooltip) {
    if (!sharedDomTooltipRoot) return
    sharedDomTooltipRoot.render(null)
    return
  }
  if (!sharedDomTooltipRoot) sharedDomTooltipRoot = createRoot(document.createElement('div'))
  const current = activeDomTooltip
  const element = (
    <AppTooltipProvider>
      <Tooltip.Root key={current.id}>
        <Tooltip.Trigger asChild>
          <DomTrigger target={current.target} />
        </Tooltip.Trigger>
        <TooltipContent label={current.label} container={portalFor(current.target)} />
      </Tooltip.Root>
    </AppTooltipProvider>
  )
  if (sync) flushSync(() => sharedDomTooltipRoot!.render(element))
  else sharedDomTooltipRoot.render(element)
}

/**
 * Shares a single lazily-created React root across all ProseMirror-owned DOM tooltip targets
 * instead of spawning one React root per inline chip.
 */
export function attachDomTooltip(target: HTMLElement) {
  const id = ++nextDomTooltipId
  let label = ''
  let destroyed = false
  const activate = (event: Event, kind: 'pointermove' | 'focus') => {
    if (destroyed || !label) return
    if (kind === 'pointermove' && (event as PointerEvent).pointerType === 'touch') return
    if (activeDomTooltip?.id === id) return
    activeDomTooltip = { id, target, label }
    renderSharedDomTooltip(true)
    if (kind === 'pointermove') activeDomHandlers?.onPointerMove?.(event as never)
    else activeDomHandlers?.onFocus?.(event as never)
  }
  const onPointerMove = (event: Event) => activate(event, 'pointermove')
  const onFocus = (event: Event) => activate(event, 'focus')
  target.addEventListener('pointermove', onPointerMove)
  target.addEventListener('focus', onFocus)
  return {
    update(nextLabel: string) {
      if (destroyed) return
      label = nextLabel
      if (activeDomTooltip?.id === id) {
        activeDomTooltip = { id, target, label }
        renderSharedDomTooltip(false)
      }
    },
    destroy() {
      destroyed = true
      target.removeEventListener('pointermove', onPointerMove)
      target.removeEventListener('focus', onFocus)
      if (activeDomTooltip?.id === id) {
        activeDomTooltip = null
        activeDomHandlers = null
        // Editor teardown can run during another React root's commit.
        queueMicrotask(() => {
          if (!activeDomTooltip) renderSharedDomTooltip(false)
        })
      }
    },
  }
}
