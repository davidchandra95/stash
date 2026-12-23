import { Check } from '../icons'
import { useTaskToggle } from '../projects/useTaskToggle'
import type { Task } from '../projects/model'

export default function TaskCheck({ task, disabled }: { task: Task; disabled: boolean }) {
  const { status, ticking, toggle } = useTaskToggle(task)
  const done = status === 'done'
  return (
    <button
      type="button"
      className={`task-check is-${status}${ticking ? ' is-ticking' : ''}`}
      role="checkbox"
      aria-checked={done ? true : status === 'doing' ? 'mixed' : false}
      aria-label={done ? `Reopen “${task.title}”` : `Complete “${task.title}”`}
      data-priority={task.priority}
      disabled={disabled}
      onClick={(event) => toggle(event.shiftKey)}
    >
      {done && <Check aria-hidden="true" />}
    </button>
  )
}
