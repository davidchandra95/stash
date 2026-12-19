import { useEffect, useRef, useState } from 'react'
import { invoke } from '@tauri-apps/api/core'
import {
  deleteDeepSeekKey,
  getDeepSeekKeyStatus,
  saveDeepSeekKey,
  type DeepSeekKeyStatus,
} from '../projects/ramble'
import {
  modelLabels,
  newSession,
  readPreferences,
  running,
  savePreferences,
  useStatus,
  type ModelId,
  type Preferences,
} from './client'

export default function ModelSettings() {
  const [preferences, setPreferences] = useState(readPreferences)
  const { status, error: statusError } = useStatus()
  const [error, setError] = useState('')
  const [pending, setPending] = useState(false)
  const [keyStatus, setKeyStatus] = useState<DeepSeekKeyStatus | null>(null)
  const [editingKey, setEditingKey] = useState(false)
  const [keyDraft, setKeyDraft] = useState('')
  const [keyBusy, setKeyBusy] = useState(false)
  const [keyError, setKeyError] = useState('')
  const session = useRef('')
  useEffect(() => {
    let active = true
    void getDeepSeekKeyStatus()
      .then((next) => {
        if (active) setKeyStatus(next)
      })
      .catch((e) => {
        if (active) setKeyError(String(e))
      })
    return () => {
      active = false
    }
  }, [])
  const handleSaveKey = async () => {
    setKeyBusy(true)
    setKeyError('')
    try {
      const next = await saveDeepSeekKey(keyDraft)
      setKeyStatus(next)
      setKeyDraft('')
      setEditingKey(false)
    } catch (e) {
      setKeyError(String(e))
    } finally {
      setKeyBusy(false)
    }
  }
  const handleRemoveKey = async () => {
    setKeyBusy(true)
    setKeyError('')
    try {
      await deleteDeepSeekKey()
      setKeyStatus({ configured: false, hint: null })
      setEditingKey(false)
    } catch (e) {
      setKeyError(String(e))
    } finally {
      setKeyBusy(false)
    }
  }
  const busy = pending || running(status?.progress)
  const selected = status?.models.find((m) => m.id === preferences.model)
  const progress = status?.progress.sessionId === session.current ? status.progress : undefined
  useEffect(() => {
    if (progress) setPending(false)
  }, [progress])
  useEffect(
    () => () => {
      if (session.current)
        void invoke('dictation_cancel', { sessionId: session.current }).catch(() => {})
    },
    [],
  )
  const update = (next: Preferences) => {
    try {
      savePreferences(next)
      setPreferences(next)
      setError('')
    } catch (e) {
      setError(`Could not save dictation preferences: ${e}`)
    }
  }
  const action = async (remove: boolean) => {
    setPending(true)
    setError('')
    try {
      session.current = newSession()
      await invoke(remove ? 'dictation_delete_model' : 'dictation_download', {
        modelId: preferences.model,
        sessionId: session.current,
      })
      if (remove) setPending(false)
    } catch (e) {
      setError(String(e))
      setPending(false)
    }
  }
  const downloading = progress?.phase === 'downloading'
  return (
    <div className="dictation-settings">
      <div className="settings-row">
        <span className="settings-label">
          Speech model
          <small>
            {downloading
              ? `Downloading ${Math.round(progress.downloaded / 1e6)} / ${Math.round(progress.total / 1e6)} MB`
              : selected?.installed
                ? 'Downloaded. Works offline.'
                : 'Not downloaded. Small is more accurate; Base is lighter.'}
          </small>
        </span>
        <span className="settings-control dictation-model-control">
          <select
            className="select-native"
            aria-label="Speech model"
            disabled={busy}
            value={preferences.model}
            onChange={(e) => update({ ...preferences, model: e.target.value as ModelId })}
          >
            {(Object.keys(modelLabels) as ModelId[]).map((id) => (
              <option key={id} value={id}>
                {modelLabels[id]}
              </option>
            ))}
          </select>
          {busy && session.current ? (
            <button
              className="btn"
              onClick={() =>
                void invoke('dictation_cancel', { sessionId: session.current }).catch((e) =>
                  setError(String(e)),
                )
              }
            >
              Cancel
            </button>
          ) : (
            <button
              className="btn"
              disabled={!status || busy}
              onClick={() => void action(!!selected?.installed)}
            >
              {selected?.installed ? 'Remove' : 'Download'}
            </button>
          )}
        </span>
      </div>
      <div className="settings-row">
        <span className="settings-label">
          Language
          <small>Use one language per recording. Mixed-language speech may be missed.</small>
        </span>
        <span className="settings-control">
          <select
            className="select-native"
            aria-label="Dictation language"
            disabled={busy}
            value={preferences.language}
            onChange={(e) =>
              update({ ...preferences, language: e.target.value as Preferences['language'] })
            }
          >
            <option value="auto">Detect automatically</option>
            <option value="en">English</option>
            <option value="id">Bahasa Indonesia</option>
          </select>
        </span>
      </div>
      <div className="settings-row">
        <span className="settings-label">
          DeepSeek API key
          <small>
            {keyStatus?.configured
              ? `Saved in Keychain (${keyStatus.hint ?? '••••'}). Used by Ramble to parse spoken tasks.`
              : 'Used by Ramble to turn spoken brain dumps into structured tasks.'}
          </small>
        </span>
        <span className="settings-control dictation-key-control">
          {keyStatus?.configured && !editingKey ? (
            <>
              <button
                type="button"
                className="btn"
                disabled={keyBusy}
                onClick={() => {
                  setEditingKey(true)
                  setKeyError('')
                }}
              >
                Replace
              </button>
              <button
                type="button"
                className="btn"
                disabled={keyBusy}
                onClick={() => void handleRemoveKey()}
              >
                Remove
              </button>
            </>
          ) : (
            <form
              className="dictation-key-form"
              onSubmit={(e) => {
                e.preventDefault()
                void handleSaveKey()
              }}
            >
              <input
                type="password"
                className="field dictation-key-input"
                aria-label="DeepSeek API key"
                placeholder="sk-…"
                autoComplete="off"
                spellCheck={false}
                disabled={keyBusy}
                value={keyDraft}
                onChange={(e) => setKeyDraft(e.target.value)}
              />
              <button
                type="submit"
                className="btn btn-primary"
                disabled={keyBusy || !keyDraft.trim()}
              >
                Save
              </button>
              {editingKey && (
                <button
                  type="button"
                  className="btn"
                  disabled={keyBusy}
                  onClick={() => {
                    setEditingKey(false)
                    setKeyDraft('')
                    setKeyError('')
                  }}
                >
                  Cancel
                </button>
              )}
            </form>
          )}
        </span>
      </div>
      <p className="field-help">
        Audio stays on this Mac and is transcribed locally. Only the final transcript is sent to
        DeepSeek when using Ramble.
      </p>
      {(error || statusError || progress?.error || keyError) && (
        <p role="alert">{error || statusError || progress?.error || keyError}</p>
      )}
    </div>
  )
}
