import { useId, useMemo, useRef, useState } from 'react'
import MobileSelect from '../mobile/MobileSelect'
import { platform } from '../platform'
import { DateCalendar } from '../components/DateField'
import {
  Calendar,
  CalendarClock,
  Check,
  ChevronLeft,
  ChevronRight,
  Repeat,
  X,
} from '../icons'
import { dayNumber, formatDate } from './model'
import type { TaskRepeat } from './repeat'
import { addDays, calendarDate } from './schedule'
import { recognizeDates, recognizeTimes } from './smartInput'

const shortWeekdayFmt = new Intl.DateTimeFormat('en-US', { weekday: 'short', timeZone: 'UTC' })
const shortDayMonthFmt = new Intl.DateTimeFormat('en-GB', {
  day: 'numeric',
  month: 'short',
  timeZone: 'UTC',
})

function shortWeekday(iso: string): string {
  return shortWeekdayFmt.format(new Date(dayNumber(iso) * 86_400_000))
}

function shortDayMonth(iso: string): string {
  return shortDayMonthFmt.format(new Date(dayNumber(iso) * 86_400_000))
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

/** Computes a "Later" time ~2 hours from now rounded to the nearest 15-minute slot. */
function laterTimeSlot(): { hhmm: string; label: string } {
  const now = new Date()
  const raw = now.getHours() * 60 + now.getMinutes() + 120
  const rounded = Math.min(23 * 60 + 45, Math.ceil(raw / 15) * 15)
  const h = Math.floor(rounded / 60)
  const m = rounded % 60
  const hhmm = `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}`
  const suffix = h >= 12 ? 'pm' : 'am'
  const h12 = h % 12 || 12
  return { hhmm, label: `${h12}:${String(m).padStart(2, '0')} ${suffix}` }
}

export interface DatePreset {
  id: string
  label: string
  hint: string
  date: string
  time?: string
}
/** The one-tap days beside the calendar. "Later" also sets a time, which a start date has no use for. */
export function datePresets(current: string, withTime: boolean): DatePreset[] {
  const tomorrow = addDays(current, 1)
  const thisWeekend = weekendDate(current)
  const nextMonday = nextWeekMonday(current)
  const nextWeekend = addDays(thisWeekend, 7)
  const twoWeeks = addDays(current, 14)
  const fourWeeks = addDays(current, 28)
  const later = laterTimeSlot()
  return [
    { id: 'today', label: 'Today', hint: shortWeekday(current), date: current },
    {
      id: 'later',
      label: 'Later',
      hint: later.label,
      date: current,
      time: withTime ? later.hhmm : undefined,
    },
    { id: 'tomorrow', label: 'Tomorrow', hint: shortWeekday(tomorrow), date: tomorrow },
    {
      id: 'this-weekend',
      label: 'This weekend',
      hint: shortWeekday(thisWeekend),
      date: thisWeekend,
    },
    { id: 'next-week', label: 'Next week', hint: shortWeekday(nextMonday), date: nextMonday },
    {
      id: 'next-weekend',
      label: 'Next weekend',
      hint: shortDayMonth(nextWeekend),
      date: nextWeekend,
    },
    { id: '2-weeks', label: '2 weeks', hint: shortDayMonth(twoWeeks), date: twoWeeks },
    { id: '4-weeks', label: '4 weeks', hint: shortDayMonth(fourWeeks), date: fourWeeks },
  ]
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

export function formatTime12(hhmm: string): string {
  const [hStr, mStr] = hhmm.split(':')
  const h = Number(hStr)
  const m = Number(mStr)
  if (Number.isNaN(h) || Number.isNaN(m)) return hhmm
  const suffix = h >= 12 ? 'PM' : 'AM'
  const h12 = h % 12 || 12
  return `${h12}:${String(m).padStart(2, '0')} ${suffix}`
}

export const BASE_TIME_SLOTS: { value: string; label: string }[] = Array.from({ length: 96 }, (_, i) => {
  const h = Math.floor(i / 4)
  const m = (i % 4) * 15
  const value = `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}`
  return { value, label: formatTime12(value) }
})

export function minutesAfter(hhmm: string, minutes: number): string {
  const [h, m] = hhmm.split(':').map(Number)
  if (Number.isNaN(h) || Number.isNaN(m)) return '10:00'
  const total = (h * 60 + m + minutes) % 1440
  return `${String(Math.floor(total / 60)).padStart(2, '0')}:${String(total % 60).padStart(2, '0')}`
}

export function oneHourAfter(hhmm: string): string {
  return minutesAfter(hhmm, 60)
}

/** Shared themed 15-minute time dropdown (avoids unstyled native browser time inputs). */
export function TimeSelect({
  id,
  value,
  disabled,
  ariaLabel,
  onChange,
  className = '',
}: {
  id?: string
  value: string
  disabled?: boolean
  ariaLabel: string
  onChange: (next: string) => void
  className?: string
}) {
  const options = useMemo(() => {
    if (!value || BASE_TIME_SLOTS.some((slot) => slot.value === value)) return BASE_TIME_SLOTS
    return [...BASE_TIME_SLOTS, { value, label: formatTime12(value) }].sort((a, b) =>
      a.value.localeCompare(b.value),
    )
  }, [value])

  if (platform.mobile)
    return (
      <MobileSelect
        id={id}
        className={`field smart-date-time-select ${className}`.trim()}
        label={ariaLabel}
        value={value}
        disabled={disabled}
        options={options}
        onChange={onChange}
      />
    )

  return (
    <select
      id={id}
      className={`field smart-date-time-select ${className}`.trim()}
      aria-label={ariaLabel}
      value={value}
      disabled={disabled}
      onChange={(event) => onChange(event.target.value)}
    >
      {options.map((slot) => (
        <option key={slot.value} value={slot.value}>
          {slot.label}
        </option>
      ))}
    </select>
  )
}

type TimeMode = 'allDay' | 'point' | 'range'

export default function SmartDatePicker({
  current,
  dueDate,
  dueTime,
  endTime,
  startDate = null,
  repeat = null,
  disabled = false,
  showStartTab = false,
  showRepeat = true,
  defaultDuration = 60,
  onScheduleChange,
  onStartDateChange,
  onRepeatChange,
  onClose,
}: {
  current: string
  dueDate: string | null
  dueTime: string | null
  endTime: string | null
  startDate?: string | null
  repeat?: TaskRepeat | null
  disabled?: boolean
  showStartTab?: boolean
  showRepeat?: boolean
  defaultDuration?: number
  onScheduleChange: (next: {
    date: string | null
    time: string | null
    endTime?: string | null
  }) => void
  onStartDateChange?: (next: string | null) => void
  onRepeatChange?: (next: TaskRepeat | null) => void
  onClose: () => void
}) {
  const hasStart = showStartTab && !!onStartDateChange
  const [activeField, setActiveField] = useState<'start' | 'due'>('due')
  const [startQuery, setStartQuery] = useState('')
  const [dueQuery, setDueQuery] = useState('')
  const [repeatView, setRepeatView] = useState(false)
  const startInputRef = useRef<HTMLInputElement>(null)
  const dueInputRef = useRef<HTMLInputElement>(null)
  const id = useId()


  const activeQuery = activeField === 'start' ? startQuery : dueQuery
  const parsedDate = activeQuery.trim() ? recognizeDates(activeQuery, current).at(-1) ?? null : null
  const parsedTime =
    activeField === 'due' && activeQuery.trim() ? recognizeTimes(activeQuery).at(-1) ?? null : null
  const hasParsed = !!(parsedDate || parsedTime)

  const activeDate = activeField === 'start' ? startDate : dueDate
  const timeMode: TimeMode = !dueTime ? 'allDay' : endTime ? 'range' : 'point'

  const applyParsed = () => {
    if (!hasParsed) return
    if (activeField === 'start' && onStartDateChange) {
      if (parsedDate?.date) onStartDateChange(parsedDate.date)
      setStartQuery('')
      setActiveField('due')
      dueInputRef.current?.focus()
    } else {
      onScheduleChange({
        date: parsedDate?.date ?? dueDate ?? current,
        time: parsedTime?.time ?? dueTime,
        endTime: parsedTime?.endTime ?? endTime,
      })
      setDueQuery('')
      onClose()
    }
  }

  const pickDay = (date: string | null, opts?: { time?: string | null; close?: boolean }) => {
    if (activeField === 'start' && onStartDateChange) {
      onStartDateChange(date)
      setStartQuery('')
      if (date && !dueDate) {
        setActiveField('due')
        dueInputRef.current?.focus()
      }
      if (opts?.close) onClose()
      return
    }
    const nextTime = opts && 'time' in opts ? (opts.time ?? null) : date ? dueTime : null
    const nextEnd =
      opts && 'time' in opts ? null : date && nextTime ? endTime : null
    onScheduleChange({
      date,
      time: nextTime,
      endTime: nextEnd,
    })
    setDueQuery('')
    if (opts?.close) onClose()
  }

  const setTimeMode = (mode: TimeMode) => {
    const targetDate = dueDate ?? current
    if (mode === 'allDay') {
      onScheduleChange({ date: targetDate, time: null, endTime: null })
    } else if (mode === 'point') {
      onScheduleChange({ date: targetDate, time: dueTime ?? '09:00', endTime: null })
    } else {
      const start = dueTime ?? '09:00'
      const end = endTime && endTime > start ? endTime : minutesAfter(start, defaultDuration)
      onScheduleChange({ date: targetDate, time: start, endTime: end })
    }
  }

  const dueDisplay = dueDate
    ? `${formatDate(dueDate, current)}${dueTime ? ` · ${formatTime12(dueTime)}${endTime ? `–${formatTime12(endTime)}` : ''}` : ''}`
    : ''
  const startDisplay = startDate ? formatDate(startDate, current) : ''
  const repeatText = repeatShortLabel(repeat)

  const presets = useMemo(() => datePresets(current, activeField === 'due'), [current, activeField])

  return (
    <div className={`smart-date-picker${hasStart ? ' has-start-field' : ''}`}>
      {/* Top header: Start date & Due date inputs */}
      <div className="smart-date-header">
        {hasStart && (
          <div
            className={`smart-date-field-box${activeField === 'start' ? ' is-active' : ''}`}
            onClick={() => {
              setActiveField('start')
              startInputRef.current?.focus()
            }}
          >
            <Calendar className="ui-icon smart-date-field-icon" aria-hidden="true" />
            <input
              ref={startInputRef}
              type="text"
              className={`smart-date-field-input${!startQuery && startDate ? ' has-value' : ''}`}
              aria-label="Start date"
              placeholder={startDisplay || 'Start date'}
              value={startQuery}
              disabled={disabled}
              onFocus={() => setActiveField('start')}
              onChange={(event) => setStartQuery(event.target.value)}
              onKeyDown={(event) => {
                if (event.key === 'Enter' && hasParsed) {
                  event.preventDefault()
                  applyParsed()
                }
              }}
            />
            {(startQuery || startDate) && (
              <button
                type="button"
                className="smart-date-field-clear"
                aria-label="Clear start date"
                disabled={disabled}
                onClick={(event) => {
                  event.stopPropagation()
                  if (startQuery) setStartQuery('')
                  else onStartDateChange?.(null)
                }}
              >
                <X aria-hidden="true" />
              </button>
            )}
          </div>
        )}

        <div
          className={`smart-date-field-box${activeField === 'due' ? ' is-active' : ''}`}
          onClick={() => {
            setActiveField('due')
            dueInputRef.current?.focus()
          }}
        >
          <Calendar className="ui-icon smart-date-field-icon" aria-hidden="true" />
          <input
            ref={dueInputRef}
            type="text"
            className={`smart-date-field-input${!dueQuery && dueDate ? ' has-value' : ''}`}
            aria-label="Due date"
            placeholder={dueDisplay || 'Due date'}
            value={dueQuery}
            disabled={disabled}
            autoFocus
            onFocus={() => setActiveField('due')}
            onChange={(event) => setDueQuery(event.target.value)}
            onKeyDown={(event) => {
              if (event.key === 'Enter' && hasParsed) {
                event.preventDefault()
                applyParsed()
              }
            }}
          />
          {(dueQuery || dueDate) && (
            <button
              type="button"
              className="smart-date-field-clear"
              aria-label="Clear due date"
              disabled={disabled}
              onClick={(event) => {
                event.stopPropagation()
                if (dueQuery) setDueQuery('')
                else onScheduleChange({ date: null, time: null, endTime: null })
              }}
            >
              <X aria-hidden="true" />
            </button>
          )}
        </div>
      </div>

      {/* Live natural-language parse suggestion */}
      {hasParsed && (
        <button
          type="button"
          className="smart-date-suggestion"
          disabled={disabled}
          onClick={applyParsed}
        >
          <Calendar className="ui-icon" aria-hidden="true" />
          <span className="smart-date-preset-label">
            {activeField === 'start' ? 'Start: ' : ''}
            {formatDate(parsedDate?.date ?? dueDate ?? current, current)}
            {parsedTime?.time ? ` · ${formatTime12(parsedTime.time)}` : ''}
          </span>
          <span className="smart-date-preset-meta">Enter</span>
        </button>
      )}

      {/* Two-column body: Presets + Recurring on left, Calendar + Time on right */}
      <div className="smart-date-body">
        <div className="smart-date-left">
          {repeatView && showRepeat && onRepeatChange ? (
            <div className="smart-date-repeat-panel">
              <button
                type="button"
                className="smart-date-repeat-back"
                onClick={() => setRepeatView(false)}
              >
                <ChevronLeft className="ui-icon" aria-hidden="true" />
                <span>Set Recurring</span>
              </button>
              <div className="smart-date-repeat-options">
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
                      className={`smart-date-preset-row${selected ? ' is-active' : ''}`}
                      disabled={disabled}
                      onClick={() => {
                        onRepeatChange(preset.value)
                        if (preset.value && !dueDate) {
                          onScheduleChange({ date: current, time: dueTime, endTime })
                        }
                        setRepeatView(false)
                      }}
                    >
                      <span className="smart-date-preset-name">{preset.label}</span>
                      {selected && <Check className="ui-icon smart-date-preset-check" aria-hidden="true" />}
                    </button>
                  )
                })}
              </div>
            </div>
          ) : (
            <>
              <div className="smart-date-presets">
                {presets.map((preset) => {
                  const isActive =
                    preset.id === 'later'
                      ? activeField === 'due' && dueDate === preset.date && dueTime === preset.time
                      : activeDate === preset.date && (preset.id !== 'today' || !dueTime)
                  return (
                    <button
                      key={preset.id}
                      type="button"
                      className={`smart-date-preset-row${isActive ? ' is-active' : ''}`}
                      disabled={disabled}
                      onClick={() =>
                        pickDay(preset.date, {
                          ...(preset.time !== undefined ? { time: preset.time } : {}),
                          close: activeField === 'due' && !hasStart,
                        })
                      }
                    >
                      <span className="smart-date-preset-name">{preset.label}</span>
                      <span className="smart-date-preset-hint">{preset.hint}</span>
                    </button>
                  )
                })}
              </div>

              {showRepeat && onRepeatChange && (
                <div className="smart-date-recurring-footer">
                  <button
                    type="button"
                    className={`smart-date-recurring-btn${repeat ? ' is-set' : ''}`}
                    disabled={disabled}
                    onClick={() => setRepeatView(true)}
                  >
                    {repeat && <Repeat className="ui-icon" aria-hidden="true" />}
                    <span className="smart-date-preset-name">
                      {repeatText ? `Repeats ${repeatText}` : 'Set Recurring'}
                    </span>
                    <ChevronRight className="ui-icon smart-date-recurring-chevron" aria-hidden="true" />
                  </button>
                </div>
              )}
            </>
          )}
        </div>

        <div className="smart-date-right">
          <div className="smart-date-calendar">
            <DateCalendar
              value={activeDate}
              showTodayDot
              navStyle="vertical"
              weekdayFormat="twoLetter"
              dimPast
              rangeStart={startDate}
              rangeEnd={dueDate}
              onJumpToday={() => pickDay(current)}
              onChange={(date) => pickDay(date)}
            />
          </div>

          {activeField === 'due' && (
            <div className="smart-date-time-bar">
              {timeMode === 'allDay' ? (
                <button
                  type="button"
                  className="smart-date-add-time-btn"
                  disabled={disabled}
                  onClick={() => setTimeMode('point')}
                >
                  <CalendarClock className="ui-icon" aria-hidden="true" />
                  <span>Add time</span>
                </button>
              ) : (
                <div className="smart-date-time-editor">
                  <div className="smart-date-time-row">
                    <div className="smart-date-segmented" role="group" aria-label="Time mode">
                      <button
                        type="button"
                        aria-pressed={timeMode === 'point'}
                        className={`smart-date-seg-btn${timeMode === 'point' ? ' is-active' : ''}`}
                        disabled={disabled}
                        onClick={() => setTimeMode('point')}
                      >
                        At time
                      </button>
                      <button
                        type="button"
                        aria-pressed={timeMode === 'range'}
                        className={`smart-date-seg-btn${timeMode === 'range' ? ' is-active' : ''}`}
                        disabled={disabled}
                        onClick={() => setTimeMode('range')}
                      >
                        Range
                      </button>
                    </div>
                    <button
                      type="button"
                      className="smart-date-field-clear"
                      aria-label="Remove time"
                      title="All day"
                      disabled={disabled}
                      onClick={() => setTimeMode('allDay')}
                    >
                      <X aria-hidden="true" />
                    </button>
                  </div>
                  <div className="smart-date-time-inputs">
                    <TimeSelect
                      id={`${id}-time`}
                      ariaLabel="Start time"
                      value={dueTime ?? '09:00'}
                      disabled={disabled}
                      onChange={(nextTime) => {
                        const nextEnd =
                          timeMode === 'range'
                            ? endTime && endTime > nextTime
                              ? endTime
                              : oneHourAfter(nextTime)
                            : null
                        onScheduleChange({
                          date: dueDate ?? current,
                          time: nextTime,
                          endTime: nextEnd,
                        })
                      }}
                    />
                    {timeMode === 'range' && (
                      <>
                        <span className="smart-date-time-arrow" aria-hidden="true">
                          →
                        </span>
                        <TimeSelect
                          id={`${id}-end`}
                          ariaLabel="End time"
                          value={endTime ?? oneHourAfter(dueTime ?? '09:00')}
                          disabled={disabled}
                          onChange={(nextEnd) =>
                            onScheduleChange({
                              date: dueDate ?? current,
                              time: dueTime ?? '09:00',
                              endTime: nextEnd,
                            })
                          }
                        />
                      </>
                    )}
                  </div>
                </div>
              )}
            </div>
          )}
        </div>
      </div>
    </div>
  )
}
