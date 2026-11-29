import { library } from '../storage/useLibrary'
import type { Notify } from './actions'
import type { TaskFilter } from './filters'

/** Adds a filter, or replaces the saved one with the same ID. */
export function saveTaskFilter(filter: TaskFilter) {
  const current = library.getSnapshot().appearance
  const exists = current.taskFilters.some((f) => f.id === filter.id)
  library.setAppearance({
    ...current,
    taskFilters: exists
      ? current.taskFilters.map((f) => (f.id === filter.id ? filter : f))
      : [...current.taskFilters, filter],
  })
}

/** Deletes a filter with an Undo notice. False when it was already gone. */
export function deleteTaskFilter(filter: TaskFilter, notify: Notify) {
  const current = library.getSnapshot().appearance
  const index = current.taskFilters.findIndex((f) => f.id === filter.id)
  if (index < 0) return false
  library.setAppearance({
    ...current,
    taskFilters: current.taskFilters.filter((f) => f.id !== filter.id),
  })
  notify({
    message: `Deleted the filter “${filter.name}”.`,
    undo: () => {
      const latest = library.getSnapshot().appearance
      if (latest.taskFilters.some((f) => f.id === filter.id)) return
      const next = [...latest.taskFilters]
      next.splice(Math.min(index, next.length), 0, filter)
      library.setAppearance({ ...latest, taskFilters: next })
    },
  })
  return true
}
