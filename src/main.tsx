import React from 'react'
import ReactDOM from 'react-dom/client'
import { AppTooltipProvider } from './components/AppTooltip'
import AppErrorBoundary from './components/AppErrorBoundary'
import { installCrashHandlers } from './crashLog'
import { initializePlatform, platform } from './platform'
import { useDesktopWindowAppearance } from './useDesktopWindowAppearance'
import { installSegmentedMotion } from './motion'
import { noteWindowId } from './noteWindow'
import { isTrayPopover } from './trayWindow'

function StartupFailure() {
  const surface = React.useRef<HTMLDivElement>(null)
  useDesktopWindowAppearance(surface, true, true, 'startup-error')
  return (
    <div ref={surface} className="startup storage-startup">
      <h2>Couldn’t start Stash</h2>
      <p>Your library has not been changed.</p>
      <button className="btn" onClick={() => location.reload()}>
        Try again
      </button>
    </div>
  )
}

const root = ReactDOM.createRoot(document.getElementById('root')!)
// Both platforms use the v2 design system; mobile adds touch geometry on top of it.
const loadStyles = async () => {
  if (platform.mobile) await import('./mobile/index.css')
  else await import('./styles/index.css')
}
const windowNoteId = noteWindowId()
const trayPopover = isTrayPopover()
const loadApp = () =>
  platform.mobile
    ? import('./mobile/MobileApp')
    : trayPopover
      ? import('./app/TrayPopover')
      : windowNoteId
        ? import('./app/NoteWindow').then((module) => ({
            default: () => <module.default noteId={windowNoteId} />,
          }))
        : import('./App')

installCrashHandlers()
installSegmentedMotion()
void initializePlatform()
  .then(() => Promise.all([loadStyles(), loadApp()]))
  .then(([, { default: Root }]) =>
    root.render(
      <React.StrictMode>
        <AppErrorBoundary>
          <AppTooltipProvider>
            <Root />
          </AppTooltipProvider>
        </AppErrorBoundary>
      </React.StrictMode>,
    ),
  )
  .catch(async () => {
    // Platform detection failed before styles loaded; show the error with desktop styles.
    await import('./styles/index.css').catch(() => {})
    root.render(<StartupFailure />)
  })
