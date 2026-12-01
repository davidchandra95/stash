import ActivityBody from '../activity/ActivityBody'
import { useNoteActivity } from '../activity/useNoteActivity'
import type { Task } from '../projects/model'
import type { Habit, HabitCheckin } from '../habits/model'

/** Android's Activity page: the shared streaks and 52-week grid, scrolling under the app bar. */
export default function MobileActivity({
  ready,
  tasks,
  habits,
  checkins,
}: {
  ready: boolean
  tasks: Task[]
  habits: Habit[]
  checkins: HabitCheckin[]
}) {
  const { days, error } = useNoteActivity(ready)
  return (
    <div className="mobile-project-scroll mobile-activity">
      <ActivityBody noteDays={days} error={error} tasks={tasks} habits={habits} checkins={checkins} />
    </div>
  )
}
