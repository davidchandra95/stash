import { useEffect, useState, type CSSProperties } from 'react'
import AppTooltip from '../components/AppTooltip'
import DateField from '../components/DateField'
import { useApp, useBlocked } from '../app/context'
import { notebookColors } from '../notebookColors'
import {
  Activity,
  Archive,
  ArchiveRestore,
  ChevronLeft,
  ChevronRight,
  CircleCheck,
  Flame,
  Target,
  Trash2,
  X,
} from '../icons'
import { addDays, calendarDate } from '../projects/schedule'
import { formatDate, today } from '../projects/model'
import { checkinOf, deleteHabit, setCheckin, setHabitArchived, updateHabit } from './actions'
import { FrequencyEditor, HabitDay, formatDay, habitColor } from './HabitParts'
import {
  checkinId,
  formatStreak,
  habitNotes,
  habitStats,
  isDue,
  maxCheckinNote,
  maxHabitName,
  weekdayLabel,
  weekStart,
  type Habit,
  type HabitCheckin,
} from './model'

const monthFormat = new Intl.DateTimeFormat('en-US', { month: 'long', year: 'numeric', timeZone: 'UTC' })

/** The desktop habit inspector: a pane bar with Archive, Delete and Close over the habit body. */
export default function HabitDetail({
  habit,
  selectedDate,
}: {
  habit: Habit
  selectedDate?: string
}) {
  const app = useApp()
  const blocked = useBlocked()
  const archived = habit.archivedAt !== null
  return (
    <aside className="task-detail habit-detail" aria-label="Habit details" data-pane="task" style={habitColor(habit)}>
      <div className="pane-bar" data-tauri-drag-region>
        <span className="task-detail-context">
          <span className="habit-dot" aria-hidden="true" />
          <span>Habit</span>
        </span>
        <span className="pane-spacer" data-tauri-drag-region />
        <AppTooltip instant label={archived ? 'Restore habit' : 'Archive habit'} disabled={blocked}>
          <button
            className="icon-btn"
            aria-label={archived ? 'Restore habit' : 'Archive habit'}
            disabled={blocked}
            onClick={() => setHabitArchived(habit, !archived)}
          >
            {archived ? <ArchiveRestore aria-hidden="true" /> : <Archive aria-hidden="true" />}
          </button>
        </AppTooltip>
        <AppTooltip instant label="Delete habit" disabled={blocked}>
          <button
            className="icon-btn"
            aria-label="Delete habit"
            disabled={blocked}
            onClick={() => {
              app.setSelectedHabitId(null)
              deleteHabit(habit, app.setProjectNotice)
            }}
          >
            <Trash2 aria-hidden="true" />
          </button>
        </AppTooltip>
        <AppTooltip instant label="Close" shortcut="Esc">
          <button className="icon-btn" aria-label="Close habit details" onClick={() => app.setSelectedHabitId(null)}>
            <X aria-hidden="true" />
          </button>
        </AppTooltip>
      </div>
      <div
        className="task-detail-body"
        onKeyDown={(event) => {
          if (event.key === 'Escape' && !event.defaultPrevented) app.setSelectedHabitId(null)
        }}
      >
        <HabitBody
          habit={habit}
          checkins={app.habits.checkins}
          disabled={blocked}
          initialDate={selectedDate}
        />
      </div>
      <div className="task-detail-footer">
        Started {formatDate(habit.startDate)}
        {archived && ' · Archived'}
      </div>
    </aside>
  )
}

/**
 * Name, 2x2 stats, a month of check-ins, an inline Habit Log note editor, and settings.
 * Shared by the desktop inspector and the Android habit page.
 */
export function HabitBody({
  habit,
  checkins,
  disabled: blocked,
  initialDate,
  mobile = false,
}: {
  habit: Habit
  checkins: HabitCheckin[]
  disabled: boolean
  initialDate?: string
  mobile?: boolean
}) {
  const current = today()
  const [name, setName] = useState(habit.name)
  useEffect(() => setName(habit.name), [habit.name])
  const [month, setMonth] = useState((initialDate ?? current).slice(0, 7))
  const [selectedDate, setSelectedDate] = useState(initialDate ?? current)
  useEffect(() => {
    if (initialDate) {
      setSelectedDate(initialDate)
      setMonth(initialDate.slice(0, 7))
    }
  }, [initialDate])

  const stats = habitStats(habit, checkins, current)
  const notes = habitNotes(habit, checkins)
  const byId = new Map(checkins.map((c) => [c.id, c]))
  const archived = habit.archivedAt !== null

  const first = `${month}-01`
  const daysInMonth = calendarDate(first).daysInMonth
  const gridStart = weekStart(first)
  const cells = Array.from({ length: Math.ceil((daysInMonth + calendarDate(first).dayOfWeek - 1) / 7) * 7 }, (_, i) =>
    addDays(gridStart, i),
  )
  const shiftMonth = (delta: number) => setMonth(calendarDate(first).add({ months: delta }).toString().slice(0, 7))

  // Monthly check-ins & completion rate for the currently viewed month
  let monthlyDone = 0
  let monthlyDue = 0
  for (let d = 1; d <= daysInMonth; d++) {
    const date = `${month}-${String(d).padStart(2, '0')}`
    if (date > current) break
    if (byId.get(checkinId(habit.id, date))?.done) monthlyDone++
    if (isDue(habit, date)) monthlyDue++
  }
  const monthlyRate = monthlyDue > 0 ? Math.min(100, Math.round((monthlyDone / monthlyDue) * 100)) : 0

  // Inline note draft for the selected date (no popup)
  const selectedCheckin = byId.get(checkinId(habit.id, selectedDate))
  const savedNote = selectedCheckin?.note ?? ''
  const [noteDraft, setNoteDraft] = useState(savedNote)
  useEffect(() => setNoteDraft(savedNote), [savedNote, selectedDate, habit.id])

  const commitNote = () => {
    const latest = checkinOf(habit.id, selectedDate)
    if (noteDraft !== (latest?.note ?? '')) {
      setCheckin(habit, selectedDate, { note: noteDraft })
    }
  }

  const commitName = () => {
    const next = name.trim()
    if (!next) setName(habit.name)
    else if (next !== habit.name) updateHabit(habit, { name: next })
  }

  return (
    <>
      <div className="task-detail-title">
        <span className="habit-badge is-large" aria-hidden="true">
          <span className="habit-dot" />
        </span>
        <input
          className="task-title-input"
          aria-label="Habit name"
          maxLength={maxHabitName}
          disabled={blocked}
          value={name}
          onChange={(event) => setName(event.target.value)}
          onBlur={commitName}
          onKeyDown={(event) => {
            if (event.key === 'Enter') event.currentTarget.blur()
            if (event.key === 'Escape') setName(habit.name)
          }}
        />
      </div>
      <dl className="habit-stats">
        <div className="habit-stat-card">
          <dt>
            <CircleCheck aria-hidden="true" className="ui-icon is-success" />
            Monthly check-ins
          </dt>
          <dd className="tabular">
            {monthlyDone} <span className="kpi-unit">{monthlyDone === 1 ? 'day' : 'days'}</span>
          </dd>
        </div>
        <div className="habit-stat-card">
          <dt>
            <Target aria-hidden="true" className="ui-icon is-accent" />
            Total check-ins
          </dt>
          <dd className="tabular">
            {stats.total} <span className="kpi-unit">{stats.total === 1 ? 'day' : 'days'}</span>
          </dd>
        </div>
        <div className="habit-stat-card">
          <dt>
            <Activity aria-hidden="true" className="ui-icon is-warning" />
            Monthly rate
          </dt>
          <dd className="tabular">
            {monthlyRate}
            <span className="kpi-unit">%</span>
          </dd>
        </div>
        <div className="habit-stat-card">
          <dt>
            <Flame aria-hidden="true" className="ui-icon is-warning" />
            Streak
          </dt>
          <dd className="tabular">
            {formatStreak(stats)}
            {stats.best > 0 && (
              <span className="habit-stat-sub"> · Best {formatStreak({ current: stats.best, unit: stats.unit })}</span>
            )}
          </dd>
        </div>
      </dl>
      <div className="habit-calendar-card">
        <div className="habit-month-header">
          <button
            type="button"
            className="icon-btn icon-btn-sm"
            aria-label="Previous month"
            onClick={() => shiftMonth(-1)}
          >
            <ChevronLeft aria-hidden="true" />
          </button>
          <h3 className="task-detail-heading">{monthFormat.format(new Date(`${first}T00:00:00Z`))}</h3>
          <button
            type="button"
            className="icon-btn icon-btn-sm"
            aria-label="Next month"
            disabled={month >= current.slice(0, 7)}
            onClick={() => shiftMonth(1)}
          >
            <ChevronRight aria-hidden="true" />
          </button>
        </div>
        <div className="habit-month" role="group" aria-label="Check-ins this month">
          {[1, 2, 3, 4, 5, 6, 7].map((day) => (
            <span key={day} className="habit-month-weekday" aria-hidden="true">
              {weekdayLabel(day).slice(0, 2)}
            </span>
          ))}
          {cells.map((date) =>
            date.slice(0, 7) === month ? (
              <HabitDay
                key={date}
                habit={habit}
                date={date}
                label={String(Number(date.slice(8)))}
                checkin={byId.get(checkinId(habit.id, date))}
                due={isDue(habit, date)}
                selected={date === selectedDate}
                disabled={blocked || archived}
                onSelect={setSelectedDate}
              />
            ) : (
              <span key={date} aria-hidden="true" />
            ),
          )}
        </div>
      </div>
      <div className="habit-log-card">
        <div className="habit-log-header">
          <h3 className="task-detail-heading">
            Habit log {notes.length > 0 && <span className="count group-count">{notes.length}</span>}
          </h3>
          <span className="habit-log-date">{formatDay(selectedDate)}</span>
        </div>
        <textarea
          className="field habit-log-input"
          aria-label={`Check-in note for ${formatDay(selectedDate)}`}
          placeholder={`Add a note for ${formatDay(selectedDate)}…`}
          rows={2}
          maxLength={maxCheckinNote}
          disabled={blocked || archived || selectedDate > current}
          value={noteDraft}
          onChange={(event) => setNoteDraft(event.target.value)}
          onBlur={commitNote}
          onKeyDown={(event) => {
            if (event.key === 'Enter' && (event.metaKey || event.ctrlKey)) {
              event.preventDefault()
              commitNote()
              event.currentTarget.blur()
            }
          }}
        />
        {notes.length > 0 ? (
          <ol className="habit-notes">
            {notes.map((checkin) => (
              <li key={checkin.id}>
                <button
                  type="button"
                  className={`habit-note-item${checkin.date === selectedDate ? ' is-selected' : ''}`}
                  onClick={() => {
                    setSelectedDate(checkin.date)
                    setMonth(checkin.date.slice(0, 7))
                  }}
                >
                  <span className="habit-note-date">
                    {formatDay(checkin.date)}
                    {!checkin.done && ' · not done'}
                  </span>
                  <p className="habit-note-text">{checkin.note}</p>
                </button>
              </li>
            ))}
          </ol>
        ) : (
          <p className="task-mentions-empty">
            {mobile
              ? 'Tap a day to add a note.'
              : 'No check-in notes yet. Click any day to log a note inline.'}
          </p>
        )}
      </div>
      <div className="task-detail-section">
        <h3 className="task-detail-heading">Repeat</h3>
        <FrequencyEditor
          key={habit.id}
          value={habit.frequency}
          disabled={blocked}
          onChange={(frequency) => updateHabit(habit, { frequency })}
        />
      </div>
      <div className="task-detail-section task-props">
        <label htmlFor="habit-detail-start">Starts</label>
        <DateField
          id="habit-detail-start"
          label="Start date"
          value={habit.startDate}
          clearable={false}
          disabled={blocked}
          onChange={(startDate) => startDate && updateHabit(habit, { startDate })}
        />
        <span className="habit-prop-label">Color</span>
        <div className="notebook-colors">
          {notebookColors.map((preset) => (
            <button
              type="button"
              key={preset.id}
              className="color-swatch"
              style={{ '--swatch': `var(--notebook-${preset.id})` } as CSSProperties}
              aria-label={`Color ${preset.label}`}
              aria-pressed={habit.color.toLowerCase() === preset.light}
              disabled={blocked}
              onClick={() => updateHabit(habit, { color: preset.light })}
            />
          ))}
        </div>
      </div>
    </>
  )
}
