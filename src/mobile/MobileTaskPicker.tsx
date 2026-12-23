import type { Appearance } from '../model'
import type { Task } from '../projects/model'
import MobileSheet from './MobileSheet'
import { AddTaskSheet } from './MobileProjects'

/** In a note, a single confirmed task replaces the slash command at the saved selection. */
export default function MobileTaskPicker({
  appearance,
  onAppearance,
  onCreated,
  close,
}: {
  appearance: Appearance
  onAppearance: (appearance: Appearance) => void
  onCreated: (task: Task) => void
  close: () => void
}) {
  return (
    <MobileSheet title="Add task" close={close}>
      <AddTaskSheet
        defaults={{ projectId: null }}
        disabled={false}
        appearance={appearance}
        onAppearance={onAppearance}
        onCreated={onCreated}
      />
    </MobileSheet>
  )
}
