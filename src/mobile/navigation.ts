import type { View } from '../model'
import type { PdfNavigation } from '../pdf/model'
import type { TaskGroup, TaskListView } from '../projects/model'
/** A smart list, a task tag's page, or a saved filter (`filter:<id>`). */
export type TaskDateView = TaskListView | `filter:${string}`
export type SettingsCategory =
  | 'appearance'
  | 'typography'
  | 'editor'
  | 'defaults'
  | 'notifications'
  | 'sync'
export type MobileRoute =
  | { kind: 'list'; view: View; query: string; scroll: number; sortTitle: boolean }
  | { kind: 'note'; id: string; focusTitle?: boolean; scroll: number }
  | { kind: 'settings'; category?: SettingsCategory }
  | { kind: 'calendar'; monthDetail?: boolean; scroll: number }
  | { kind: 'reminders' }
  | { kind: 'habits'; scroll: number }
  | { kind: 'activity' }
  | { kind: 'habit'; id: string; scroll: number }
  | { kind: 'projects'; scroll: number }
  /** `id` is a project ID, or 'inbox'. */
  | { kind: 'project'; id: string; scroll: number; collapsed: TaskGroup[] }
  | { kind: 'task'; id: string; scroll: number }
  /** Tasks from every project, by due date. */
  | { kind: 'tasks'; view: TaskDateView; scroll: number }
  | { kind: 'pdf'; id: string; target?: PdfNavigation }
export type MobileTab = 'notes' | 'tasks' | 'calendar' | 'habits'
/** Each bottom tab keeps its own stack, so switching tabs doesn't lose a place. */
export type MobileNavigation = { tab: MobileTab; stacks: Record<MobileTab, MobileRoute[]> }
export const currentRoutes = (state: MobileNavigation) => state.stacks[state.tab]
/** Done starts collapsed, as on desktop. */
export const projectRoute = (id: string): MobileRoute => ({
  kind: 'project',
  id,
  scroll: 0,
  collapsed: ['done'],
})
const listRoute = (view: View): MobileRoute => ({
  kind: 'list',
  view,
  query: '',
  scroll: 0,
  sortTitle: false,
})
/** The page each tab starts on. */
const firstPage: Record<MobileTab, () => MobileRoute> = {
  notes: () => listRoute('all'),
  tasks: () => ({ kind: 'tasks', view: 'today', scroll: 0 }),
  calendar: () => ({ kind: 'calendar', scroll: 0 }),
  habits: () => ({ kind: 'habits', scroll: 0 }),
}
export const initialNavigation = (): MobileNavigation => ({
  tab: 'notes',
  stacks: {
    notes: [firstPage.notes()],
    tasks: [firstPage.tasks()],
    calendar: [firstPage.calendar()],
    habits: [firstPage.habits()],
  },
})
export type NavigationAction =
  /** On top of the current tab, so Back returns here; `tab` opens it in another one instead. */
  | { type: 'push'; route: MobileRoute; tab?: MobileTab }
  | { type: 'back' }
  | { type: 'replace'; route: MobileRoute }
  /** Another tab opens where it was left. The current one returns to its list, then its first page. */
  | { type: 'tab'; tab: MobileTab }
  /** A notes view, notebook or tag as the Notes tab's list. */
  | { type: 'library'; view: View }
  /** A smart list, tag, filter or the Inbox as the Tasks tab's list. */
  | { type: 'tasks'; view: TaskDateView | 'inbox' }
  /** A project, or the project list, over the Tasks tab's list. */
  | { type: 'projects'; project?: string }
export function mobileNavigation(
  state: MobileNavigation,
  action: NavigationAction,
): MobileNavigation {
  const routes = currentRoutes(state)
  const show = (tab: MobileTab, stack: MobileRoute[]): MobileNavigation => ({
    tab,
    stacks: { ...state.stacks, [tab]: stack },
  })
  switch (action.type) {
    case 'push': {
      const tab = action.tab ?? state.tab
      const stack = state.stacks[tab]
      const top = stack.at(-1)!
      // A reminder for the task already on top shouldn't stack a second copy.
      if (action.tab && top.kind === 'task' && action.route.kind === 'task' && top.id === action.route.id)
        return { ...state, tab }
      return show(tab, [...stack, action.route])
    }
    case 'back':
      if (routes.length > 1) return show(state.tab, routes.slice(0, -1))
      return state.tab === 'notes' ? state : { ...state, tab: 'notes' }
    case 'replace':
      return show(state.tab, [...routes.slice(0, -1), action.route])
    case 'tab':
      if (action.tab !== state.tab) return { ...state, tab: action.tab }
      return show(state.tab, [routes.length > 1 ? routes[0] : firstPage[state.tab]()])
    case 'library':
      return show('notes', [listRoute(action.view)])
    case 'tasks':
      return show('tasks', [
        action.view === 'inbox'
          ? projectRoute('inbox')
          : { kind: 'tasks', view: action.view, scroll: 0 },
      ])
    case 'projects':
      return show('tasks', [
        state.stacks.tasks[0],
        action.project ? projectRoute(action.project) : { kind: 'projects', scroll: 0 },
      ])
  }
}
