import { useEffect, useMemo, useRef, useState, type KeyboardEvent } from 'react'
import TabChips from '../components/TabChips'
import { Flame } from '../icons'
import { addDays } from '../projects/schedule'
import { formatDate } from '../projects/model'
import type { Task } from '../projects/model'
import type { Habit, HabitCheckin } from '../habits/model'
import {
  activityGrid,
  activitySources,
  activityStats,
  buildActivity,
  describeDay,
  deviceToday,
  type ActivityCell,
  type ActivitySource,
  type NoteDay,
} from './model'

const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`
const rowLabels = ['Mon', '', 'Wed', '', 'Fri', '', '']

/**
 * The Activity page body, shared by desktop and Android: streaks and a 52-week grid of notes edited,
 * tasks completed and habits checked off. Hovering, tapping or arrowing onto a day reads it out below
 * the grid; the cells themselves are not tab stops.
 */
export default function ActivityBody({
  noteDays,
  error,
  tasks,
  habits,
  checkins,
}: {
  noteDays: readonly NoteDay[]
  error: string
  tasks: readonly Pick<Task, 'completedAt' | 'status' | 'deletedAt'>[]
  habits: readonly Pick<Habit, 'id' | 'deletedAt'>[]
  checkins: readonly Pick<HabitCheckin, 'habitId' | 'date' | 'done'>[]
}) {
  const [source, setSource] = useState<ActivitySource>('all')
  const [picked, setPicked] = useState<string | null>(null)
  const current = deviceToday()
  const map = useMemo(
    () => buildActivity(noteDays, tasks, habits, checkins),
    [noteDays, tasks, habits, checkins],
  )
  const grid = useMemo(() => activityGrid(map, source, current), [map, source, current])
  const stats = useMemo(() => activityStats(map, source, current), [map, source, current])
  const shown = picked ?? current
  const scroller = useRef<HTMLDivElement>(null)
  // The newest weeks are on the right; start there when the grid is wider than the pane.
  useEffect(() => {
    const el = scroller.current
    if (el) el.scrollLeft = el.scrollWidth
  }, [source])

  const move = (event: KeyboardEvent) => {
    const step = { ArrowLeft: -7, ArrowRight: 7, ArrowUp: -1, ArrowDown: 1 }[event.key]
    if (step === undefined) return
    event.preventDefault()
    const first = grid.weeks[0][0].date
    const next = addDays(shown, step)
    if (next >= first && next <= current) setPicked(next)
  }
  const pick = (target: EventTarget | null) => {
    const date = (target as HTMLElement | null)?.dataset?.date
    if (date) setPicked(date)
  }
  const cell = (day: ActivityCell) => (
    <span
      key={day.date}
      className={`activity-cell${day.date === current ? ' is-today' : ''}${day.date === picked ? ' is-picked' : ''}`}
      data-level={day.level}
      data-date={day.date}
      data-future={day.future || undefined}
      aria-hidden="true"
    />
  )
  const summary = `${plural(stats.activeDays, 'active day', 'active days')} in the last year`

  return (
    <div className="activity">
      {error && (
        <p role="alert" className="field-error">
          {error}
        </p>
      )}
      <TabChips role="group" aria-label="Activity source" activeKey={source}>
        {activitySources.map(({ id, label }) => (
          <button key={id} aria-pressed={source === id} onClick={() => setSource(id)}>
            {label}
          </button>
        ))}
      </TabChips>
      <div key={source} className="activity-view panel-reveal">
      <dl className="activity-stats">
        <div className="activity-stat">
          <dt>Current streak</dt>
          <dd className={`activity-streak${stats.current ? ' is-active' : ''}`}>
            <Flame aria-hidden="true" />
            {stats.current} <span className="kpi-unit">{stats.current === 1 ? 'day' : 'days'}</span>
          </dd>
        </div>
        <div className="activity-stat">
          <dt>Longest streak</dt>
          <dd>
            {stats.longest} <span className="kpi-unit">{stats.longest === 1 ? 'day' : 'days'}</span>
          </dd>
        </div>
        <div className="activity-stat">
          <dt>Active days</dt>
          <dd>{stats.activeDays}</dd>
        </div>
        <div className="activity-stat">
          <dt>Busiest day</dt>
          <dd>
            {stats.busiest ? (
              <>
                {formatDate(stats.busiest.date, current)}
                <span className="activity-aside"> · {stats.busiest.count}</span>
              </>
            ) : (
              <span className="activity-none">None yet</span>
            )}
          </dd>
        </div>
      </dl>
      <div className="activity-scroller" ref={scroller}>
        <div
          className="activity-map"
          role="group"
          aria-label={`Activity, ${summary}. Use the arrow keys to read each day.`}
          aria-describedby="activity-readout"
          tabIndex={0}
          onKeyDown={move}
          onBlur={() => setPicked(null)}
          onPointerOver={(event) => event.pointerType === 'mouse' && pick(event.target)}
          onPointerLeave={(event) => event.pointerType === 'mouse' && setPicked(null)}
          onClick={(event) => pick(event.target)}
        >
          <span className="activity-corner" aria-hidden="true" />
          <div className="activity-months" aria-hidden="true">
            {grid.months.map(({ week, label }) => (
              <span key={week} style={{ gridColumn: week + 1 }}>
                {label}
              </span>
            ))}
          </div>
          <div className="activity-rows" aria-hidden="true">
            {rowLabels.map((label, i) => (
              <span key={i}>{label}</span>
            ))}
          </div>
          <div className="activity-grid">{grid.weeks.map((week) => week.map(cell))}</div>
        </div>
      </div>
      <div className="activity-foot">
        <p id="activity-readout" className="activity-readout" aria-live="polite">
          <strong>{formatDate(shown, current)}</strong> · {describeDay(map, shown, source)}
        </p>
        <div className="activity-legend" aria-hidden="true">
          Less
          {[0, 1, 2, 3, 4].map((level) => (
            <span key={level} className="activity-cell" data-level={level} />
          ))}
          More
        </div>
      </div>
      <p className="activity-note">
        Notes count when their title or text changes, from this device. Tasks count when completed, habits
        when checked off.
      </p>
      </div>
    </div>
  )
}
