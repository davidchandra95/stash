import { useState, type CSSProperties } from 'react'
import { useApp, useBlocked } from '../app/context'
import TabChips from '../components/TabChips'
import { ArrowDown, ArrowUp, Briefcase, Calendar, Plus } from '../icons'
import { notebookColorValue } from '../notebookColors'
import ProjectRing from './ProjectRing'
import ProjectsTimeline from './ProjectsTimeline'
import {
  formatRange,
  healthLabel,
  isOpenProject,
  projectStatusLabel,
  sortSummaries,
  summarize,
  today,
  type OverviewSort,
} from './model'

const columns: { key: OverviewSort; label: string; className: string }[] = [
  { key: 'name', label: 'Project', className: 'is-name' },
  { key: 'status', label: 'Status', className: 'is-status' },
  { key: 'end', label: 'Dates', className: 'is-dates' },
  { key: 'progress', label: 'Progress', className: 'is-progress' },
  { key: 'health', label: 'Health', className: 'is-health' },
  { key: 'open', label: 'Open tasks', className: 'is-open' },
]

/** Every project with its status, dates, progress and health, for tracking at a glance. */
export default function ProjectsOverview() {
  const app = useApp()
  const blocked = useBlocked()
  const [showAll, setShowAll] = useState(false)
  const [layout, setLayout] = useState<'cards' | 'table' | 'timeline'>('cards')
  const [sort, setSort] = useState<{ key: OverviewSort; descending: boolean }>({
    key: 'health',
    descending: false,
  })
  const current = today()
  const all = summarize(app.projects.projects, app.projects.tasks, current)
  const shown = showAll ? all : all.filter((row) => isOpenProject(row.project))
  const rows = sortSummaries(shown, sort.key, sort.descending)
  const attention = all.filter((row) => row.health === 'at_risk' || row.health === 'overdue')
  const activeCount = all.filter((row) => row.project.status === 'active').length
  const plannedCount = all.filter((row) => row.project.status === 'planned').length
  const totalOpen = all.reduce((sum, row) => sum + row.open, 0)
  const totalOverdue = all.reduce((sum, row) => sum + row.overdue, 0)
  const totalDone = all.reduce((sum, row) => sum + row.progress.done, 0)
  const totalCounted = all.reduce((sum, row) => sum + row.progress.total, 0)
  const completionPct = totalCounted ? Math.round((totalDone / totalCounted) * 100) : 0

  const header = (column: (typeof columns)[number]) => {
    const active = sort.key === column.key
    return (
      <th
        key={column.key}
        className={column.className}
        scope="col"
        aria-sort={active ? (sort.descending ? 'descending' : 'ascending') : undefined}
      >
        <button
          className="overview-sort"
          onClick={() =>
            setSort((old) => ({
              key: column.key,
              descending: old.key === column.key ? !old.descending : false,
            }))
          }
        >
          {column.label}
          {active &&
            (sort.descending ? (
              <ArrowUp aria-hidden="true" />
            ) : (
              <ArrowDown aria-hidden="true" />
            ))}
        </button>
      </th>
    )
  }

  return (
    <div className="projects-overview">
      <header className="project-header">
        <div className="project-title">
          <Briefcase aria-hidden="true" />
          <h1>Projects</h1>
          <div className="project-actions">
            <TabChips role="group" aria-label="Overview layout" activeKey={layout}>
              <button aria-pressed={layout === 'cards'} onClick={() => setLayout('cards')}>
                Cards
              </button>
              <button aria-pressed={layout === 'table'} onClick={() => setLayout('table')}>
                Table
              </button>
              <button aria-pressed={layout === 'timeline'} onClick={() => setLayout('timeline')}>
                Timeline
              </button>
            </TabChips>
            <TabChips role="group" aria-label="Projects shown" activeKey={showAll}>
              <button aria-pressed={!showAll} onClick={() => setShowAll(false)}>
                Active & planned
              </button>
              <button aria-pressed={showAll} onClick={() => setShowAll(true)}>
                All
              </button>
            </TabChips>
          </div>
        </div>
        <p className="project-description">
          {attention.length
            ? `${attention.length} ${attention.length === 1 ? 'project needs' : 'projects need'} attention.`
            : all.some((row) => row.health)
              ? 'Every active project is on track.'
              : 'Status, dates and progress for every project.'}
        </p>
      </header>
      <div className="task-scroll">
        {all.length > 0 && (
          <div className="overview-kpis" aria-label="Project summary">
            <div className="overview-kpi">
              <span className="overview-kpi-label">Active projects</span>
              <span className="overview-kpi-value tabular">{activeCount}</span>
              <span className="overview-kpi-sub">
                {plannedCount > 0 ? `${plannedCount} planned` : `${all.length} total`}
              </span>
            </div>
            <div className="overview-kpi">
              <span className="overview-kpi-label">Needs attention</span>
              <span
                className={`overview-kpi-value tabular${
                  attention.some((r) => r.health === 'overdue')
                    ? ' is-danger'
                    : attention.length > 0
                      ? ' is-warning'
                      : ''
                }`}
              >
                {attention.length}
              </span>
              <span className="overview-kpi-sub truncate">
                {attention.length ? attention[0].project.name : 'All on track'}
              </span>
            </div>
            <div className="overview-kpi">
              <span className="overview-kpi-label">Open tasks</span>
              <span className="overview-kpi-value tabular">{totalOpen}</span>
              <span
                className={`overview-kpi-sub${totalOverdue > 0 ? ' is-danger' : ''}`}
              >
                {totalOverdue > 0 ? `${totalOverdue} overdue` : 'None overdue'}
              </span>
            </div>
            <div className="overview-kpi">
              <span className="overview-kpi-label">Completion</span>
              <span className="overview-kpi-value tabular is-success">
                {completionPct}
                <span className="kpi-unit">%</span>
              </span>
              <span className="overview-kpi-sub tabular">
                {totalDone} of {totalCounted} tasks
              </span>
            </div>
          </div>
        )}
        {rows.length && layout === 'timeline' ? (
          <div key={`timeline-${showAll}`} className="overview-surface overview-timeline-surface panel-reveal">
            <ProjectsTimeline rows={rows} current={current} onOpen={app.openProject} />
          </div>
        ) : rows.length && layout === 'cards' ? (
          <div key={`cards-${showAll}`} className="overview-cards panel-reveal" role="list" aria-label="Projects">
            {rows.map(({ project, progress, health, open, overdue }) => {
              const color = notebookColorValue(project.color)
              const pct = Math.round((progress.ratio ?? 0) * 100)
              const range = formatRange(project.startDate, project.endDate, current)
              return (
                <article
                  key={project.id}
                  role="listitem"
                  tabIndex={0}
                  className="overview-card"
                  onClick={() => app.openProject(project.id)}
                  onKeyDown={(event) => {
                    if (event.key === 'Enter' || event.key === ' ') {
                      event.preventDefault()
                      app.openProject(project.id)
                    }
                  }}
                >
                  <div className="overview-card-head">
                    <div className="overview-card-title">
                      <ProjectRing project={project} ratio={progress.ratio} />
                      <span className="truncate">{project.name}</span>
                    </div>
                    {health ? (
                      <span className={`health-badge is-${health}`}>
                        <span className={`health-dot is-${health}`} aria-hidden="true" />
                        {healthLabel[health]}
                      </span>
                    ) : (
                      <span className={`health-badge is-${project.status}`}>
                        {projectStatusLabel(project.status)}
                      </span>
                    )}
                  </div>
                  {project.description && (
                    <p className="overview-card-desc">{project.description}</p>
                  )}
                  <div className="overview-card-footer">
                    <div className="overview-card-progress">
                      <span
                        className="progress-track"
                        aria-hidden="true"
                        style={
                          {
                            '--done': `${pct}%`,
                            '--track-color': color,
                          } as CSSProperties
                        }
                      >
                        <i />
                      </span>
                    </div>
                    <div className="overview-card-meta">
                      <span className="tabular">
                        {progress.total
                          ? `${progress.done}/${progress.total} · ${pct}%`
                          : 'No tasks'}
                        {overdue > 0 && (
                          <span className="overview-overdue"> · {overdue} late</span>
                        )}
                      </span>
                      {range ? (
                        <span className="overview-card-dates">
                          <Calendar aria-hidden="true" />
                          {range}
                        </span>
                      ) : (
                        <span className="overview-none">{open} open</span>
                      )}
                    </div>
                  </div>
                </article>
              )
            })}
          </div>
        ) : rows.length ? (
          <div key={`table-${showAll}`} className="overview-surface panel-reveal">
            <table className="overview-table">
              <thead>
                <tr>{columns.map(header)}</tr>
              </thead>
              <tbody>
                {rows.map(({ project, progress, health, open, overdue }) => (
                  <tr
                    key={project.id}
                    tabIndex={0}
                    onClick={() => app.openProject(project.id)}
                    onKeyDown={(event) => {
                      if (event.key === 'Enter') app.openProject(project.id)
                    }}
                  >
                    <th scope="row" className="is-name">
                      <span className="overview-name">
                        <ProjectRing project={project} ratio={progress.ratio} />
                        <span className="truncate">{project.name}</span>
                      </span>
                    </th>
                    <td className="is-status">
                      <span className="overview-status">
                        <span className={`status-dot is-${project.status}`} aria-hidden="true" />
                        {projectStatusLabel(project.status)}
                      </span>
                    </td>
                    <td className="is-dates">
                      {formatRange(project.startDate, project.endDate, current) || (
                        <span className="overview-none">No dates</span>
                      )}
                    </td>
                    <td className="is-progress">
                      {progress.total ? (
                        <span className="overview-progress">
                          <span
                            className="progress-track"
                            aria-hidden="true"
                            style={
                              {
                                '--done': `${(progress.ratio ?? 0) * 100}%`,
                                '--track-color': notebookColorValue(project.color),
                              } as CSSProperties
                            }
                          >
                            <i />
                          </span>
                          <span>
                            {progress.done}
                            <span className="kpi-unit">/{progress.total}</span>
                          </span>
                        </span>
                      ) : (
                        <span className="overview-none">No tasks</span>
                      )}
                    </td>
                    <td className="is-health">
                      {health ? (
                        <span className={`health-badge is-${health}`}>
                          <span className={`health-dot is-${health}`} aria-hidden="true" />
                          {healthLabel[health]}
                        </span>
                      ) : (
                        <span className="overview-none">—</span>
                      )}
                    </td>
                    <td className="is-open">
                      {open}
                      {overdue > 0 && <span className="overview-overdue"> · {overdue} late</span>}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : (
          <div className="task-empty overview-empty">
            <p>{all.length ? 'No active or planned projects.' : 'No projects yet.'}</p>
            <button
              className="btn"
              disabled={blocked}
              onClick={() => app.setProjectEditing('new')}
            >
              <Plus aria-hidden="true" />
              New project
            </button>
          </div>
        )}
      </div>
    </div>
  )
}
