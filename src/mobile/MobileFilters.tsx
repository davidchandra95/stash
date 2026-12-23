import { Copy, Pencil, Trash2 } from '../icons'
import type { TaskFilter } from '../projects/filters'

/** Actions in the menu on a saved filter's page. */
export function FilterActionsMenu({
  filter,
  disabled,
  canDuplicate,
  onEdit,
  onDuplicate,
  onDelete,
}: {
  filter?: TaskFilter
  disabled: boolean
  canDuplicate: boolean
  onEdit: (filter: TaskFilter) => void
  onDuplicate: (filter: TaskFilter) => void
  onDelete: (filter: TaskFilter) => void
}) {
  if (!filter) return <p className="mobile-sheet-note">This filter is no longer available.</p>
  return (
    <>
      <button disabled={disabled} onClick={() => onEdit(filter)}>
        <Pencil aria-hidden="true" />
        Edit filter
      </button>
      <button disabled={disabled || !canDuplicate} onClick={() => onDuplicate(filter)}>
        <Copy aria-hidden="true" />
        Duplicate filter
      </button>
      <button className="danger" disabled={disabled} onClick={() => onDelete(filter)}>
        <Trash2 aria-hidden="true" />
        Delete filter
      </button>
    </>
  )
}
