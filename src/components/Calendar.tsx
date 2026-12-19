import { useLayoutEffect, useRef } from 'react'
import { calendarDate, moveCalendarDate, moveCalendarMonth } from '../editor/datePicker'
import { ChevronDown, ChevronLeft, ChevronRight, ChevronUp } from '../icons'

const today = () => {
  const now = new Date()
  return calendarDate(now.getFullYear(), now.getMonth(), now.getDate())
}
const sameDay = (a: Date, b: Date) => a.getTime() === b.getTime()

/**
 * One month of days. `day` is the roving keyboard position and decides the month shown; the
 * grid always has six weeks so the popover keeps its size between months.
 */
export default function Calendar({
  day,
  selected,
  onMove,
  onSelect,
  onToday,
  onDayFocus,
  navStyle = 'horizontal',
  weekdayFormat = 'short',
  dimPast = false,
  rangeStart = null,
  rangeEnd = null,
}: {
  day: Date
  selected: Date | null
  onMove: (date: Date) => void
  onSelect: (date: Date) => void
  /** Renders a center dot button (or "Today" label in vertical nav) to pick/jump to today. */
  onToday?: () => void
  onDayFocus?: () => void
  /** 'vertical' uses ClickUp-style [Today] [^] [v] controls in the header. */
  navStyle?: 'horizontal' | 'vertical'
  /** 'twoLetter' renders Su Mo Tu We Th Fr Sa. */
  weekdayFormat?: 'short' | 'twoLetter'
  /** Marks dates before today with data-past so themes can soften them. */
  dimPast?: boolean
  /** Optional range highlight between start and end dates (inclusive). */
  rangeStart?: Date | null
  rangeEnd?: Date | null
}) {
  const grid = useRef<HTMLDivElement>(null)
  const keyed = useRef(false)
  useLayoutEffect(() => {
    if (!keyed.current) return
    keyed.current = false
    grid.current?.querySelector<HTMLButtonElement>('[data-calendar-day][tabindex="0"]')?.focus()
  }, [day])
  const move = (date: Date) => {
    keyed.current = true
    onMove(date)
  }
  const first = calendarDate(day.getFullYear(), day.getMonth(), 1)
  const start = moveCalendarDate(first, -first.getDay())
  const week = Array.from({ length: 7 }, (_, i) => {
    const label = calendarDate(2023, 0, 1 + i).toLocaleDateString(undefined, { weekday: 'short' })
    return weekdayFormat === 'twoLetter' ? label.slice(0, 2) : label
  })
  const current = today()
  const hasRange = rangeStart !== null && rangeEnd !== null && rangeStart.getTime() <= rangeEnd.getTime()
  return (
    <>
      <div className={`date-picker-header${navStyle === 'vertical' ? ' is-vertical-nav' : ''}`}>
        <span aria-live="polite" className="date-picker-month">
          {day.toLocaleDateString(undefined, { month: 'long', year: 'numeric' })}
        </span>
        <div className="date-picker-nav">
          {navStyle === 'vertical' ? (
            <>
              {onToday && (
                <button
                  type="button"
                  className="date-picker-today-text"
                  onClick={() => {
                    onMove(current)
                    onToday()
                  }}
                >
                  Today
                </button>
              )}
              <button
                type="button"
                aria-label="Previous month"
                onClick={() => onMove(moveCalendarMonth(day, -1))}
              >
                <ChevronUp />
              </button>
              <button
                type="button"
                aria-label="Next month"
                onClick={() => onMove(moveCalendarMonth(day, 1))}
              >
                <ChevronDown />
              </button>
            </>
          ) : (
            <>
              <button
                type="button"
                aria-label="Previous month"
                onClick={() => onMove(moveCalendarMonth(day, -1))}
              >
                <ChevronLeft />
              </button>
              {onToday && (
                <button
                  type="button"
                  className="date-picker-today-btn"
                  aria-label="Pick today"
                  title="Today"
                  onClick={() => {
                    onMove(current)
                    onToday()
                  }}
                >
                  <span className="date-picker-today-dot" aria-hidden="true" />
                </button>
              )}
              <button
                type="button"
                aria-label="Next month"
                onClick={() => onMove(moveCalendarMonth(day, 1))}
              >
                <ChevronRight />
              </button>
            </>
          )}
        </div>
      </div>
      <div ref={grid} className="date-calendar" role="grid" aria-label="Calendar">
        <div className="date-calendar-row" role="row">
          {week.map((label, i) => (
            <span role="columnheader" key={i}>
              {label}
            </span>
          ))}
        </div>
        {Array.from({ length: 6 }, (_, row) => (
          <div className="date-calendar-row" role="row" key={row}>
            {Array.from({ length: 7 }, (_, col) => {
              const date = moveCalendarDate(start, row * 7 + col)
              const time = date.getTime()
              const isOutside = date.getMonth() !== first.getMonth()
              const isPast = dimPast && time < current.getTime()
              const isInRange =
                hasRange && time > rangeStart!.getTime() && time < rangeEnd!.getTime()
              const isRangeStart = hasRange && sameDay(date, rangeStart!)
              const isRangeEnd = hasRange && sameDay(date, rangeEnd!)
              return (
                <span
                  role="gridcell"
                  aria-selected={selected !== null && sameDay(date, selected)}
                  data-in-range={isInRange || undefined}
                  data-range-start={isRangeStart && !isRangeEnd ? true : undefined}
                  data-range-end={isRangeEnd && !isRangeStart ? true : undefined}
                  key={col}
                >
                  <button
                    type="button"
                    data-calendar-day
                    data-outside={isOutside || undefined}
                    data-past={isPast || undefined}
                    tabIndex={sameDay(date, day) ? 0 : -1}
                    aria-label={date.toLocaleDateString(undefined, {
                      weekday: 'long',
                      year: 'numeric',
                      month: 'long',
                      day: 'numeric',
                    })}
                    aria-current={sameDay(date, current) ? 'date' : undefined}
                    onFocus={onDayFocus}
                    onClick={() => onSelect(date)}
                    onKeyDown={(event) => {
                      const offset = {
                        ArrowLeft: -1,
                        ArrowRight: 1,
                        ArrowUp: -7,
                        ArrowDown: 7,
                      }[event.key]
                      if (offset !== undefined) {
                        event.preventDefault()
                        move(moveCalendarDate(date, offset))
                      } else if (event.key === 'Home' || event.key === 'End') {
                        event.preventDefault()
                        move(moveCalendarDate(date, (event.key === 'Home' ? 0 : 6) - date.getDay()))
                      } else if (event.key === 'PageUp' || event.key === 'PageDown') {
                        event.preventDefault()
                        const months = event.shiftKey ? 12 : 1
                        move(moveCalendarMonth(date, event.key === 'PageUp' ? -months : months))
                      }
                    }}
                  >
                    {date.getDate()}
                  </button>
                </span>
              )
            })}
          </div>
        ))}
      </div>
    </>
  )
}
