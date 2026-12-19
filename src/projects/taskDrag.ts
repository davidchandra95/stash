/**
 * Floating drag ghost and edge auto-scrolling shared by project task lists,
 * date views, and Kanban boards.
 */

export interface TaskDragGhost {
  move: (clientX: number, clientY: number) => void
  /** Softens the ghost while the pointer hovers a calendar drop target so the time band leads. */
  setOverTarget?: (over: boolean) => void
  remove: () => void
}

/**
 * Creates a compact, elevated title-only floating ghost card that follows the
 * pointer at 60fps without interfering with DOM hit-testing or queries.
 */
export function createTaskDragGhost(
  source: HTMLElement,
  clientX: number,
  clientY: number,
  variant: 'row' | 'card',
  anchorX = clientX,
  anchorY = clientY,
): TaskDragGhost {
  const sourceRect = source.getBoundingClientRect()
  const titleEl = source.querySelector<HTMLElement>('.task-title, .calendar-item-open strong')
  const title = (titleEl?.textContent ?? source.textContent ?? '').trim()
  const isCalendarItem = source.classList.contains('calendar-item')
  const itemColor = source.style.getPropertyValue('--item-color').trim()

  const ghost = document.createElement('div')
  ghost.setAttribute('aria-hidden', 'true')
  ghost.className = `task-drag-ghost is-${variant}${isCalendarItem ? ' is-calendar-chip' : ''}`
  if (itemColor) ghost.style.setProperty('--item-color', itemColor)
  if (isCalendarItem && sourceRect.width > 0) {
    ghost.style.width = `${Math.round(sourceRect.width)}px`
  }
  const label = document.createElement('span')
  label.className = 'task-drag-ghost-title'
  label.textContent = title
  ghost.appendChild(label)

  document.body.appendChild(ghost)
  let width = 180
  let height = 30
  let offsetX = 14
  let offsetY = 15
  let lastX = clientX
  let lastY = clientY

  const syncBounds = () => {
    const measured = ghost.getBoundingClientRect()
    width = measured.width || (isCalendarItem && sourceRect.width ? sourceRect.width : 180)
    height = measured.height || (isCalendarItem ? 22 : 30)
    // Keep the card glued to the exact spot the user grabbed (clamped inside the compact card).
    const rawOffsetX = sourceRect.width > 0 ? anchorX - sourceRect.left : 14
    const rawOffsetY = sourceRect.height > 0 ? anchorY - sourceRect.top : Math.round(height / 2)
    offsetX = Math.max(10, Math.min(rawOffsetX, Math.max(10, width - 10)))
    offsetY = Math.max(4, Math.min(rawOffsetY, Math.max(4, height - 4)))
  }

  const position = (x: number, y: number) => {
    lastX = x
    lastY = y
    const left = Math.max(8, Math.min(x - offsetX, window.innerWidth - width - 8))
    const top = Math.max(8, Math.min(y - offsetY, window.innerHeight - height - 8))
    ghost.style.transform = `translate3d(${left}px, ${top}px, 0)`
  }

  syncBounds()
  position(clientX, clientY)

  return {
    move: position,
    setOverTarget: (over: boolean) => {
      if (ghost.classList.contains('is-over-calendar') === over) return
      ghost.classList.toggle('is-over-calendar', over)
      syncBounds()
      position(lastX, lastY)
    },
    remove: () => ghost.remove(),
  }
}

/** Auto-scrolls a scroll container when the pointer approaches its edges during a drag. */
export function scrollContainerAtEdge(
  container: HTMLElement | null,
  clientX: number,
  clientY: number,
  axis: 'y' | 'both' = 'y',
): boolean {
  if (!container) return false
  const rect = container.getBoundingClientRect()
  const edge = 44
  let scrolled = false

  if (clientY < rect.top + edge && container.scrollTop > 0) {
    container.scrollTop -= Math.min(12, Math.max(2, (rect.top + edge - clientY) / 3))
    scrolled = true
  } else if (
    clientY > rect.bottom - edge &&
    container.scrollTop + container.clientHeight < container.scrollHeight
  ) {
    container.scrollTop += Math.min(12, Math.max(2, (clientY - (rect.bottom - edge)) / 3))
    scrolled = true
  }

  if (axis === 'both') {
    if (clientX < rect.left + edge && container.scrollLeft > 0) {
      container.scrollLeft -= Math.min(12, Math.max(2, (rect.left + edge - clientX) / 3))
      scrolled = true
    } else if (
      clientX > rect.right - edge &&
      container.scrollLeft + container.clientWidth < container.scrollWidth
    ) {
      container.scrollLeft += Math.min(12, Math.max(2, (clientX - (rect.right - edge)) / 3))
      scrolled = true
    }
  }

  return scrolled
}
