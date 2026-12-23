import type { ReactNode, Ref } from 'react'
import MobileCollection from './MobileCollection'
import { addDays } from '../projects/schedule'
import { formatDate, today } from '../projects/model'
import { Archive, ArchiveRestore, Trash2 } from '../icons'
import { deleteHabit, setHabitArchived } from '../habits/actions'
import { HabitBody } from '../habits/HabitDetail'
import { HabitDay, formatDay, habitColor } from '../habits/HabitParts'
import {
  checkinId,
  formatFrequency,
  habitStats,
  isDue,
  liveHabits,
  weekdayLabel,
  weekdayOf,
  type Habit,
  type HabitCheckin,
  type HabitStats,
} from '../habits/model'

type Notify = (notice: { message: string; undo?: () => void }) => void

const progress = (habit: Habit, stats: HabitStats) =>
  habit.frequency.kind === 'weekly'
    ? `${stats.thisWeek} of ${habit.frequency.times} this week`
    : stats.current
      ? `${stats.current}-day streak`
      : 'No streak'

/** Android's Habits page: one grid of the last seven days, any of them checked off by tapping. */
export function MobileHabitList({
  habits,
  checkins,
  disabled,
  scrollRef,
  compose,
  onOpen,
}: {
  habits: Habit[]
  checkins: HabitCheckin[]
  disabled: boolean
  scrollRef: Ref<HTMLDivElement>
  compose: ReactNode
  onOpen: (id: string) => void
}) {
  const current = today()
  const days = Array.from({ length: 7 }, (_, i) => addDays(current, i - 6))
  const byId = new Map(checkins.map((c) => [c.id, c]))
  const live = liveHabits(habits)
  const active = live.filter((h) => h.archivedAt === null)
  const archived = live.filter((h) => h.archivedAt !== null)
  const row = (habit: Habit) => (
    <li key={habit.id} className="mobile-habit" style={habitColor(habit)}>
      <button
        className="mobile-habit-name"
        aria-description={formatFrequency(habit.frequency)}
        onClick={() => onOpen(habit.id)}
      >
        <span className="mobile-habit-title">{habit.name}</span>
        <span className="mobile-habit-meta">
          {progress(habit, habitStats(habit, checkins, current))}
        </span>
      </button>
      {days.map((date) => (
        <HabitDay
          key={date}
          habit={habit}
          date={date}
          checkin={byId.get(checkinId(habit.id, date))}
          due={isDue(habit, date)}
          disabled={disabled || habit.archivedAt !== null}
        />
      ))}
    </li>
  )
  return (
    <MobileCollection
      className="mobile-project-scroll mobile-habits"
      scrollRef={scrollRef}
      compose={compose}
      empty={!live.length && {
        kind: 'habits',
        title: 'Start a habit',
        help: 'Pick something to practice and check in each day you do it.',
      }}
    >
      {active.length > 0 && (
        <div className="mobile-habit-week">
          <div className="mobile-habit mobile-habit-head">
            <span />
            {days.map((date) => (
              <span
                key={date}
                className={date === current ? 'is-today' : undefined}
                aria-label={formatDay(date)}
                role="img"
              >
                {date === current ? 'Today' : weekdayLabel(weekdayOf(date)).slice(0, 1)}
                <b>{Number(date.slice(-2))}</b>
              </span>
            ))}
          </div>
          <ul className="mobile-habit-list">{active.map(row)}</ul>
        </div>
      )}
      {archived.length > 0 && (
        <>
          <h3 className="mobile-task-heading">Archived</h3>
          <ul className="mobile-habit-list is-archived">{archived.map(row)}</ul>
        </>
      )}
    </MobileCollection>
  )
}

/** Android's habit page: the shared habit body with Archive and Delete below. */
export function MobileHabitPage({
  habit,
  checkins,
  disabled,
  notify,
  onDeleted,
}: {
  habit: Habit
  checkins: HabitCheckin[]
  disabled: boolean
  notify: Notify
  onDeleted: () => void
}) {
  const archived = habit.archivedAt !== null
  return (
    <div className="mobile-project-scroll mobile-task-page mobile-habit-page" style={habitColor(habit)}>
      <HabitBody mobile habit={habit} checkins={checkins} disabled={disabled} />
      <div className="mobile-habit-actions">
        <button className="btn" disabled={disabled} onClick={() => setHabitArchived(habit, !archived)}>
          {archived ? <ArchiveRestore aria-hidden="true" /> : <Archive aria-hidden="true" />}
          {archived ? 'Restore habit' : 'Archive habit'}
        </button>
        <button
          className="btn btn-danger"
          disabled={disabled}
          onClick={() => {
            deleteHabit(habit, notify)
            onDeleted()
          }}
        >
          <Trash2 aria-hidden="true" />
          Delete habit
        </button>
      </div>
      <p className="mobile-detail-footer">
        Started {formatDate(habit.startDate)}
        {archived && ' · Archived'}
      </p>
    </div>
  )
}
