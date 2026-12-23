import { useEffect, useLayoutEffect, useRef, type RefObject } from 'react'
import { animate, motion, motionEnabled } from '../motion'

// Include portaled controls. Avoid moving a text field, a drag handle, or a whole list item.
const feedback = [
  '.btn',
  '.icon-btn',
  '.tool',
  '.smart-task-match',
  '.mobile-sheet-done',
  '.mobile-select',
  '.mobile-compose',
  '.add-task-submit',
  '.detail-chip',
  '.chip',
  '.status-split-main',
  '.status-split-next',
  '.mobile-sheet-tiles button',
  '.mobile-when-presets button',
  '.mobile-weekdays button',
  '.mobile-segments button',
  '.mobile-stepper button',
  '.tab-chips button',
  '.accent-option',
  '.mode-option',
  '.color-swatch',
  '.habit-day',
  '.task-check',
  '.calendar-complete',
  '.mobile-calendar-week button',
  'button[data-calendar-day]',
].join(',')

/** Keep the scroller mounted across periods so the time of day stays in view. */
export function useCalendarMotion(
  scroll: RefObject<HTMLElement | null>,
  view: string,
  date: string,
  expanded: boolean,
) {
  const previous = useRef({ view, date, expanded })
  useLayoutEffect(() => {
    const from = previous.current
    previous.current = { view, date, expanded }
    if (!view || !scroll.current || (view === from.view && date === from.date)) return
    const changingView = view !== from.view
    // Month moves its chosen row to the top on its own.
    if (!changingView && expanded !== from.expanded) return
    const shift = changingView ? '0 6px' : date < from.date ? '-12px 0' : '12px 0'
    const animation = animate(
      scroll.current,
      [
        { opacity: 0.55, translate: shift },
        { opacity: 1, translate: '0 0' },
      ],
      motion.row,
    )
    return () => animation?.cancel()
  }, [scroll, view, date, expanded])
}

export function useMobileMotion(
  root: RefObject<HTMLElement | null>,
  route: string,
  tab: number,
  depth: number,
) {
  const previous = useRef({ route, tab, depth })
  useLayoutEffect(() => {
    const from = previous.current
    previous.current = { route, tab, depth }
    if (from.route === route || !root.current || !motionEnabled()) return
    const switched = tab !== from.tab
    const direction = Math.sign(switched ? tab - from.tab : depth - from.depth)
    const distance = switched ? 16 : 24
    // Animate the new surface in place. Remounting the shell would lose scroll and editor focus.
    const animations: (Animation | undefined)[] = []
    for (const child of root.current.children) {
      if (
        !(child instanceof HTMLElement) ||
        child.matches('input, .mobile-tabs, .notices, .mobile-error, .mobile-busy')
      )
        continue
      const fixed = child.matches('.mobile-header, .mobile-compose, .mobile-note-scroll')
      animations.push(
        animate(
          child,
          [
            {
              opacity: 0.32,
              ...(!fixed && { translate: direction ? `${direction * distance}px 0` : '0 6px' }),
            },
            { opacity: 1, ...(!fixed && { translate: '0 0' }) },
          ],
          switched ? motion.tab : motion.panel,
        ),
      )
    }
    return () => animations.forEach((animation) => animation?.cancel())
  }, [root, route, tab, depth])

  useEffect(() => {
    // :active alone is often too short to paint on a quick tap. Release even on keyboard clicks.
    const release = (event: MouseEvent) => {
      if (!motionEnabled() || !(event.target instanceof Element)) return
      const button = event.target.closest<HTMLElement>('button')
      if (!button?.matches(feedback) || button.matches(':disabled, [aria-disabled="true"]')) return
      animate(
        button,
        [{ scale: '0.94' }, { scale: '1.025', offset: 0.6 }, { scale: '1' }],
        motion.press,
      )
    }
    document.addEventListener('click', release, true)
    return () => document.removeEventListener('click', release, true)
  }, [])
}
