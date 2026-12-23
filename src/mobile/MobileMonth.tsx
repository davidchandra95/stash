import {
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
  type CSSProperties,
  type PointerEvent,
  type ReactNode,
  type RefObject,
} from 'react'
import { Repeat } from '../icons'
import { animate, motion, useAnimatedItems } from '../motion'
import { boardPlacements, type BoardPlacement, type CalendarItem } from '../projects/calendarLayout'
import { type Project, formatDate, type Task } from '../projects/model'
import { calendarDate, clockAt, dayAt } from '../projects/schedule'
import { ReminderMark } from '../projects/TaskReminders'
import { TaskRowsMotion } from '../projects/useTaskToggle'
import TaskCheck from './TaskCheck'

export type MonthDetail = {
  expanded: boolean
  onExpand: (expanded: boolean) => void
  list: RefObject<HTMLDivElement | null>
  compose: ReactNode
}

type Props = {
  days: string[]
  date: string
  today: string
  zone: string
  detail: MonthDetail
  layout: { allDay: CalendarItem[]; timed: CalendarItem[] }
  projects: Project[]
  disabled: boolean
  drop?: string[]
  onDay: (day: string) => void
  onStep: (direction: number) => void
  onOpen: (id: string, trigger: HTMLElement) => void
  onHold: (event: PointerEvent, day: string) => void
  renderItem: (
    item: CalendarItem,
    timed: boolean,
    bar: Omit<BoardPlacement, 'item'> & { days: string[] },
  ) => ReactNode
}

// Each month week has a date row and as many single-line tasks as fit. A crowded
// column reserves its last line for the count. The full list never clips titles.
const clearance = 72
const weekMax = 150
const weekPercent = 30

/** Keep each column's final line available unless that day actually overflows.
 * If a multi-day preview crosses a count, move the whole preview into the counts. */
function fitWeek(placements: BoardPlacement[], capacity: number) {
  const hidden = Array<number>(7).fill(0)
  const count = ({ from, span }: BoardPlacement) => {
    for (let index = from; index < from + span; index++) hidden[index]++
  }
  for (const bar of placements) if (bar.row >= capacity) count(bar)
  const visible = placements.filter((bar) => {
    if (bar.row >= capacity) return false
    if (bar.row < capacity - 1 || !hidden.slice(bar.from, bar.from + bar.span).some(Boolean))
      return true
    count(bar)
    return false
  })
  return { visible, hidden }
}

function timeLabel({ task, day, marker, clock }: CalendarItem, zone: string) {
  const schedule = task.schedule
  if (marker) return 'Due ' + formatDate(day) + (task.dueTime ? ', ' + task.dueTime : '')
  if (schedule?.kind === 'range') {
    const start = dayAt(schedule.start, zone)
    const end = dayAt(schedule.end, zone)
    return (
      formatDate(start) +
      ', ' +
      clockAt(schedule.start, zone) +
      ' – ' +
      (start === end ? '' : formatDate(end) + ', ') +
      clockAt(schedule.end, zone)
    )
  }
  return formatDate(day) + ', ' + (clock || 'All day')
}

function DayList({ date, layout, projects, zone, disabled, detail, onOpen }: Props) {
  const animateRows = useAnimatedItems(detail.list, '[data-motion-key]', date, motion.row)
  const entries = [
    ...layout.allDay.filter((item) => item.day === date).sort((a, b) => a.lane - b.lane),
    ...layout.timed.filter((item) => item.day === date).sort((a, b) => a.start - b.start),
  ]
  const day = calendarDate(date).toLocaleString('en-US', {
    weekday: 'long',
    month: 'long',
    day: 'numeric',
  })
  return (
    <div
      ref={detail.list}
      className="mobile-month-list"
      role="region"
      aria-label={`Tasks for ${day}`}
    >
      <TaskRowsMotion.Provider value={animateRows}>
        {!entries.length && <p>No tasks for {formatDate(date)}</p>}
        {entries.map((item) => {
          const task = item.task
          const project = projects.find((project) => project.id === task.projectId)
          const projectName = project?.name || 'Inbox'
          const label = timeLabel(item, zone)
          return (
            <div
              key={task.id}
              className="mobile-task-row mobile-month-row"
              data-motion-key={task.id}
            >
              <TaskCheck task={task} disabled={disabled} />
              <button
                className="mobile-task-label mobile-month-open"
                disabled={disabled}
                aria-label={`Open ${task.title}, ${label}, ${projectName}`}
                onClick={(event) => onOpen(task.id, event.currentTarget)}
              >
                <span className="mobile-row-copy">
                  <strong className={`mobile-row-title is-${task.status}`}>{task.title}</strong>
                  {task.description && (
                    <span className="mobile-row-description">{task.description}</span>
                  )}
                  <span className="mobile-row-meta">
                    {projectName} · <time dateTime={date}>{label}</time>
                    {task.repeat && <Repeat aria-label="Repeats" />}
                    <ReminderMark task={task} />
                  </span>
                </span>
              </button>
            </div>
          )
        })}
      </TaskRowsMotion.Provider>
    </div>
  )
}

export default function MobileMonth(props: Props) {
  const { days, date, today, layout, detail, onDay, onHold, renderItem, drop } = props
  const { expanded } = detail
  const panel = useRef<HTMLDivElement>(null)
  const swipe = useRef<{ x: number; y: number; time: number; moved: boolean } | null>(null)
  const [{ height, textHeight, column }, setSize] = useState({
    height: 0,
    textHeight: 15,
    column: 0,
  })
  useLayoutEffect(() => {
    const element = panel.current!
    // Android scales line boxes separately from CSS grid tracks. The weekday labels
    // share the preview line height and resize even when the viewport stays put.
    const label = element.querySelector<HTMLElement>('.calendar-board-weekdays span')!
    const measure = () =>
      setSize({
        height: element.clientHeight,
        textHeight: Math.max(15, label.offsetHeight),
        column: label.clientWidth,
      })
    measure()
    if (typeof ResizeObserver === 'undefined') return
    const resize = new ResizeObserver(measure)
    resize.observe(element)
    resize.observe(label)
    return () => resize.disconnect()
  }, [])
  const weeks = useMemo(
    () =>
      Array.from({ length: days.length / 7 }, (_, index) => {
        const week = days.slice(index * 7, index * 7 + 7)
        const fits = (item: CalendarItem) => week.includes(item.day)
        return {
          week,
          ...boardPlacements(layout.allDay.filter(fits), layout.timed.filter(fits), week),
        }
      }),
    [days, layout],
  )
  const lineHeight = textHeight + 2
  const dayHeight = Math.max(34, Math.ceil(textHeight * 1.4) + 4)
  const weekdayHeight = Math.max(26, textHeight + 4)
  const rowHeight = expanded
    ? Math.max(dayHeight + lineHeight, Math.min(weekMax, Math.floor((height * weekPercent) / 100)))
    : Math.max(
        dayHeight + lineHeight * 2,
        Math.floor((height - weekdayHeight - clearance) / weeks.length),
      )
  const capacity = Math.max(1, Math.floor((rowHeight - dayHeight) / lineHeight))

  // Keep the selected week in place visually as it moves to the top and back.
  const previous = useRef<{ expanded: boolean; offsets: Map<string, number> }>({
    expanded,
    offsets: new Map(),
  })
  useLayoutEffect(() => {
    const rows = [...panel.current!.querySelectorAll<HTMLElement>('.calendar-board-week')]
    const before = previous.current
    const offsets = new Map(rows.map((row) => [row.dataset.week!, row.offsetTop]))
    previous.current = { expanded, offsets }
    if (before.expanded === expanded) return
    const animations = rows.map((row) => {
      const top = before.offsets.get(row.dataset.week!)
      if (top === undefined) return animate(row, [{ opacity: 0 }, { opacity: 1 }], motion.panel)
      return animate(
        row,
        [{ translate: `0 ${top - row.offsetTop}px` }, { translate: '0 0' }],
        motion.panel,
      )
    })
    return () => animations.forEach((animation) => animation?.cancel())
  }, [expanded, days, rowHeight])

  return (
    <div
      className="mobile-month"
      ref={panel}
      data-expanded={expanded}
      onTouchStart={(event) => {
        const point = event.touches[0]
        swipe.current =
          event.touches.length === 1 &&
          !(event.target as Element).closest('.mobile-month-list,.calendar-resize')
            ? { x: point.clientX, y: point.clientY, time: event.timeStamp, moved: false }
            : null
      }}
      onTouchMove={(event) => {
        const start = swipe.current
        if (!start || start.moved) return
        const point = event.touches[0]
        // A long hold belongs to task drag and range creation.
        if (event.timeStamp - start.time >= 350 || Math.abs(point.clientY - start.y) > 20) {
          swipe.current = null
        } else if (Math.abs(point.clientX - start.x) > 10) start.moved = true
      }}
      onTouchEnd={(event) => {
        const start = swipe.current
        swipe.current = null
        if (!start?.moved) return
        const point = event.changedTouches[0]
        const dx = point.clientX - start.x
        if (Math.abs(dx) > Math.max(48, Math.abs(point.clientY - start.y) * 1.5))
          props.onStep(dx < 0 ? 1 : -1)
      }}
      onTouchCancel={() => {
        swipe.current = null
      }}
      style={
        {
          '--month-clearance': clearance + 'px',
          '--month-day-size': dayHeight - 4 + 'px',
          // Reserve the exact week height on the first layout. A temporarily taller list
          // would clamp its saved scroll position when coming back from a task.
          '--month-week-height': expanded
            ? `clamp(${dayHeight + lineHeight}px, ${weekPercent}%, ${weekMax}px)`
            : rowHeight + 'px',
          '--month-header-height': weekdayHeight + 'px',
        } as CSSProperties
      }
    >
      <div className="calendar-board-weekdays">
        {days.slice(0, 7).map((day, index) => (
          <span key={index}>{calendarDate(day).toLocaleString('en-US', { weekday: 'short' })}</span>
        ))}
      </div>
      {weeks.map(({ week, placements }) => {
        const { visible, hidden } = fitWeek(placements, capacity)
        return (
          <div
            key={week[0]}
            className="calendar-board-week"
            data-week={week[0]}
            style={{ gridTemplateRows: `${dayHeight}px repeat(${capacity}, ${lineHeight}px) 1fr` }}
          >
            {week.map((day, index) => {
              const selected = expanded && day === date
              const target = drop && day >= drop[0] && day <= drop.at(-1)!
              return (
                <div
                  key={day}
                  className={[
                    'calendar-all-day-cell calendar-board-cell',
                    day === today && 'is-today',
                    !expanded && day.slice(0, 7) !== date.slice(0, 7) && 'is-outside',
                    selected && 'is-picked',
                    target && 'is-drop-target',
                  ]
                    .filter(Boolean)
                    .join(' ')}
                  data-calendar-day={day}
                  style={{ gridColumn: index + 1 }}
                >
                  <button
                    type="button"
                    className="calendar-board-day"
                    aria-label={`Show ${day}`}
                    aria-description={hidden[index] ? `${hidden[index]} more tasks` : undefined}
                    aria-current={day === today ? 'date' : undefined}
                    aria-expanded={selected}
                    onPointerDown={(event) => {
                      if (event.pointerType === 'touch') onHold(event, day)
                    }}
                    onClick={() => onDay(day)}
                  >
                    <span>{Number(day.slice(-2))}</span>
                    {hidden[index] > 0 && (
                      <small style={{ top: dayHeight + (capacity - 1) * lineHeight }}>
                        +{hidden[index]}
                        {column >= textHeight * 2.8 ? ' more' : ''}
                      </small>
                    )}
                  </button>
                </div>
              )
            })}
            {visible.map(({ item, ...bar }) =>
              renderItem(item, false, { ...bar, row: bar.row + 2, days: week }),
            )}
          </div>
        )
      })}
      {expanded && <DayList key={date} {...props} />}
    </div>
  )
}
