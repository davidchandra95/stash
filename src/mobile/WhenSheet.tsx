import {
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  useSyncExternalStore,
  type ReactNode,
} from 'react'
import { DateCalendar } from '../components/DateField'
import { Bell, Calendar, CalendarClock, Check, ChevronRight, Repeat, X } from '../icons'
import { applyTaskScheduleChange, updateTask, updateTaskDate } from '../projects/actions'
import { formatDate, formatRange, today, type Task } from '../projects/model'
import {
  maxReminders,
  reminderAnchor,
  reminderChoices,
  reminderLabel,
  taskReminders,
} from '../projects/reminders'
import {
  cancelSnooze,
  requestReminderPermission,
  useReminderState,
} from '../projects/reminderService'
import {
  formatRepeat,
  maxRepeatInterval,
  nextOccurrence,
  repeatAnchor,
  weekdayNames,
  type TaskRepeat,
} from '../projects/repeat'
import {
  isPlainRepeat,
  ordinal,
  repeatRule,
  repeatUnits,
  saveRepeat,
} from '../projects/RepeatEditor'
import {
  addDays,
  calendarDate,
  clockAt,
  dayAt,
  displayZone,
  effectiveDueDate,
  getDefaultTaskDuration,
  subscribeDisplayZone,
} from '../projects/schedule'
import {
  BASE_TIME_SLOTS,
  datePresets,
  formatTime12,
  minutesAfter,
  repeatShortLabel,
  TimeSelect,
} from '../projects/SmartDatePicker'
import { recognizeDates, recognizeTimes } from '../projects/smartInput'
import { ReminderPermission } from '../projects/TaskReminders'

/*
 * A task's date, time, repeat and reminders in one bottom sheet: the phone counterpart of the
 * desktop SmartDatePicker. Every change saves at once, through the same store actions.
 */

export type WhenView = 'main' | 'time' | 'repeat' | 'reminders' | 'deadline'
export const whenTitles: Record<WhenView, string> = {
  main: 'Date & time',
  time: 'Time',
  repeat: 'Repeat',
  reminders: 'Reminders',
  deadline: 'Deadline',
}

const minutesOf = (time: string) => Number(time.slice(0, 2)) * 60 + Number(time.slice(3))
/** Minutes from one clock time to the next `to`, past midnight if it must be. */
const minutesBetween = (from: string, to: string) =>
  (minutesOf(to) - minutesOf(from) + 1440) % 1440 || 1440
const duration = (minutes: number) =>
  [minutes >= 60 && `${Math.floor(minutes / 60)}h`, minutes % 60 && `${minutes % 60}m`]
    .filter(Boolean)
    .join(' ')
/** "9:00 – 10:00 AM", naming both halves of the day when they differ or the end is the next day. */
const timeSpan = (start: string, end: string) => {
  const [from, to] = [formatTime12(start), formatTime12(end)]
  return `${end > start && from.slice(-2) === to.slice(-2) ? from.slice(0, -3) : from} – ${to}`
}

/** The day and clock times a task shows, with its last day when it runs for more than one. */
function whenOf(task: Task, zone: string) {
  const { schedule } = task
  if (schedule?.kind === 'allDay') {
    const last = addDays(schedule.end, -1)
    return {
      date: schedule.start,
      time: null,
      endTime: null,
      last: last > schedule.start ? last : null,
    }
  }
  if (schedule) {
    const range = schedule.kind === 'range' ? schedule : null
    return {
      date: dayAt(schedule.start, zone),
      time: clockAt(schedule.start, zone),
      endTime: range && clockAt(range.end, zone),
      last: range && range.end - range.start > 86_400_000 ? dayAt(range.end, zone) : null,
    }
  }
  return { date: effectiveDueDate(task, zone), time: task.dueTime, endTime: null, last: null }
}
export function whenText(task: Task, zone = displayZone()) {
  const { date, time, endTime, last } = whenOf(task, zone)
  if (!date) return ''
  if (last)
    return time && endTime
      ? `${formatDate(date)}, ${formatTime12(time)} – ${formatDate(last)}, ${formatTime12(endTime)}`
      : formatRange(date, last)
  if (!time) return formatDate(date)
  return `${formatDate(date)} · ${endTime ? timeSpan(time, endTime) : formatTime12(time)}`
}
const momentText = (at: number, zone = displayZone()) => {
  const day = dayAt(at, zone)
  return `${day === today() ? 'Today' : formatDate(day)}, ${formatTime12(clockAt(at, zone))}`
}
/** A due day kept apart from the work time. */
export const separateDeadline = (task: Task) =>
  task.schedule && !task.dueLinked ? task.dueDate : null

function Segments<T extends string>({
  label,
  options,
  value,
  disabled,
  onChange,
}: {
  label: string
  options: { id: T; label: string }[]
  value: T
  disabled: boolean
  onChange: (value: T) => void
}) {
  return (
    <div className="mobile-segments" role="group" aria-label={label}>
      {options.map((option) => (
        <button
          key={option.id}
          type="button"
          aria-pressed={option.id === value}
          disabled={disabled}
          onClick={() => onChange(option.id)}
        >
          {option.label}
        </button>
      ))}
    </div>
  )
}

function Option({
  selected,
  disabled,
  square,
  detail,
  onClick,
  children,
}: {
  selected: boolean
  disabled: boolean
  square?: boolean
  detail?: ReactNode
  onClick: () => void
  children: ReactNode
}) {
  return (
    <button
      type="button"
      className={`mobile-when-option ${square ? 'is-square' : ''}`}
      aria-pressed={selected}
      disabled={disabled}
      onClick={onClick}
    >
      <span className="mobile-when-mark">{selected && <Check aria-hidden="true" />}</span>
      {children}
      {detail && <span className="mobile-sheet-value">{detail}</span>}
    </button>
  )
}

const wheelRow = 36
interface Slot {
  value: string
  label: string
  hint?: string
}
/** Times as a scrolling wheel; the row that stops in the middle is the value. */
function TimeWheel({
  label,
  slots,
  value,
  disabled,
  onChange,
}: {
  label: string
  slots: Slot[]
  value: string
  disabled: boolean
  onChange: (value: string) => void
}) {
  const wheel = useRef<HTMLDivElement>(null)
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined)
  const touching = useRef(false)
  const index = Math.max(
    0,
    slots.findIndex((slot) => slot.value === value),
  )
  useLayoutEffect(() => {
    wheel.current!.scrollTop = index * wheelRow
  }, [index, slots.length])
  const commit = () => {
    clearTimeout(timer.current)
    timer.current = undefined
    const slot = slots[Math.round(wheel.current!.scrollTop / wheelRow)]
    if (slot && slot.value !== value && !disabled) onChange(slot.value)
  }
  const settle = () => {
    clearTimeout(timer.current)
    if (!touching.current) timer.current = setTimeout(() => latest.current(), 140)
  }
  const latest = useRef(commit)
  latest.current = commit
  useEffect(() => {
    // Tapping Done, or another control, while the wheel still turns keeps the row it had reached.
    const flush = (event: PointerEvent) => {
      if (timer.current !== undefined && !wheel.current?.contains(event.target as Node))
        latest.current()
    }
    document.addEventListener('pointerdown', flush, true)
    return () => {
      clearTimeout(timer.current)
      document.removeEventListener('pointerdown', flush, true)
    }
  }, [])
  return (
    <div className="mobile-wheel-column">
      <span aria-hidden="true">{label}</span>
      <div className="mobile-wheel-frame">
        <div
          ref={wheel}
          className="mobile-wheel"
          aria-hidden="true"
          onScroll={settle}
          onTouchStart={() => {
            touching.current = true
            clearTimeout(timer.current)
          }}
          onTouchEnd={() => {
            touching.current = false
            settle()
          }}
          onTouchCancel={() => {
            touching.current = false
            settle()
          }}
        >
          {slots.map((slot) => (
            <button
              key={slot.value}
              type="button"
              tabIndex={-1}
              disabled={disabled}
              onClick={() => onChange(slot.value)}
            >
              {slot.label}
              {slot.hint && <small>{slot.hint}</small>}
            </button>
          ))}
        </div>
      </div>
      {/* A wheel says nothing to a screen reader or keyboard; this list does the same job. */}
      <TimeSelect
        className="mobile-wheel-select"
        ariaLabel={`${label} time`}
        value={value}
        disabled={disabled}
        onChange={onChange}
      />
    </div>
  )
}

const withSlot = (value: string): Slot[] =>
  BASE_TIME_SLOTS.some((slot) => slot.value === value)
    ? BASE_TIME_SLOTS
    : [...BASE_TIME_SLOTS, { value, label: formatTime12(value) }].sort((a, b) =>
        a.value.localeCompare(b.value),
      )

function TimeView({ task, zone, disabled }: { task: Task; zone: string; disabled: boolean }) {
  const when = whenOf(task, zone)
  const { time, endTime } = when
  const date = when.date ?? today()
  const mode = !time ? 'allDay' : endTime ? 'range' : 'point'
  const save = (nextTime: string | null, nextEnd: string | null = null) =>
    applyTaskScheduleChange(task, { date, time: nextTime, endTime: nextEnd }, zone)
  const start = time ?? '09:00'
  const length = endTime ? minutesBetween(start, endTime) : 0
  return (
    <div className="mobile-when">
      <Segments
        label="Time mode"
        value={mode}
        disabled={disabled}
        options={[
          { id: 'allDay', label: 'All day' },
          { id: 'point', label: 'At time' },
          { id: 'range', label: 'Range' },
        ]}
        onChange={(next) => {
          if (next === mode) return
          if (next === 'allDay') save(null)
          else if (next === 'point') save(start)
          else save(start, minutesAfter(start, getDefaultTaskDuration()))
        }}
      />
      {time && (
        <div className="mobile-wheels">
          <TimeWheel
            label={endTime ? 'Starts' : 'Time'}
            slots={withSlot(time)}
            value={time}
            disabled={disabled}
            // Moving the start keeps the length.
            onChange={(next) => save(next, endTime && minutesAfter(next, length))}
          />
          {endTime && (
            <TimeWheel
              // The list is counted from the start, so a new start is a new list; a reordered one
              // would keep its scroll snapped to the wrong row.
              key={time}
              label="Ends"
              slots={withSlot(endTime)
                .filter((slot) => slot.value !== time || slot.value === endTime)
                .map((slot) => ({
                  ...slot,
                  hint: `${duration(minutesBetween(time, slot.value))}${slot.value <= time ? ', next day' : ''}`,
                }))
                .sort(
                  (a, b) => minutesBetween(time, a.value) - minutesBetween(time, b.value),
                )}
              value={endTime}
              disabled={disabled}
              onChange={(next) => save(time, next)}
            />
          )}
        </div>
      )}
      <Replaces task={task} zone={zone} />
      <p className="mobile-when-hint" role="status">
        {!when.date
          ? 'No date yet. Picking a time sets it to today.'
          : when.last || time
            ? `${whenText(task, zone)}${endTime && !when.last ? ` (${duration(length)})` : ''}`
            : `${formatDate(date)}, all day`}
      </p>
    </div>
  )
}

/** Changing the date keeps one day and one due date, as on desktop. Say so while there is more. */
function Replaces({ task, zone }: { task: Task; zone: string }) {
  const deadline = separateDeadline(task)
  const { last } = whenOf(task, zone)
  if (!deadline && !last) return null
  return (
    <p className="mobile-when-hint is-warning">
      {last && `This task runs until ${formatDate(last)}. A new date or time makes it one day. `}
      {deadline && `A new date or time replaces the ${formatDate(deadline)} deadline.`}
    </p>
  )
}

function RepeatView({ task, disabled }: { task: Task; disabled: boolean }) {
  const repeat = task.repeat ?? null
  const current = today()
  const anchor = repeatAnchor(task) ?? current
  const date = calendarDate(anchor)
  const [custom, setCustom] = useState(false)
  const fromSchedule = repeat?.from !== 'completion'
  const selected = !repeat
    ? 'none'
    : custom || !isPlainRepeat(repeat, date.dayOfWeek)
      ? 'custom'
      : repeat.unit
  const save = (next: TaskRepeat | null) => saveRepeat(task, next)
  const pick = (unit: TaskRepeat['unit']) => {
    setCustom(false)
    save(repeatRule(anchor, unit, repeat?.from))
  }
  const option = (id: TaskRepeat['unit'], label: string, on = '') => (
    <Option selected={selected === id} disabled={disabled} onClick={() => pick(id)}>
      {label}
      {fromSchedule && on}
    </Option>
  )
  return (
    <div className="mobile-when">
      <Option
        selected={!repeat}
        disabled={disabled}
        onClick={() => {
          setCustom(false)
          save(null)
        }}
      >
        Never
      </Option>
      {option('day', 'Daily')}
      {option('week', 'Weekly', ` on ${weekdayNames[date.dayOfWeek - 1]}`)}
      {option('month', 'Monthly', ` on the ${ordinal(date.day)}`)}
      {option('year', 'Yearly', ` on ${formatDate(anchor, anchor)}`)}
      <Option
        selected={selected === 'custom'}
        disabled={disabled}
        detail={selected === 'custom' && repeat && formatRepeat(repeat)}
        onClick={() => {
          setCustom(true)
          if (!repeat) save(repeatRule(anchor, 'week'))
        }}
      >
        Custom
      </Option>
      {repeat && selected === 'custom' && (
        <>
          <div className="mobile-when-row">
            <span>Every</span>
            <span className="mobile-stepper" role="group" aria-label="Repeat interval">
              <button
                type="button"
                aria-label="Fewer"
                disabled={disabled || repeat.interval <= 1}
                onClick={() => save({ ...repeat, interval: repeat.interval - 1 })}
              >
                −
              </button>
              <output>{repeat.interval}</output>
              <button
                type="button"
                aria-label="More"
                disabled={disabled || repeat.interval >= maxRepeatInterval}
                onClick={() => save({ ...repeat, interval: repeat.interval + 1 })}
              >
                +
              </button>
            </span>
          </div>
          <Segments
            label="Repeat unit"
            value={repeat.unit}
            disabled={disabled}
            options={repeatUnits.map(({ id }) => ({
              id,
              label: `${id[0].toUpperCase()}${id.slice(1)}${repeat.interval > 1 ? 's' : ''}`,
            }))}
            onChange={(unit) => {
              setCustom(true)
              save(repeatRule(anchor, unit, repeat.from, repeat.interval))
            }}
          />
          {repeat.unit === 'week' && fromSchedule && (
            <div className="mobile-weekdays" role="group" aria-label="Repeat on">
              {weekdayNames.map((name, index) => {
                const days = repeat.weekdays ?? []
                const pressed = days.includes(index + 1)
                return (
                  <button
                    key={name}
                    type="button"
                    aria-label={name}
                    aria-pressed={pressed}
                    // A weekly repeat from the schedule always keeps one day.
                    disabled={disabled || (pressed && days.length === 1)}
                    onClick={() =>
                      save({
                        ...repeat,
                        weekdays: pressed
                          ? days.filter((day) => day !== index + 1)
                          : [...days, index + 1],
                      })
                    }
                  >
                    {name[0]}
                  </button>
                )
              })}
            </div>
          )}
        </>
      )}
      {repeat && (
        <>
          <p className="mobile-when-label">Count from</p>
          <Segments
            label="Count from"
            value={repeat.from}
            disabled={disabled}
            options={[
              { id: 'schedule', label: 'Scheduled date' },
              { id: 'completion', label: 'After completion' },
            ]}
            onChange={(from) => save(repeatRule(anchor, repeat.unit, from, repeat.interval))}
          />
          <p className="mobile-when-hint" role="status">
            {fromSchedule
              ? `After you complete this, it returns on ${formatDate(nextOccurrence(repeat, anchor, current).date, current)}.`
              : `After you complete this, it returns ${formatRepeat(repeat)}.`}
          </p>
        </>
      )}
    </div>
  )
}

function RemindersView({
  task,
  disabled,
  onView,
}: {
  task: Task
  disabled: boolean
  onView: (view: WhenView) => void
}) {
  const { status, snoozes, error } = useReminderState()
  const anchor = reminderAnchor(task)
  if (!anchor)
    return (
      <div className="mobile-when">
        <p className="mobile-when-hint">Reminders count back from the date, so set one first.</p>
        <button type="button" className="btn" disabled={disabled} onClick={() => onView('main')}>
          Set a date
        </button>
      </div>
    )
  const chosen = taskReminders(task, anchor.kind)
  const full = chosen.length >= maxReminders
  const now = Date.now()
  return (
    <div className="mobile-when">
      {chosen.length > 0 && <ReminderPermission status={status} />}
      {snoozes
        .filter((snooze) => snooze.taskId === task.id && snooze.until > now)
        .map((snooze) => (
          <div key={snooze.id} className="mobile-when-row">
            <span>Snoozed until {momentText(snooze.until)}</span>
            <button
              type="button"
              className="btn btn-sm"
              disabled={disabled}
              onClick={() => void cancelSnooze(snooze.id)}
            >
              Cancel snooze
            </button>
          </div>
        ))}
      {reminderChoices(task).map((minutes) => {
        const selected = chosen.includes(minutes)
        const at = anchor.at - minutes * 60_000
        return (
          <Option
            key={minutes}
            square
            selected={selected}
            disabled={disabled || (full && !selected)}
            detail={<span className={at <= now ? 'is-past' : ''}>{momentText(at)}</span>}
            onClick={() => {
              updateTask(task, {
                reminders: selected
                  ? chosen.filter((value) => value !== minutes)
                  : [...chosen, minutes].sort((a, b) => a - b),
              })
              if (!selected && status === 'notDetermined') void requestReminderPermission()
            }}
          >
            {reminderLabel(minutes, anchor.kind)}
          </Option>
        )
      })}
      <p className="mobile-when-hint">
        {full
          ? `That’s the limit of ${maxReminders} reminders.`
          : anchor.kind === 'day'
            ? 'All-day tasks remind at 9:00 AM. Add a time for minutes or hours before.'
            : `Pick up to ${maxReminders}.`}
      </p>
      {error && (
        <p role="alert" className="field-error">
          {error}
        </p>
      )}
    </div>
  )
}

/** One-tap days. `time` is undefined where only a day is chosen, which leaves out Later. */
function QuickDates({
  current,
  date,
  time,
  disabled,
  onPick,
}: {
  current: string
  date: string | null
  time?: string | null
  disabled: boolean
  onPick: (date: string, time?: string) => void
}) {
  const withTime = time !== undefined
  return (
    <div className="mobile-when-presets" role="group" aria-label="Quick dates">
      {datePresets(current, withTime)
        .filter((preset) => preset.id !== 'later' || preset.time)
        .map((preset) => (
          <button
            key={preset.id}
            type="button"
            aria-pressed={
              date === preset.date &&
              (preset.time ? time === preset.time : preset.id !== 'today' || !time)
            }
            disabled={disabled}
            onClick={() => onPick(preset.date, preset.time)}
          >
            {preset.label}
            <small>{preset.hint}</small>
          </button>
        ))}
    </div>
  )
}

/** The Add sheet's date: quick picks, the calendar and a time, for a task that isn't saved yet. */
export function DraftDatePicker({
  date,
  time,
  endTime,
  disabled,
  onChange,
}: {
  date: string | null
  time: string | null
  endTime: string | null
  disabled: boolean
  onChange: (next: { date: string | null; time: string | null; endTime?: string | null }) => void
}) {
  const current = today()
  return (
    <div className="mobile-when">
      <QuickDates
        current={current}
        date={date}
        time={time}
        disabled={disabled}
        onPick={(next, presetTime) =>
          onChange(presetTime ? { date: next, time: presetTime } : { date: next, time, endTime })
        }
      />
      <div className="mobile-when-calendar" inert={disabled || undefined}>
        <DateCalendar
          value={date}
          showTodayDot
          weekdayFormat="twoLetter"
          dimPast
          onChange={(next) => onChange({ date: next, time, endTime })}
        />
      </div>
      <div className="mobile-when-row">
        <button
          type="button"
          className="btn btn-sm"
          disabled={disabled || !date}
          onClick={() => onChange({ date: null, time: null })}
        >
          No date
        </button>
        {time ? (
          <span className="mobile-draft-time">
            <TimeSelect
              ariaLabel="Time"
              value={time}
              disabled={disabled}
              onChange={(next) =>
                onChange({
                  date,
                  time: next,
                  endTime: endTime && minutesAfter(next, minutesBetween(time, endTime)),
                })
              }
            />
            <button
              type="button"
              className="mobile-when-clear"
              aria-label="Clear time"
              disabled={disabled}
              onClick={() => onChange({ date, time: null })}
            >
              <X aria-hidden="true" />
            </button>
          </span>
        ) : (
          <button
            type="button"
            className="btn btn-sm"
            disabled={disabled}
            onClick={() => onChange({ date: date ?? current, time: '09:00' })}
          >
            Add time
          </button>
        )}
      </div>
    </div>
  )
}

function MainView({
  task,
  zone,
  disabled,
  onView,
}: {
  task: Task
  zone: string
  disabled: boolean
  onView: (view: WhenView) => void
}) {
  const current = today()
  const { date: due, time, endTime } = whenOf(task, zone)
  const start = task.startDate
  const [field, setField] = useState<'start' | 'due'>('due')
  const [query, setQuery] = useState('')
  const active = field === 'start' ? start : due
  const closed = task.status === 'done' || task.status === 'cancelled'
  const schedule = (
    date: string | null,
    nextTime: string | null = null,
    nextEnd: string | null = null,
  ) => applyTaskScheduleChange(task, { date, time: nextTime, endTime: nextEnd }, zone)
  const pick = (date: string, presetTime?: string) => {
    if (field === 'start') {
      updateTaskDate(task, 'startDate', date)
      if (!due) setField('due')
    } else if (presetTime) schedule(date, presetTime)
    // Picking the day it already has must not flatten a longer schedule.
    else if (date !== due) schedule(date, time, endTime)
  }
  const parsedDate = query.trim() ? recognizeDates(query, current).at(-1) : undefined
  const parsedTime = field === 'due' && query.trim() ? recognizeTimes(query).at(-1) : undefined
  const parsed = !!(parsedDate || parsedTime)
  const parsedDay = parsedDate?.date ?? active ?? current
  const apply = () => {
    if (!parsed || disabled) return
    if (parsedTime) schedule(parsedDay, parsedTime.time, parsedTime.endTime ?? null)
    else pick(parsedDay)
    setQuery('')
  }
  const fieldBox = (id: 'start' | 'due', label: string, value: string | null, clear: () => void) => (
    <div className={`mobile-when-field ${field === id ? 'is-active' : ''}`}>
      <button
        type="button"
        aria-pressed={field === id}
        disabled={disabled}
        onClick={() => setField(id)}
      >
        <small>{label}</small>
        <span className={value ? undefined : 'is-empty'}>
          {value ? formatDate(value) : 'Not set'}
        </span>
      </button>
      {value && (
        <button
          type="button"
          className="mobile-when-clear"
          aria-label={`Clear ${id} date`}
          disabled={disabled}
          onClick={clear}
        >
          <X aria-hidden="true" />
        </button>
      )}
    </div>
  )
  const link = (view: WhenView, icon: ReactNode, label: string, value: string) => (
    <button
      type="button"
      className="mobile-when-link"
      disabled={disabled}
      onClick={() => onView(view)}
    >
      {icon}
      {label}
      <span className={`mobile-sheet-value ${value ? 'is-set' : ''}`}>{value || 'None'}</span>
      <ChevronRight aria-hidden="true" className="mobile-prop-chevron" />
    </button>
  )
  const anchor = reminderAnchor(task, zone)
  const reminders = anchor ? [...taskReminders(task, anchor.kind)].sort((a, b) => a - b) : []
  const timeText = time ? (endTime ? timeSpan(time, endTime) : formatTime12(time)) : ''
  return (
    <div className="mobile-when">
      <div className="mobile-when-fields">
        {fieldBox('start', 'Start', start, () => updateTaskDate(task, 'startDate', null))}
        {fieldBox('due', timeText ? `Due · ${timeText}` : 'Due', due, () => schedule(null))}
      </div>
      {start && due && start > due && (
        <p role="alert" className="field-error">
          The start date is after the due date.
        </p>
      )}
      <Replaces task={task} zone={zone} />
      <input
        className="mobile-when-input"
        aria-label={field === 'start' ? 'Type a start date' : 'Type a date or time'}
        placeholder={
          field === 'start' ? 'Type it: fri, jan 5, in 3 days' : 'Type it: fri 3pm, jan 5, in 3 days'
        }
        enterKeyHint="done"
        autoComplete="off"
        value={query}
        disabled={disabled}
        onChange={(event) => setQuery(event.target.value)}
        onKeyDown={(event) => {
          if (event.key !== 'Enter' || event.nativeEvent.isComposing) return
          event.preventDefault()
          apply()
          event.currentTarget.blur()
        }}
      />
      {parsed ? (
        <button type="button" className="mobile-when-parsed" disabled={disabled} onClick={apply}>
          <Calendar aria-hidden="true" />
          <span>
            {formatDate(parsedDay)}
            {parsedTime &&
              ` · ${parsedTime.endTime ? timeSpan(parsedTime.time, parsedTime.endTime) : formatTime12(parsedTime.time)}`}
          </span>
          <b>Set</b>
        </button>
      ) : (
        <QuickDates
          current={current}
          date={active}
          time={field === 'due' ? time : undefined}
          disabled={disabled}
          onPick={pick}
        />
      )}
      <div className="mobile-when-calendar" inert={disabled || undefined}>
        <DateCalendar
          value={active}
          showTodayDot
          weekdayFormat="twoLetter"
          dimPast
          rangeStart={start}
          rangeEnd={due}
          onChange={(date) => pick(date)}
        />
      </div>
      {link(
        'time',
        <CalendarClock aria-hidden="true" />,
        'Time',
        timeText || (due ? 'All day' : ''),
      )}
      {!closed &&
        link(
          'repeat',
          <Repeat aria-hidden="true" />,
          'Repeat',
          repeatShortLabel(task.repeat ?? null) ?? '',
        )}
      {link(
        'reminders',
        <Bell aria-hidden="true" />,
        'Reminders',
        anchor && reminders.length
          ? `${reminderLabel(reminders[0], anchor.kind)}${reminders.length > 1 ? ` +${reminders.length - 1}` : ''}`
          : '',
      )}
    </div>
  )
}

export default function WhenSheet({
  task,
  view,
  disabled,
  onView,
}: {
  task: Task
  view: WhenView
  disabled: boolean
  onView: (view: WhenView) => void
}) {
  const zone = useSyncExternalStore(subscribeDisplayZone, displayZone)
  const root = useRef<HTMLDivElement>(null)
  const shown = useRef(view)
  useEffect(() => {
    if (shown.current === view) return
    shown.current = view
    // The tapped row left with the old page; keep focus inside the sheet, at the new page's top.
    root.current?.focus()
    root.current?.parentElement?.scrollTo?.(0, 0)
  }, [view])
  return (
    <div ref={root} tabIndex={-1} role="group" aria-label={whenTitles[view]} className="mobile-when-page">
      {view === 'main' && (
        <MainView task={task} zone={zone} disabled={disabled} onView={onView} />
      )}
      {view === 'time' && <TimeView task={task} zone={zone} disabled={disabled} />}
      {view === 'repeat' && <RepeatView task={task} disabled={disabled} />}
      {view === 'reminders' && (
        <RemindersView task={task} disabled={disabled} onView={onView} />
      )}
      {view === 'deadline' && (
        <div className="mobile-when">
          <p className="mobile-when-hint">
            This task is due on its own day, apart from its work time.
          </p>
          <div className="mobile-when-calendar" inert={disabled || undefined}>
            <DateCalendar
              value={task.dueDate}
              weekdayFormat="twoLetter"
              dimPast
              onChange={(dueDate) => updateTask(task, { dueDate })}
            />
          </div>
          <button
            type="button"
            className="btn"
            disabled={disabled || !task.dueDate}
            onClick={() => updateTask(task, { dueDate: null })}
          >
            Remove deadline
          </button>
        </div>
      )}
    </div>
  )
}
