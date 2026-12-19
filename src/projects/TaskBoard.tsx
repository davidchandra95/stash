import { effectiveDueDate } from './schedule'
import { ReminderMark } from './TaskReminders'
import { useEffect, useRef, useState, type CSSProperties } from 'react'
import { useApp } from '../app/context'
import { holdDragCursor } from '../dragCursor'
import { Calendar } from '../icons'
import { createTaskDragGhost, scrollContainerAtEdge, type TaskDragGhost } from './taskDrag'
import { PriorityBars, TaskCheckbox, TaskMenu } from './ProjectPane'
import { RepeatMark } from './RepeatEditor'
import { SubtaskMark } from './TaskChecklist'
import { TaskTagChips } from './TaskTags'
import { checklistProgress } from './checklist'
import { deleteTask, toggleTask, toggleTaskDoing, updateTask } from './actions'
import {
  boardColumns,
  dueState,
  formatTaskTiming,
  groupOf,
  sortBetween,
  type Task,
  type TaskGroup,
} from './model'

type Drag = { id: string; startX: number; startY: number; active: boolean }
type Target = { column: TaskGroup; index: number }

/** Columns by status. Dragging a card moves it within or between columns. */
export default function TaskBoard({ tasks, disabled }: { tasks: Task[]; disabled: boolean }) {
  const app = useApp()
  const [drag, setDrag] = useState<Drag | null>(null)
  const [target, setTarget] = useState<Target | null>(null)
  const boardRef = useRef<HTMLDivElement>(null)
  const dragSourceRef = useRef<HTMLElement | null>(null)
  const suppressClick = useRef(false)
  const column = (id: TaskGroup) => tasks.filter((t) => groupOf(t) === id)

  useEffect(() => {
    if (!drag) return
    let ghost: TaskDragGhost | null = null
    let releaseCursor: (() => void) | null = null
    let active = drag.active
    let currentTarget: Target | null = null
    let cancelled = false

    const cleanup = () => {
      ghost?.remove()
      ghost = null
      releaseCursor?.()
      releaseCursor = null
    }

    const move = (event: PointerEvent) => {
      if (!active) {
        if (Math.hypot(event.clientX - drag.startX, event.clientY - drag.startY) < 6) return
        active = true
        releaseCursor = holdDragCursor()
        if (dragSourceRef.current) {
          ghost = createTaskDragGhost(dragSourceRef.current, event.clientX, event.clientY, 'card')
        }
        setDrag((old) => old && { ...old, active: true })
      }
      ghost?.move(event.clientX, event.clientY)
      const scroller = boardRef.current?.closest<HTMLElement>('.board-scroll') ?? null
      scrollContainerAtEdge(scroller, event.clientX, event.clientY, 'both')

      const columns = [...(boardRef.current?.querySelectorAll<HTMLElement>('[data-column]') ?? [])]
      const over =
        columns.find((el) => {
          const rect = el.getBoundingClientRect()
          return event.clientX >= rect.left && event.clientX <= rect.right
        }) ?? null
      if (!over) {
        currentTarget = null
        setTarget(null)
        return
      }
      const cards = [...over.querySelectorAll<HTMLElement>('[data-task-id]')].filter(
        (card) => card.dataset.taskId !== drag.id,
      )
      const index = cards.filter((card) => {
        const rect = card.getBoundingClientRect()
        return event.clientY > rect.top + rect.height / 2
      }).length
      const nextTarget: Target = { column: over.dataset.column as TaskGroup, index }
      if (
        currentTarget?.column !== nextTarget.column ||
        currentTarget?.index !== nextTarget.index
      ) {
        currentTarget = nextTarget
        setTarget(nextTarget)
      }
    }

    const onKey = (event: globalThis.KeyboardEvent) => {
      if (event.key !== 'Escape') return
      event.preventDefault()
      cancelled = true
      cleanup()
      setDrag(null)
      setTarget(null)
    }

    const up = () => {
      cleanup()
      const task = tasks.find((t) => t.id === drag.id)
      if (active && !cancelled && currentTarget && task) {
        suppressClick.current = true
        const siblings = column(currentTarget.column).filter((t) => t.id !== task.id)
        const status =
          currentTarget.column === groupOf(task)
            ? task.status
            : boardColumns.find((c) => c.id === currentTarget!.column)!.status
        updateTask(task, {
          status,
          sort: sortBetween(siblings[currentTarget.index - 1]?.sort, siblings[currentTarget.index]?.sort),
        })
      }
      setDrag(null)
      setTarget(null)
    }

    window.addEventListener('pointermove', move)
    window.addEventListener('pointerup', up)
    window.addEventListener('pointercancel', up)
    window.addEventListener('keydown', onKey, true)
    return () => {
      cleanup()
      window.removeEventListener('pointermove', move)
      window.removeEventListener('pointerup', up)
      window.removeEventListener('pointercancel', up)
      window.removeEventListener('keydown', onKey, true)
    }
  }, [drag?.id])

  return (
    <div className="task-board" ref={boardRef}>
      {boardColumns.map(({ id, label }) => {
        const cards = column(id)
        const others = cards.filter((t) => t.id !== drag?.id)
        const dropAt = drag?.active && target?.column === id ? target.index : -1
        return (
          <section
            key={id}
            className={`board-column ${dropAt >= 0 ? 'is-target' : ''}`}
            data-column={id}
            aria-label={label}
          >
            <h2 className="board-column-header">
              <span className={`board-column-dot is-${id}`} aria-hidden="true" />
              <span>{label}</span>
              <span className="count group-count">{cards.length}</span>
            </h2>
            <div className="board-cards" role="list">
              {cards.map((task) => {
                const due = dueState(task)
                const before = dropAt >= 0 && others.indexOf(task) === dropAt
                const sub = checklistProgress(task)
                const hasMeta =
                  effectiveDueDate(task) ||
                  task.schedule ||
                  task.repeat ||
                  task.priority > 0 ||
                  (task.tags?.length ?? 0) > 0
                return (
                  <TaskMenu key={task.id} task={task} disabled={disabled}>
                    <div
                      role="listitem"
                      tabIndex={0}
                      data-task-id={task.id}
                      className={[
                        'board-card',
                        app.selectedTaskId === task.id && 'is-selected',
                        drag?.active && drag.id === task.id && 'is-dragging',
                        before && 'drop-before',
                      ]
                        .filter(Boolean)
                        .join(' ')}
                      onClick={() => {
                        if (suppressClick.current) {
                          suppressClick.current = false
                          return
                        }
                        app.setSelectedTaskId(task.id)
                      }}
                      onPointerDown={(event) => {
                        if (event.button !== 0 || disabled) return
                        dragSourceRef.current = event.currentTarget
                        setDrag({
                          id: task.id,
                          startX: event.clientX,
                          startY: event.clientY,
                          active: false,
                        })
                      }}
                      onKeyDown={(event) => {
                        if (event.key === ' ') {
                          event.preventDefault()
                          if (event.shiftKey) toggleTaskDoing(task)
                          else toggleTask(task)
                        } else if (event.key === 'Enter') app.setSelectedTaskId(task.id)
                        else if (event.key === 'Escape') app.setSelectedTaskId(null)
                        else if (event.key === 'Backspace' || event.key === 'Delete') {
                          event.preventDefault()
                          if (app.selectedTaskId === task.id) app.setSelectedTaskId(null)
                          deleteTask(task, app.setProjectNotice)
                        }
                      }}
                    >
                      <div className="board-card-title">
                        <TaskCheckbox task={task} disabled={disabled} />
                        <span
                          className={`task-title ${task.status === 'cancelled' ? 'is-cancelled' : ''}`}
                        >
                          {task.title}
                        </span>
                      </div>
                      {sub.total > 0 && (
                        <div
                          className="board-card-progress"
                          aria-label={`${sub.done} of ${sub.total} subtasks done`}
                        >
                          <span
                            className={`progress-track${sub.done === sub.total ? ' is-complete' : ''}`}
                            aria-hidden="true"
                            style={{ '--done': `${(sub.done / sub.total) * 100}%` } as CSSProperties}
                          >
                            <i />
                          </span>
                          <span className="count tabular">
                            {sub.done}/{sub.total}
                          </span>
                        </div>
                      )}
                      {hasMeta && (
                        <div className="task-meta board-card-meta">
                          {(effectiveDueDate(task) || task.schedule) && (
                            <span className={`task-due is-${due}`}>
                              <Calendar aria-hidden="true" />
                              {formatTaskTiming(task)}
                              <ReminderMark task={task} />
                            </span>
                          )}
                          {task.repeat && <RepeatMark repeat={task.repeat} />}
                          {sub.total === 0 && <SubtaskMark task={task} />}
                          {task.priority > 0 && <PriorityBars priority={task.priority} />}
                          <TaskTagChips task={task} />
                        </div>
                      )}
                    </div>
                  </TaskMenu>
                )
              })}
              {dropAt >= 0 && dropAt === others.length && <div className="drop-end" />}
              {!cards.length && dropAt < 0 && <p className="board-empty">No tasks</p>}
            </div>
          </section>
        )
      })}
    </div>
  )
}
