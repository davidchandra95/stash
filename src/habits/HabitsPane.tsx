import { useState, type CSSProperties } from 'react'
import { trackApp, useApp, useBlocked } from '../app/context'
import { CalendarSync, Check, ChevronDown, ChevronRight, Flame, Target } from '../icons'
import { addDays } from '../projects/schedule'
import { today } from '../projects/model'
import HabitDetail from './HabitDetail'
import { ResizableDetail } from '../projects/ResizableTaskDetail'
import { DailyProgressRing, HabitDay, formatDay, habitColor } from './HabitParts'
import {
  checkinId,
  formatFrequency,
  formatStreak,
  habitStats,
  isDue,
  liveHabits,
  weekdayLabel,
  weekdayOf,
  type Habit,
  type HabitCheckin,
} from './model'

/** The Habits page: daily completion rings, seven-day habit cards, and an inline-log inspector. */
export default trackApp(function HabitsPane() {
  const app = useApp()
  const blocked = useBlocked()
  const { habits, checkins, ready, error } = app.habits
  const [archivedOpen, setArchivedOpen] = useState(false)
  const [logDate, setLogDate] = useState<string | null>(null)
  const current = today()
  const days = Array.from({ length: 7 }, (_, i) => addDays(current, i - 6))
  const byId = new Map(checkins.map((c) => [c.id, c]))
  const live = liveHabits(habits)
  const active = live.filter((h) => h.archivedAt === null)
  const archived = live.filter((h) => h.archivedAt !== null)
  const selected = live.find((h) => h.id === app.selectedHabitId)

  const dailySummary = (date: string) => {
    const due = active.filter((h) => h.frequency.kind !== 'weekly' && isDue(h, date))
    const done = due.filter((h) => byId.get(checkinId(h.id, date))?.done).length
    return { done, total: due.length }
  }
  const todaySummary = dailySummary(current)
  const todayPct = todaySummary.total
    ? Math.round((todaySummary.done / todaySummary.total) * 100)
    : 0

  const row = (habit: Habit) => (
    <HabitRow
      key={habit.id}
      habit={habit}
      days={days}
      checkins={checkins}
      byId={byId}
      selected={habit.id === selected?.id}
      disabled={blocked}
      onSelect={() => {
        setLogDate(null)
        app.setSelectedHabitId(habit.id === selected?.id ? null : habit.id)
      }}
      onSelectDay={(date) => {
        if (habit.id === selected?.id) setLogDate(date)
      }}
    />
  )

  return (
    <section
      className={`project-pane habits-pane ${selected ? 'has-detail' : ''}`}
      aria-label="Habits"
      data-pane="project"
    >
      <div className="project-main">
        <header className="project-header is-centered">
          <div className="project-header-inner">
            <div className="project-title">
            <Target aria-hidden="true" />
            <h1>Habits</h1>
            <span className="project-header-pill">{formatDay(current)}</span>
            <div className="project-actions">
              <button
                type="button"
                className="btn btn-primary btn-sm habit-new-btn"
                disabled={blocked || !ready}
                onClick={() => app.setHabitEditing('new')}
              >
                <CalendarSync aria-hidden="true" />
                New habit
              </button>
            </div>
          </div>
          {todaySummary.total > 0 ? (
            <div className="today-progress-strip">
              <span className="tabular">
                {todaySummary.done} of {todaySummary.total} done today
              </span>
              <span
                className={`progress-track${todayPct === 100 ? ' is-complete' : ''}`}
                aria-hidden="true"
                style={{ '--done': `${todayPct}%` } as CSSProperties}
              >
                <i />
              </span>
              <span className="tabular">{todayPct}%</span>
            </div>
          ) : (
            <p className="project-description">
              Build daily routines and track your consistency over time.
            </p>
          )}
          </div>
        </header>
        <div className="task-scroll habits-scroll">
          {error && (
            <p role="alert" className="field-error">
              {error}
            </p>
          )}
          {ready && !live.length && (
            <div className="habits-empty">
              <p>Track something you want to do regularly, and note how each day went.</p>
              <button
                type="button"
                className="btn btn-primary"
                disabled={blocked}
                onClick={() => app.setHabitEditing('new')}
              >
                <CalendarSync aria-hidden="true" />
                New habit
              </button>
            </div>
          )}
          {active.length > 0 && (
            <div className="habit-board" role="region" aria-label="Active habits">
              <div className="habit-list-header">
                <span className="habit-col-label">Habit</span>
                {days.map((date) => {
                  const summary = dailySummary(date)
                  return (
                    <div
                      key={date}
                      className={`habit-day-head${date === current ? ' is-today' : ''}`}
                    >
                      <span className="habit-weekday">{weekdayLabel(weekdayOf(date))}</span>
                      <span className="habit-date">{Number(date.slice(8))}</span>
                      <DailyProgressRing done={summary.done} total={summary.total} date={date} />
                    </div>
                  )
                })}
                <span className="habit-col-label is-streak">Streak</span>
              </div>
              <div className="habit-cards" role="list">
                {active.map(row)}
              </div>
            </div>
          )}
          {archived.length > 0 && (
            <div className="habits-archived">
              <button
                type="button"
                className="task-group-header"
                aria-expanded={archivedOpen}
                onClick={() => setArchivedOpen((open) => !open)}
              >
                {archivedOpen ? <ChevronDown aria-hidden="true" /> : <ChevronRight aria-hidden="true" />}
                <span>Archived</span>
                <span className="count group-count">{archived.length}</span>
              </button>
              {archivedOpen && (
                <div className="habit-cards is-archived" role="list">
                  {archived.map(row)}
                </div>
              )}
            </div>
          )}
        </div>
      </div>
      <ResizableDetail open={!!selected} label="Resize habit details">
        {selected ? (
          <HabitDetail key={selected.id} habit={selected} selectedDate={logDate ?? undefined} />
        ) : null}
      </ResizableDetail>
    </section>
  )
})

function HabitRow({
  habit,
  days,
  checkins,
  byId,
  selected,
  disabled,
  onSelect,
  onSelectDay,
}: {
  habit: Habit
  days: string[]
  checkins: HabitCheckin[]
  byId: Map<string, HabitCheckin>
  selected: boolean
  disabled: boolean
  onSelect: () => void
  onSelectDay: (date: string) => void
}) {
  const stats = habitStats(habit, checkins)
  const weekly = habit.frequency.kind === 'weekly' ? habit.frequency.times : 0
  return (
    <div
      role="listitem"
      className={`habit-card${selected ? ' is-selected' : ''}`}
      style={habitColor(habit)}
      onClick={onSelect}
    >
      <button
        type="button"
        className="habit-name"
        aria-pressed={selected}
        onClick={(event) => {
          event.stopPropagation()
          onSelect()
        }}
      >
        <span className="habit-badge" aria-hidden="true">
          <span className="habit-dot" />
        </span>
        <span className="habit-info">
          <span className="habit-title">{habit.name}</span>
          <span className="habit-meta">
            <span className="habit-frequency-label">
              {weekly ? `${stats.thisWeek}/${weekly} this week` : formatFrequency(habit.frequency)}
            </span>
            {stats.total > 0 && (
              <span className="habit-total-meta tabular">
                <Check aria-hidden="true" />
                {stats.total} {stats.total === 1 ? 'day' : 'days'}
              </span>
            )}
          </span>
        </span>
      </button>
      {days.map((date) => (
        <div key={date} className="habit-day-cell">
          <HabitDay
            habit={habit}
            date={date}
            checkin={byId.get(checkinId(habit.id, date))}
            due={isDue(habit, date)}
            disabled={disabled || habit.archivedAt !== null}
            onSelect={onSelectDay}
          />
        </div>
      ))}
      <div className="habit-streak-cell">
        <span
          className={`habit-streak${stats.current ? ' is-active' : ''}`}
          aria-label={`Current streak: ${formatStreak(stats)}`}
        >
          <Flame aria-hidden="true" />
          {stats.current}
          {stats.unit === 'week' ? 'w' : 'd'}
        </span>
      </div>
    </div>
  )
}
