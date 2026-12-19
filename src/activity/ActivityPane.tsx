import { trackApp, useApp } from '../app/context'
import { Activity } from '../icons'
import ActivityBody from './ActivityBody'
import { useNoteActivity } from './useNoteActivity'

/** The Activity page: a year of notes edited, tasks completed and habits checked off. */
export default trackApp(function ActivityPane() {
  const app = useApp()
  const { days, error } = useNoteActivity(app.projects.ready)
  return (
    <section className="project-pane activity-pane" aria-label="Activity" data-pane="project">
      <div className="project-main">
        <header className="project-header is-centered">
          <div className="project-header-inner">
            <div className="project-title">
              <Activity aria-hidden="true" />
              <h1>Activity</h1>
            </div>
            <p className="project-description">Your streaks and the last 52 weeks of work.</p>
          </div>
        </header>
        <div className="task-scroll activity-scroll">
          <ActivityBody
            noteDays={days}
            error={error}
            tasks={app.projects.tasks}
            habits={app.habits.habits}
            checkins={app.habits.checkins}
          />
        </div>
      </div>
    </section>
  )
})
