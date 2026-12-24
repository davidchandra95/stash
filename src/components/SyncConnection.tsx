import { platform } from '../platform'
import { useState } from 'react'
import { library } from '../storage/useLibrary'
import type { LibraryState } from '../storage/library'

const secureStore = platform.mobile ? 'Android Keystore' : 'macOS Keychain'

export default function SyncConnection({ state }: { state: LibraryState }) {
  const [url, setUrl] = useState(state.syncStatus?.url ?? '')
  const [apiKey, setApiKey] = useState('')
  const [message, setMessage] = useState('')
  const [error, setError] = useState('')
  const [saving, setSaving] = useState(false)
  const disabled = saving || state.syncing || state.converting || state.quitting || state.preview
  return (
    <form
      className="sync-connection"
      onSubmit={(event) => {
        event.preventDefault()
        if (disabled || !url.trim() || !apiKey.trim()) return
        setSaving(true)
        setError('')
        setMessage('')
        void library
          .configureSync(url.trim(), apiKey.trim())
          .then(() => {
            setApiKey('')
            setMessage('Connected. Choose Sync now to sync your library.')
          })
          .catch((error) => setError(String(error)))
          .finally(() => setSaving(false))
      }}
    >
      {state.preview && <p className="field-help">Open the Stash app to set up sync.</p>}
      <label className="field-label" htmlFor="sync-server-url">
        Server URL
      </label>
      <input
        id="sync-server-url"
        className="text-field field"
        type="url"
        autoCapitalize="none"
        autoCorrect="off"
        spellCheck={false}
        value={url}
        placeholder="https://stash.example.com"
        onChange={(e) => setUrl(e.target.value)}
        required
        disabled={disabled}
      />
      <label className="field-label" htmlFor="sync-api-key">
        API key
      </label>
      <input
        id="sync-api-key"
        className="text-field field"
        type="password"
        placeholder="Paste the key from your server"
        value={apiKey}
        autoComplete="off"
        autoCapitalize="none"
        autoCorrect="off"
        spellCheck={false}
        onChange={(e) => setApiKey(e.target.value)}
        required
        disabled={disabled}
        aria-describedby="sync-credential-help"
      />
      <p className="field-help" id="sync-credential-help">
        Your API key is stored in {secureStore}.
      </p>
      {error && (
        <p className="field-error" role="alert">
          {error}
        </p>
      )}
      {message && (
        <p className="field-help" role="status">
          {message}
        </p>
      )}
      <div className="sync-connection-actions">
        <button
          className="primary-button btn btn-primary"
          type="submit"
          disabled={disabled || !url.trim() || !apiKey.trim()}
        >
          {saving ? 'Connecting…' : 'Connect'}
        </button>
      </div>
    </form>
  )
}
