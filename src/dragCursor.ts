import { useLayoutEffect } from 'react'

const attribute = 'data-drag-cursor'
const resizeAttribute = 'data-resize-cursor'
let holds = 0
const resizeHolds: Array<'nwse' | 'nesw' | 'ew'> = []

/** Shows the grabbing cursor across the window until every holder has released it. */
export function holdDragCursor() {
  if (holds++ === 0) document.documentElement.setAttribute(attribute, '')
  let released = false
  return () => {
    if (released) return
    released = true
    if (--holds === 0) document.documentElement.removeAttribute(attribute)
  }
}

/** Shows a resize cursor across the window until every holder has released it. */
export function holdResizeCursor(cursor: 'nwse' | 'nesw' | 'ew') {
  resizeHolds.push(cursor)
  document.documentElement.setAttribute(resizeAttribute, cursor)
  let released = false
  return () => {
    if (released) return
    released = true
    const index = resizeHolds.lastIndexOf(cursor)
    if (index >= 0) resizeHolds.splice(index, 1)
    const next = resizeHolds[resizeHolds.length - 1]
    if (next) document.documentElement.setAttribute(resizeAttribute, next)
    else document.documentElement.removeAttribute(resizeAttribute)
  }
}

export function useDragCursor(active: boolean) {
  useLayoutEffect(() => (active ? holdDragCursor() : undefined), [active])
}
