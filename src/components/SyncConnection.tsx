import { platform } from '../platform'
import { useState } from 'react'
import { library } from '../storage/useLibrary'
import type { LibraryState } from '../storage/library'

const secureStore = platform.mobile ? 'Android Keystore' : 'macOS Keychain'

export default function SyncConnection({ state }: { state: LibraryState }) {
  const [url, setUrl] = useState(state.syncStatus?.url ?? '')
  const [username, setUsername] = useState('')
  const [password, setPassword] = useState('')
  const [token, setToken] = useState('')
  const [useToken, setUseToken] = useState(false)
  const [message, setMessage] = useState('')
  const [error, setError] = useState('')
  const [saving, setSaving] = useState(false)
  const disabled = saving || state.syncing || state.converting || state.quitting || state.preview
  return (
    <form
      className="sync-connection"
      onSubmit={(event) => {
        event.preventDefault()
        setSaving(true)
        setError('')
        setMessage('')
        void (
          useToken ? library.configureSync(url, token) : library.signInSync(url, username, password)
        )
          .then(() => {
            setToken('')
            setPassword('')
            setMessage('Connected. Use Sync to sync your notes.')
          })
          .catch((error) => setError(String(error)))
          .finally(() => setSaving(false))
      }}
    >
      <p className="field-help">
        Connect your private library. Notes sync when you press Sync, or on a schedule if you turn
        on Sync automatically. Folder-linked notes and device settings stay on their original
        device.
      </p>
      {state.preview && <p className="field-help">Open the Stash app to set up sync.</p>}
      <label className="field-label" htmlFor="sync-server-url">
        Server URL
      </label>
      <input
        id="sync-server-url"
        className="text-field field"
        type="url"
        value={url}
        placeholder="https://stash.example.com"
        onChange={(e) => setUrl(e.target.value)}
        required
        disabled={disabled}
      />
      {useToken ? (
        <>
          <label className="field-label" htmlFor="sync-device-token">
            Device token
          </label>
          <input
            id="sync-device-token"
            className="text-field field"
            type="password"
            value={token}
            autoComplete="off"
            spellCheck={false}
            onChange={(e) => setToken(e.target.value)}
            required
            disabled={disabled}
            aria-describedby="sync-credential-help"
          />
        </>
      ) : (
        <>
          <label className="field-label" htmlFor="sync-username">
            Username
          </label>
          <input
            id="sync-username"
            className="text-field field"
            value={username}
            autoComplete="username"
            autoCapitalize="none"
            autoCorrect="off"
            spellCheck={false}
            onChange={(e) => setUsername(e.target.value)}
            required
            disabled={disabled}
          />
          <label className="field-label" htmlFor="sync-password">
            Password
          </label>
          <input
            id="sync-password"
            className="text-field field"
            type="password"
            value={password}
            autoComplete="current-password"
            onChange={(e) => setPassword(e.target.value)}
            required
            disabled={disabled}
            aria-describedby="sync-credential-help"
          />
        </>
      )}
      <p className="field-help" id="sync-credential-help">
        {state.syncStatus?.configured && 'This device is connected. '}
        {useToken
          ? `The token is stored in ${secureStore}.`
          : `Your password isn’t saved. This device keeps its own key in ${secureStore}.`}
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
          className="btn btn-link"
          type="button"
          disabled={saving}
          onClick={() => {
            setUseToken(!useToken)
            setError('')
            setMessage('')
          }}
        >
          {useToken ? 'Use a password' : 'Use a device token'}
        </button>
        <button
          className="primary-button btn btn-primary"
          type="submit"
          disabled={disabled || !(useToken ? token.trim() : username.trim() && password)}
        >
          {saving ? 'Connecting…' : useToken ? 'Save connection' : 'Sign in'}
        </button>
      </div>
    </form>
  )
}
