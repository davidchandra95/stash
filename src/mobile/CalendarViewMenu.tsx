import {
  Calendar,
  CalendarDays,
  Columns2,
  List,
  Minus,
  PanelsTopLeft,
  Plus,
  Table2,
} from '../icons'
import { useLayoutEffect, useState, type RefObject } from 'react'
import MobilePopup, { PopupChoice } from './MobilePopup'
import type { CalendarView } from '../projects/calendarLayout'

/** The phone goes from the broadest overview down to one day. */
export const mobileViews: { id: keyof typeof viewIcons; label: string }[] = [
  { id: 'agenda', label: 'Agenda' },
  { id: 'year', label: 'Year' },
  { id: 'month', label: 'Month' },
  { id: 'week', label: 'Week' },
  { id: 'days', label: 'Days' },
  { id: 'day', label: 'Day' },
]
const viewIcons = {
  day: Calendar,
  days: Columns2,
  week: Table2,
  month: CalendarDays,
  year: PanelsTopLeft,
  agenda: List,
}
export const dayCounts = [2, 14] as const

/** A month name needs about five em. Keep it legible when the five bar buttons
 * and their spacing leave too little room at the current Android text size. */
export function useCompactCalendarHeader(header?: HTMLElement | null) {
  const [compact, setCompact] = useState(false)
  useLayoutEffect(() => {
    const title = header?.querySelector<HTMLElement>('.mobile-calendar-title')
    if (!title || !header || typeof ResizeObserver === 'undefined') return
    const measure = () => {
      const font = parseFloat(getComputedStyle(title).fontSize)
      const button = header.querySelector<HTMLElement>('.calendar-view-trigger')!
      setCompact(header.clientWidth - 5 * button.offsetWidth - 40 < 5 * font)
    }
    measure()
    const resize = new ResizeObserver(measure)
    resize.observe(title)
    resize.observe(header)
    return () => resize.disconnect()
  }, [header])
  return compact
}

/** Reveal the selected date within the calendar, without moving the time grid vertically. */
export function revealCalendarDate(
  scroll: HTMLElement,
  mode: CalendarView,
  date: string,
  days: string[],
) {
  if (mode === 'week' || mode === 'days') {
    const index = days.indexOf(date)
    const heading = scroll.querySelectorAll('.calendar-day-headings > div')[index]
    if (!heading) return
    const width = heading.getBoundingClientRect().width
    if (!width) return
    const gutter = scroll.querySelector('.calendar-hours')?.clientWidth ?? 0
    const visible = Math.floor((scroll.clientWidth - gutter) / width)
    scroll.scrollLeft = Math.max(0, index - Math.floor(visible / 2)) * width
  } else if (mode === 'month' || mode === 'year') {
    const target =
      mode === 'month'
        ? scroll.querySelectorAll('.calendar-board-day')[days.indexOf(date)]
        : scroll.querySelectorAll('.calendar-year-month')[Number(date.slice(5, 7)) - 1]
    if (!target) return
    const rect = target.getBoundingClientRect()
    const top = rect.top - scroll.getBoundingClientRect().top + scroll.scrollTop
    scroll.scrollTop = top - (scroll.clientHeight - rect.height) / 2
  } else if (mode === 'agenda') {
    scroll.scrollTop = 0
  }
}

/** The stepper in the view menu sets the number of days in Multi-Day. */
export default function CalendarViewMenu({
  anchor,
  mode,
  days,
  onMode,
  onDays,
  close,
}: {
  anchor: RefObject<HTMLElement | null>
  mode: CalendarView
  days: number
  onMode: (mode: CalendarView) => void
  onDays: (days: number) => void
  close: () => void
}) {
  return (
    <MobilePopup anchor={anchor} title="Calendar view" close={close}>
      <div className="mobile-sheet-actions" role="group" aria-label="Calendar view">
        {mobileViews.map(({ id, label }) => {
          const Icon = viewIcons[id]
          const choice = (
            <PopupChoice key={id} selected={mode === id} onClick={() => onMode(id)}>
              <Icon aria-hidden="true" />
              {id === 'days' ? `${days} ${label}` : label}
            </PopupChoice>
          )
          if (id !== 'days') return choice
          return (
            <div key={id} className="mobile-calendar-span">
              {choice}
              <button
                className="icon-btn"
                aria-label="Fewer days"
                disabled={days <= dayCounts[0]}
                onClick={() => onDays(days - 1)}
              >
                <Minus aria-hidden="true" />
              </button>
              <button
                className="icon-btn"
                aria-label="More days"
                disabled={days >= dayCounts[1]}
                onClick={() => onDays(days + 1)}
              >
                <Plus aria-hidden="true" />
              </button>
            </div>
          )
        })}
      </div>
    </MobilePopup>
  )
}
