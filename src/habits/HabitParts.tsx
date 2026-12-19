import { useState, type CSSProperties } from 'react'
import AppTooltip from '../components/AppTooltip'
import { Check } from '../icons'
import { today } from '../projects/model'
import { notebookColorValue } from '../notebookColors'
import { setCheckin } from './actions'
import { weekdayLabel, weekdayOf, type Habit, type HabitCheckin, type HabitFrequency } from './model'

const longDay = new Intl.DateTimeFormat('en-US', { weekday: 'short', month: 'short', day: 'numeric', timeZone: 'UTC' })
/** "Tue, Nov 3" */
export const formatDay = (date: string) => longDay.format(new Date(`${date}T00:00:00Z`))

export const habitColor = (habit: Pick<Habit, 'color'>) =>
  ({ '--habit': notebookColorValue(habit.color) ?? 'var(--accent)' }) as CSSProperties

/**
 * One day of one habit. Clicking toggles the check-in directly (no intrusive popup) and notifies
 * `onSelect` so the inline Habit Log can target that date.
 */
export function HabitDay({
  habit,
  date,
  checkin,
  due,
  disabled,
  label,
  selected,
  onSelect,
}: {
  habit: Habit
  date: string
  checkin: HabitCheckin | undefined
  due: boolean
  disabled: boolean
  /** Visible text inside the cell, such as the day number in a month. */
  label?: string
  selected?: boolean
  onSelect?: (date: string) => void
}) {
  const future = date > today()
  const done = !!checkin?.done
  const note = checkin?.note ?? ''
  const name = `${habit.name}, ${formatDay(date)}${done ? ', done' : ''}${note.trim() ? ', has a note' : ''}`
  return (
    <button
      type="button"
      className={[
        'habit-day',
        done && 'is-done',
        !due && 'is-off',
        date === today() && 'is-today',
        selected && 'is-selected',
      ]
        .filter(Boolean)
        .join(' ')}
      style={habitColor(habit)}
      aria-label={name}
      aria-pressed={done}
      disabled={disabled || future}
      onClick={(event) => {
        event.stopPropagation()
        setCheckin(habit, date, { done: !done })
        onSelect?.(date)
      }}
    >
      {label !== undefined ? (
        <span className="habit-day-number">{label}</span>
      ) : (
        done && <Check aria-hidden="true" />
      )}
      {note.trim() && <span className="habit-day-note" aria-hidden="true" />}
    </button>
  )
}

const dailyRingCircumference = 2 * Math.PI * 8

/** Daily completion ring for a column in the 7-day Habits header (inspired by TickTick). */
export function DailyProgressRing({
  done,
  total,
  date,
}: {
  done: number
  total: number
  date: string
}) {
  const complete = total > 0 && done >= total
  const ratio = total > 0 ? Math.min(1, done / total) : 0
  const tip =
    total > 0
      ? `${done} of ${total} habits done · ${formatDay(date)}`
      : `No habits due · ${formatDay(date)}`
  return (
    <AppTooltip label={tip}>
      <span
        className={`habit-daily-ring${complete ? ' is-complete' : ''}${total === 0 ? ' is-empty' : ''}`}
        role="img"
        aria-label={tip}
      >
        {complete ? (
          <Check aria-hidden="true" />
        ) : (
          <svg viewBox="0 0 20 20" aria-hidden="true">
            <circle className="habit-daily-ring-track" cx="10" cy="10" r="8" />
            {ratio > 0 && (
              <circle
                className="habit-daily-ring-value"
                cx="10"
                cy="10"
                r="8"
                strokeDasharray={`${ratio * dailyRingCircumference} ${dailyRingCircumference}`}
              />
            )}
          </svg>
        )}
      </span>
    </AppTooltip>
  )
}

/** Every day, chosen weekdays, or a number of times a week. */
export function FrequencyEditor({
  value,
  onChange,
  disabled,
}: {
  value: HabitFrequency
  onChange: (value: HabitFrequency) => void
  disabled?: boolean
}) {
  // Remember the other modes' choices while switching between them.
  const [days, setDays] = useState(value.kind === 'weekdays' ? value.days : [1, 2, 3, 4, 5])
  const [times, setTimes] = useState(value.kind === 'weekly' ? value.times : 3)
  return (
    <div className="habit-frequency">
      <div className="segmented" role="group" aria-label="Frequency">
        <button type="button" aria-pressed={value.kind === 'daily'} disabled={disabled} onClick={() => onChange({ kind: 'daily' })}>
          Daily
        </button>
        <button
          type="button"
          aria-pressed={value.kind === 'weekdays'}
          disabled={disabled}
          onClick={() => onChange({ kind: 'weekdays', days })}
        >
          Some days
        </button>
        <button
          type="button"
          aria-pressed={value.kind === 'weekly'}
          disabled={disabled}
          onClick={() => onChange({ kind: 'weekly', times })}
        >
          Weekly
        </button>
      </div>
      {value.kind === 'weekdays' && (
        <div className="filter-options" role="group" aria-label="Days">
          {[1, 2, 3, 4, 5, 6, 7].map((day) => {
            const pressed = value.days.includes(day)
            return (
              <button
                type="button"
                key={day}
                className="chip filter-option"
                aria-pressed={pressed}
                // The last chosen day stays: a habit needs at least one.
                disabled={disabled || (pressed && value.days.length === 1)}
                onClick={() => {
                  const next = pressed ? value.days.filter((d) => d !== day) : [...value.days, day].sort((a, b) => a - b)
                  setDays(next)
                  onChange({ kind: 'weekdays', days: next })
                }}
              >
                {weekdayLabel(day)}
              </button>
            )
          })}
        </div>
      )}
      {value.kind === 'weekly' && (
        <select
          className="field habit-times"
          aria-label="Times a week"
          value={value.times}
          disabled={disabled}
          onChange={(event) => {
            const next = Number(event.target.value)
            setTimes(next)
            onChange({ kind: 'weekly', times: next })
          }}
        >
          {[1, 2, 3, 4, 5, 6, 7].map((n) => (
            <option key={n} value={n}>
              {n === 1 ? 'Once a week' : `${n} times a week`}
            </option>
          ))}
        </select>
      )}
    </div>
  )
}

export const isWeekend = (date: string) => weekdayOf(date) >= 6
