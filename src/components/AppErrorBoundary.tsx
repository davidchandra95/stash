import React from 'react'
import { formatCrashEntry, recordCrash } from '../crashLog'
import { useDesktopWindowAppearance } from '../useDesktopWindowAppearance'

interface State {
  error: Error | null
  details: string
  logPath: string | null
}

function CrashFallback({
  details,
  logPath,
}: {
  details: string
  logPath: string | null
}) {
  const surface = React.useRef<HTMLDivElement>(null)
  const [copied, setCopied] = React.useState(false)
  useDesktopWindowAppearance(surface, true, true, 'crash-fallback')

  const copy = () => {
    const text = logPath ? `Crash log: ${logPath}\n\n${details}` : details
    void navigator.clipboard?.writeText(text).then(() => {
      setCopied(true)
      setTimeout(() => setCopied(false), 1800)
    })
  }

  return (
    <div ref={surface} className="startup crash-fallback">
      <h2>Stash ran into a problem</h2>
      <p>Your saved notes are safe. The error was recorded so it can be diagnosed.</p>
      {logPath && <p className="crash-log-path">Log saved to {logPath}</p>}
      <pre className="crash-details" role="alert">
        {details}
      </pre>
      <div className="crash-actions">
        <button type="button" className="btn" onClick={copy}>
          {copied ? 'Copied' : 'Copy details'}
        </button>
        <button type="button" className="btn btn-primary" onClick={() => location.reload()}>
          Reload Stash
        </button>
      </div>
    </div>
  )
}

export default class AppErrorBoundary extends React.Component<
  { children: React.ReactNode },
  State
> {
  state: State = { error: null, details: '', logPath: null }

  static getDerivedStateFromError(error: Error): Partial<State> {
    return {
      error,
      details: formatCrashEntry('react-error-boundary', error),
    }
  }

  componentDidCatch(error: Error, info: React.ErrorInfo) {
    const details = formatCrashEntry('react-error-boundary', error, info.componentStack ?? undefined)
    this.setState({ details })
    void recordCrash('react-error-boundary', error, info.componentStack ?? undefined).then(
      (logPath) => {
        if (logPath) this.setState({ logPath })
      },
    )
  }

  render() {
    if (this.state.error) {
      return <CrashFallback details={this.state.details} logPath={this.state.logPath} />
    }
    return this.props.children
  }
}
