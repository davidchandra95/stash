import { Check, Minus, Plus } from '../icons'
import MobileSheet from './MobileSheet'
import type { CalendarView } from '../projects/calendarLayout'

/** Views that fit a phone, in menu order. Multi-Day sits second, with its own day count. */
export const mobileViews: { id: CalendarView; label: string }[] = [
  { id: 'day', label: 'Day' },
  { id: 'days', label: 'Multi-Day' },
  { id: 'week', label: 'Week' },
  { id: 'month', label: 'Month' },
  { id: 'year', label: 'Year' },
  { id: 'agenda', label: 'Agenda' },
]
export const dayCounts = [2, 14] as const

/** The calendar's view menu as a bottom sheet; the stepper sets how many days Multi-Day shows. */
export default function CalendarViewSheet({
  mode,
  days,
  onMode,
  onDays,
  close,
}: {
  mode: CalendarView
  days: number
  onMode: (mode: CalendarView) => void
  onDays: (days: number) => void
  close: () => void
}) {
  return (
    <MobileSheet title="Calendar view" close={close}>
      <div className="mobile-sheet-actions" role="group" aria-label="Calendar view">
        {mobileViews.map(({ id, label }) =>
          id === 'days' ? (
            <div key={id} className="mobile-calendar-span">
              <button
                className="mobile-choice"
                aria-pressed={mode === id}
                onClick={() => {
                  onMode(id)
                  close()
                }}
              >
                {label} · {days} days
                {mode === id && <Check aria-hidden="true" className="mobile-choice-check" />}
              </button>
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
          ) : (
            <button
              key={id}
              className="mobile-choice"
              aria-pressed={mode === id}
              onClick={() => {
                onMode(id)
                close()
              }}
            >
              {label}
              {mode === id && <Check aria-hidden="true" className="mobile-choice-check" />}
            </button>
          ),
        )}
      </div>
    </MobileSheet>
  )
}
