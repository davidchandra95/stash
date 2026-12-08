import { useId, useState } from 'react'
import { DateCalendar } from '../components/DateField'
import {
  Calendar,
  CalendarClock,
  CalendarDays,
  Repeat,
  Sun,
  X,
} from '../icons'
import { formatDate } from './model'
import type { TaskRepeat } from './repeat'
import { addDays, calendarDate } from './schedule'
import { recognizeDates, recognizeTimes } from './smartInput'

function shortWeekday(iso: string) {
  const [y, m, d] = iso.split('-').map(Number)
  return new Date(y, m - 1, d).toLocaleDateString(undefined, { weekday: 'short' })
}

function shortWeekdayAndDate(iso: string) {
  const [y, m, d] = iso.split('-').map(Number)
  const date = new Date(y, m - 1, d)
  const wk = date.toLocaleDateString(undefined, { weekday: 'short' })
  const dayNum = date.getDate()
  const mon = date.toLocaleDateString(undefined, { month: 'short' })
  return `${wk} ${dayNum} ${mon}`
}

function weekendDate(current: string) {
  const dow = calendarDate(current).dayOfWeek // 1=Mon .. 6=Sat, 7=Sun
  const offset = dow < 6 ? 6 - dow : dow === 6 ? 7 : 6
  return addDays(current, offset)
}

function nextWeekMonday(current: string) {
  const dow = calendarDate(current).dayOfWeek
  return addDays(current, 8 - dow)
}

const repeatPresets: { label: string; value: TaskRepeat | null }[] = [
  { label: 'No repeat', value: null },
  { label: 'Daily', value: { unit: 'day', interval: 1, from: 'schedule' } },
  { label: 'Weekly', value: { unit: 'week', interval: 1, from: 'schedule' } },
  { label: 'Monthly', value: { unit: 'month', interval: 1, from: 'schedule' } },
  { label: 'Yearly', value: { unit: 'year', interval: 1, from: 'schedule' } },
]

export function repeatShortLabel(repeat: TaskRepeat | null): string | null {
  if (!repeat) return null
  if (repeat.interval === 1) {
    if (repeat.unit === 'day') return 'Daily'
    if (repeat.unit === 'week') return 'Weekly'
    if (repeat.unit === 'month') return 'Monthly'
    return 'Yearly'
  }
  return `Every ${repeat.interval} ${repeat.unit}s`
}

export default function SmartDatePicker({
  current,
  dueDate,
  dueTime,
  endTime,
  repeat,
  disabled,
  onScheduleChange,
  onRepeatChange,
  onClose,
}: {
  current: string
  dueDate: string | null
  dueTime: string | null
  endTime: string | null
  repeat: TaskRepeat | null
  disabled: boolean
  onScheduleChange: (next: {
    date: string | null
    time: string | null
    endTime?: string | null
  }) => void
  onRepeatChange: (next: TaskRepeat | null) => void
  onClose: () => void
}) {
  const [query, setQuery] = useState('')
  const [panel, setPanel] = useState<'none' | 'time' | 'repeat'>('none')
  const id = useId()

  const tomorrow = addDays(current, 1)
  const weekend = weekendDate(current)
  const nextMonday = nextWeekMonday(current)

  const parsedDate = query.trim() ? recognizeDates(query, current).at(-1) ?? null : null
  const parsedTime = query.trim() ? recognizeTimes(query).at(-1) ?? null : null
  const hasParsed = !!(parsedDate || parsedTime)

  const applyParsed = () => {
    if (!hasParsed) return
    onScheduleChange({
      date: parsedDate?.date ?? dueDate ?? current,
      time: parsedTime?.time ?? dueTime,
      endTime: parsedTime?.endTime ?? endTime,
    })
    setQuery('')
    onClose()
  }

  const pickDay = (date: string | null) => {
    onScheduleChange({
      date,
      time: date ? dueTime : null,
      endTime: date ? endTime : null,
    })
    onClose()
  }

  const repeatText = repeatShortLabel(repeat)

  return (
    <div className="smart-date-picker">
      <div className="smart-date-input-wrap">
        <input
          type="text"
          className="smart-date-input"
          aria-label="Type a date"
          placeholder="Type a date"
          value={query}
          disabled={disabled}
          autoFocus
          onChange={(event) => setQuery(event.target.value)}
          onKeyDown={(event) => {
            if (event.key === 'Enter' && hasParsed) {
              event.preventDefault()
              applyParsed()
            }
          }}
        />
        {query && (
          <button
            type="button"
            className="icon-btn icon-btn-sm"
            aria-label="Clear date search"
            onClick={() => setQuery('')}
          >
            <X aria-hidden="true" />
          </button>
        )}
      </div>

      {hasParsed && (
        <button
          type="button"
          className="smart-date-suggestion"
          disabled={disabled}
          onClick={applyParsed}
        >
          <Calendar className="ui-icon" aria-hidden="true" />
          <span className="smart-date-preset-label">
            {formatDate(parsedDate?.date ?? dueDate ?? current, current)}
            {parsedTime?.time ? `, ${parsedTime.time}` : ''}
          </span>
          <span className="smart-date-preset-meta">Enter</span>
        </button>
      )}

      <div className="smart-date-presets">
        <button
          type="button"
          className="smart-date-preset"
          disabled={disabled}
          onClick={() => pickDay(current)}
        >
          <Calendar className="ui-icon smart-date-tone-today" aria-hidden="true" />
          <span className="smart-date-preset-label">Today</span>
          <span className="smart-date-preset-meta">{shortWeekday(current)}</span>
        </button>
        <button
          type="button"
          className="smart-date-preset"
          disabled={disabled}
          onClick={() => pickDay(tomorrow)}
        >
          <Sun className="ui-icon smart-date-tone-tomorrow" aria-hidden="true" />
          <span className="smart-date-preset-label">Tomorrow</span>
          <span className="smart-date-preset-meta">{shortWeekday(tomorrow)}</span>
        </button>
        <button
          type="button"
          className="smart-date-preset"
          disabled={disabled}
          onClick={() => pickDay(weekend)}
        >
          <CalendarDays className="ui-icon smart-date-tone-weekend" aria-hidden="true" />
          <span className="smart-date-preset-label">This weekend</span>
          <span className="smart-date-preset-meta">{shortWeekday(weekend)}</span>
        </button>
        <button
          type="button"
          className="smart-date-preset"
          disabled={disabled}
          onClick={() => pickDay(nextMonday)}
        >
          <CalendarClock className="ui-icon smart-date-tone-nextweek" aria-hidden="true" />
          <span className="smart-date-preset-label">Next week</span>
          <span className="smart-date-preset-meta">{shortWeekdayAndDate(nextMonday)}</span>
        </button>
        {dueDate && (
          <button
            type="button"
            className="smart-date-preset"
            disabled={disabled}
            onClick={() => pickDay(null)}
          >
            <X className="ui-icon" aria-hidden="true" />
            <span className="smart-date-preset-label">No date</span>
          </button>
        )}
      </div>

      <div className="smart-date-divider" />

      <div className="smart-date-calendar">
        <DateCalendar
          value={dueDate}
          showTodayDot
          onChange={(date) => pickDay(date)}
        />
      </div>

      <div className="smart-date-divider" />

      <div className="smart-date-footer-split">
        <button
          type="button"
          className={`smart-date-footer-btn${panel === 'time' || dueTime ? ' is-active' : ''}`}
          aria-expanded={panel === 'time'}
          disabled={disabled}
          onClick={() => setPanel((p) => (p === 'time' ? 'none' : 'time'))}
        >
          <CalendarClock className="ui-icon" aria-hidden="true" />
          <span>{dueTime ?? 'Time'}</span>
        </button>
        <button
          type="button"
          className={`smart-date-footer-btn${panel === 'repeat' || repeat ? ' is-active' : ''}`}
          aria-expanded={panel === 'repeat'}
          disabled={disabled}
          onClick={() => setPanel((p) => (p === 'repeat' ? 'none' : 'repeat'))}
        >
          <Repeat className="ui-icon" aria-hidden="true" />
          <span>{repeatText ?? 'Repeat'}</span>
        </button>
      </div>

      {panel === 'time' && (
        <div className="smart-date-subpanel">
          <div className="smart-date-time-row">
            <label className="field-label" htmlFor={`${id}-time`}>
              Time
            </label>
            <input
              id={`${id}-time`}
              className="field"
              type="time"
              value={dueTime ?? ''}
              disabled={disabled}
              onChange={(event) =>
                onScheduleChange({
                  date: dueDate ?? current,
                  time: event.target.value || null,
                  endTime,
                })
              }
            />
            {dueTime && (
              <button
                type="button"
                className="btn btn-plain btn-sm"
                disabled={disabled}
                onClick={() => onScheduleChange({ date: dueDate, time: null, endTime: null })}
              >
                Clear
              </button>
            )}
          </div>
          {dueTime && (
            <div className="smart-date-time-row">
              <label className="field-label" htmlFor={`${id}-end`}>
                End
              </label>
              <input
                id={`${id}-end`}
                className="field"
                type="time"
                value={endTime ?? ''}
                disabled={disabled}
                onChange={(event) =>
                  onScheduleChange({
                    date: dueDate,
                    time: dueTime,
                    endTime: event.target.value || null,
                  })
                }
              />
            </div>
          )}
        </div>
      )}

      {panel === 'repeat' && (
        <div className="smart-date-subpanel smart-date-repeat-list">
          {repeatPresets.map((preset) => {
            const selected =
              (!preset.value && !repeat) ||
              (!!preset.value &&
                !!repeat &&
                preset.value.unit === repeat.unit &&
                preset.value.interval === repeat.interval)
            return (
              <button
                key={preset.label}
                type="button"
                className={`smart-date-repeat-chip${selected ? ' is-selected' : ''}`}
                disabled={disabled}
                onClick={() => {
                  onRepeatChange(preset.value)
                  if (preset.value && !dueDate) {
                    onScheduleChange({ date: current, time: dueTime, endTime })
                  }
                  setPanel('none')
                }}
              >
                {preset.label}
              </button>
            )
          })}
        </div>
      )}
    </div>
  )
}
