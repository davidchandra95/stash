import { useEffect, useState, useSyncExternalStore, type ReactNode } from 'react'
import * as Dropdown from '@radix-ui/react-dropdown-menu'
import { colorModeIcons, colorModes } from '../appearance'
import AppTooltip from '../components/AppTooltip'
import {
  Bell,
  ChevronLeft,
  ChevronRight,
  CircleAlert,
  CircleCheck,
  Cloud,
  CloudOff,
  NotebookPen,
  RefreshCw,
  Search,
  Settings,
  SquareCheckBig,
  Trash2,
  UserRound,
} from '../icons'
import type { ColorMode } from '../model'
import { today, todayGroups } from '../projects/model'
import RecentReminders, { useRecentReminders } from '../projects/RecentReminders'
import { displayZone, subscribeDisplayZone } from '../projects/schedule'
import { libraryProjection } from '../storage/librarySelectors'
import { library as libraryStore, useLibrarySelector } from '../storage/useLibrary'
import { trackApp, useApp, useBlocked } from './context'
import RadioItems from './RadioItems'
import type { Domain } from './useAppController'
import { NoteListToggle, SidebarToggle } from './WindowControls'

const domains: {
  id: Domain
  label: string
  renderIcon: (active: boolean) => ReactNode
  shortcut: string
}[] = [
  {
    id: 'notes',
    label: 'Notes',
    renderIcon: (active) => <NotebookPen aria-hidden="true" filled={active} />,
    shortcut: 'show-notes',
  },
  {
    id: 'projects',
    label: 'Projects',
    renderIcon: (active) => <SquareCheckBig aria-hidden="true" filled={active} />,
    shortcut: 'show-projects',
  },
]

function DomainSwitcher() {
  useSyncExternalStore(subscribeDisplayZone, displayZone)
  const app = useApp()
  const blocked = useBlocked()
  const overdue =
    todayGroups(app.projects.tasks, today()).find((g) => g.id === 'overdue')?.tasks.length ?? 0
  const select = (id: Domain) => {
    if (id === app.domain) return app.toggleSidebar()
    app.switchDomain(id)
    if (!app.sidebar) app.toggleSidebar()
  }
  return (
    <nav className="app-bar-domains" aria-label="Area">
      {domains.map((d) => {
        const active = d.id === app.domain
        return (
          <AppTooltip
            key={d.id}
            instant
            label={d.label}
            shortcut={app.shortcutFor(d.shortcut)}
          >
            <button
              className="icon-btn app-domain-btn"
              aria-label={d.label}
              aria-pressed={active}
              disabled={blocked || (d.id === 'projects' && !app.projects.ready)}
              onClick={() => select(d.id)}
            >
              {d.renderIcon(active)}
              {d.id === 'projects' && overdue > 0 && (
                <span className="app-domain-badge" role="img" aria-label={`${overdue} overdue tasks`}>
                  {overdue}
                </span>
              )}
            </button>
          </AppTooltip>
        )
      })}
    </nav>
  )
}

function useNow(interval: number) {
  const [now, setNow] = useState(Date.now)
  useEffect(() => {
    const timer = window.setInterval(() => setNow(Date.now()), interval)
    return () => window.clearInterval(timer)
  }, [interval])
  return now
}

const relative = new Intl.RelativeTimeFormat('en', { numeric: 'auto' })
function since(timestamp: number, now: number) {
  const minutes = Math.round((timestamp - now) / 60_000)
  if (minutes > -1) return 'just now'
  if (minutes > -60) return relative.format(minutes, 'minute')
  const hours = Math.round(minutes / 60)
  if (hours > -24) return relative.format(hours, 'hour')
  return relative.format(Math.round(hours / 24), 'day')
}

function AppearanceMenu() {
  const app = useApp()
  const blocked = useBlocked()
  const { appearance } = app
  const Icon = colorModeIcons[appearance.colorMode]
  return (
    <Dropdown.Root>
      <AppTooltip instant label="Appearance" disabled={blocked}>
        <Dropdown.Trigger asChild>
          <button className="icon-btn" aria-label="Appearance" disabled={blocked}>
            <Icon aria-hidden="true" />
          </button>
        </Dropdown.Trigger>
      </AppTooltip>
      <Dropdown.Portal>
        <Dropdown.Content className="menu" align="end" sideOffset={4} collisionPadding={8}>
          <RadioItems<ColorMode>
            label="Appearance"
            labels={colorModes}
            value={appearance.colorMode}
            onChange={(colorMode) => app.setAppearance({ ...appearance, colorMode })}
          />
        </Dropdown.Content>
      </Dropdown.Portal>
    </Dropdown.Root>
  )
}

function AccountMenu() {
  const app = useApp()
  const blocked = useBlocked()
  const [open, setOpen] = useState(false)
  const now = useNow(30_000)
  const { library } = app
  const { syncError, syncProgress } = useLibrarySelector(
    (state) => ({ syncError: state.syncError, syncProgress: state.syncProgress }),
    (a, b) => a.syncError === b.syncError && a.syncProgress === b.syncProgress,
  )
  const status = library.syncStatus
  const { unread } = useRecentReminders()
  const trashCount = libraryProjection.count(libraryStore.getSnapshot(), 'trash')

  let SyncIcon = CloudOff
  let syncSummary = 'Sync is off'
  let syncDetail = 'Off'
  let syncTone = ''
  if (library.preview) {
    SyncIcon = Cloud
    syncSummary = 'Browser preview'
    syncDetail = 'Preview'
  } else if (library.syncing) {
    SyncIcon = RefreshCw
    syncSummary = syncProgress || 'Syncing…'
    syncDetail = 'Syncing…'
  } else if (syncError) {
    SyncIcon = CircleAlert
    syncSummary = 'Couldn’t sync'
    syncDetail = 'Retry'
    syncTone = 'is-error'
  } else if (status?.configured) {
    SyncIcon = CircleCheck
    syncTone = 'is-ok'
    syncSummary = status.pending
      ? `${status.pending.toLocaleString('en-US')} changes to sync`
      : status.lastSuccess
        ? `Synced ${since(status.lastSuccess, now)}`
        : 'Not synced yet'
    syncDetail = status.pending
      ? `${status.pending.toLocaleString('en-US')} pending`
      : status.lastSuccess
        ? since(status.lastSuccess, now)
        : 'Ready'
  }

  const hasAlert = Boolean(syncError)
  const hasNotice = unread > 0 || hasAlert

  return (
    <Dropdown.Root open={open} onOpenChange={setOpen}>
      <AppTooltip instant label="Account & workspace" disabled={blocked || open}>
        <Dropdown.Trigger asChild>
          <button
            className={`icon-btn account-trigger ${syncTone}`}
            aria-label="Account & workspace"
            disabled={blocked}
          >
            <UserRound aria-hidden="true" />
            {hasNotice && (
              <span
                className={`account-dot ${hasAlert ? 'is-error' : ''}`}
                aria-hidden="true"
              />
            )}
          </button>
        </Dropdown.Trigger>
      </AppTooltip>
      <Dropdown.Portal>
        <Dropdown.Content
          className="menu account-menu"
          align="end"
          sideOffset={6}
          collisionPadding={8}
        >
          <div className="account-menu-header">
            <span className={`account-menu-avatar ${syncTone}`} aria-hidden="true">
              <SyncIcon className={library.syncing ? 'ui-icon spinner' : 'ui-icon'} />
            </span>
            <div className="account-menu-meta">
              <div className="account-menu-name">Stash</div>
              <div className="account-menu-status">{syncSummary}</div>
            </div>
          </div>

          <Dropdown.Separator className="menu-separator" />

          <Dropdown.Item
            className="menu-item"
            disabled={blocked}
            onSelect={() => {
              app.setSettingsCategory('appearance')
              app.setAppearanceOpen(true)
            }}
          >
            <Settings className="menu-icon" aria-hidden="true" />
            <span className="menu-text">Settings</span>
            {app.shortcutFor('settings') && (
              <kbd className="menu-shortcut" aria-hidden="true">
                {app.shortcutFor('settings')}
              </kbd>
            )}
          </Dropdown.Item>

          <Dropdown.Sub>
            <Dropdown.SubTrigger
              className="menu-item"
              disabled={blocked || !app.projects.ready}
            >
              <Bell className="menu-icon" aria-hidden="true" filled={unread > 0} />
              <span className="menu-text">Recent reminders</span>
              {unread > 0 && <span className="menu-detail">{unread} new</span>}
              <ChevronRight className="menu-icon account-sub-chevron" aria-hidden="true" />
            </Dropdown.SubTrigger>
            <Dropdown.Portal>
              <Dropdown.SubContent
                className="menu recent-reminders-popover"
                sideOffset={6}
                collisionPadding={8}
              >
                <div className="popover-title">Recent reminders</div>
                <RecentReminders
                  onOpen={(id) => {
                    setOpen(false)
                    app.openTask(id)
                  }}
                />
              </Dropdown.SubContent>
            </Dropdown.Portal>
          </Dropdown.Sub>

          <Dropdown.Item
            className="menu-item"
            disabled={blocked}
            onSelect={() => {
              app.setNoteList(true)
              app.navigate('trash')
            }}
          >
            <Trash2
              className="menu-icon"
              aria-hidden="true"
              filled={!app.projectView && app.view === 'trash'}
            />
            <span className="menu-text">Trash</span>
            {trashCount > 0 && (
              <span className="menu-detail">{trashCount.toLocaleString('en-US')}</span>
            )}
          </Dropdown.Item>

          <Dropdown.Separator className="menu-separator" />

          <Dropdown.Item
            className={`menu-item account-sync-item ${syncTone}`}
            disabled={library.preview || blocked}
            onSelect={() => app.syncNow()}
          >
            <SyncIcon
              className={`menu-icon ${library.syncing ? 'spinner' : ''}`}
              aria-hidden="true"
            />
            <span className="menu-text">Sync</span>
            <span className="menu-detail">{syncDetail}</span>
          </Dropdown.Item>
        </Dropdown.Content>
      </Dropdown.Portal>
    </Dropdown.Root>
  )
}

/** The window's global toolbar: window controls, area switcher, Back/Forward, search, and account menu. */
export default trackApp(function AppBar({ onSearch }: { onSearch: () => void }) {
  const app = useApp()
  const blocked = useBlocked()
  const { history } = app
  const listToggle = !app.noteListVisible && !app.workspace.documentId && !app.projectView
  return (
    <header className="app-bar" data-tauri-drag-region>
      <div className="app-bar-side" data-tauri-drag-region>
        <span className="window-controls-space" data-tauri-drag-region />
        <SidebarToggle />
        <DomainSwitcher />
        <span className="app-bar-divider" aria-hidden="true" />
        <span className="app-bar-domain-label" data-tauri-drag-region>
          <span key={app.domain} className={`app-bar-domain-text is-${app.domain}`}>
            {app.domain === 'projects' ? 'Projects' : 'Notes'}
          </span>
        </span>
        {listToggle && <NoteListToggle />}
      </div>
      <div className="app-bar-center">
        <div className="history-buttons">
          <AppTooltip
            instant
            label="Back"
            shortcut={app.shortcutFor('back')}
            disabled={blocked || !history.canBack}
          >
            <button
              className="icon-btn"
              aria-label="Go back"
              disabled={blocked || !history.canBack}
              onClick={() => history.move(-1)}
            >
              <ChevronLeft aria-hidden="true" />
            </button>
          </AppTooltip>
          <AppTooltip
            instant
            label="Forward"
            shortcut={app.shortcutFor('forward')}
            disabled={blocked || !history.canForward}
          >
            <button
              className="icon-btn"
              aria-label="Go forward"
              disabled={blocked || !history.canForward}
              onClick={() => history.move(1)}
            >
              <ChevronRight aria-hidden="true" />
            </button>
          </AppTooltip>
        </div>
        <button className="app-search" onClick={onSearch} disabled={blocked}>
          <Search aria-hidden="true" />
          <span className="app-search-label">Search notes and projects</span>
          <kbd aria-hidden="true">{app.shortcutFor('quick-open')}</kbd>
        </button>
      </div>
      <div className="app-bar-side app-bar-end" data-tauri-drag-region>
        <AppearanceMenu />
        <AccountMenu />
      </div>
    </header>
  )
})
