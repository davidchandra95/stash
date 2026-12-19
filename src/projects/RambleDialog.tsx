import * as Dialog from '@radix-ui/react-dialog'
import { useEffect, useRef, useState } from 'react'
import { invoke } from '@tauri-apps/api/core'
import AppTooltip from '../components/AppTooltip'
import DateField from '../components/DateField'
import Waveform from '../dictation/Waveform'
import { modelLabels, newSession, readPreferences, running, useStatus } from '../dictation/client'
import { ArrowUp, Mic, Plus, RefreshCw, X } from '../icons'
import { tagTone } from '../tags'
import { createRambleTasks, type Notify } from './actions'
import { isOpenProject, priorities, type Priority, type Project } from './model'
import {
  getDeepSeekKeyStatus,
  parseRambleTranscript,
  type DeepSeekKeyStatus,
  type RambleTaskDraft,
} from './ramble'

const TIME_PATTERN = /^([01]\d|2[0-3]):[0-5]\d$/

function formatSeconds(seconds: number) {
  const mins = Math.floor(seconds / 60)
  const secs = seconds % 60
  return `${mins}:${String(secs).padStart(2, '0')}`
}

export default function RambleDialog({
  open,
  onOpenChange,
  projects,
  notify,
  onOpenSettings,
}: {
  open: boolean
  onOpenChange: (open: boolean) => void
  projects: Project[]
  notify?: Notify
  onOpenSettings: () => void
}) {
  return (
    <Dialog.Root open={open} onOpenChange={onOpenChange}>
      <Dialog.Portal>
        <Dialog.Overlay className="dialog-overlay quick-add-overlay" />
        <Dialog.Content
          className="dialog ramble-dialog"
          aria-describedby={undefined}
        >
          <Dialog.Title className="sr-only">Ramble</Dialog.Title>
          {open && (
            <RambleBody
              projects={projects}
              notify={notify}
              onClose={() => onOpenChange(false)}
              onOpenSettings={() => {
                onOpenChange(false)
                onOpenSettings()
              }}
            />
          )}
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  )
}

function RambleBody({
  projects,
  notify,
  onClose,
  onOpenSettings,
}: {
  projects: Project[]
  notify?: Notify
  onClose: () => void
  onOpenSettings: () => void
}) {
  const { status, error: statusError } = useStatus()
  const [keyStatus, setKeyStatus] = useState<DeepSeekKeyStatus | null>(null)
  const [session, setSession] = useState('')
  const [stopping, setStopping] = useState(false)
  const [pending, setPending] = useState(false)
  const [parsing, setParsing] = useState(false)
  const [transcript, setTranscript] = useState('')
  const [editingTranscript, setEditingTranscript] = useState(false)
  const [drafts, setDrafts] = useState<RambleTaskDraft[]>([])
  const [review, setReview] = useState(false)
  const [error, setError] = useState('')

  const started = useRef(false)
  const consumed = useRef('')
  const recordAfterDownload = useRef(false)
  const liveSession = useRef('')
  const parseRequest = useRef(0)
  liveSession.current = session

  const preferences = readPreferences()
  const model = status?.models.find((m) => m.id === preferences.model)
  const progress = session && status?.progress.sessionId === session ? status.progress : undefined
  const phase = progress?.phase
  const openProjects = projects.filter((p) => p.deletedAt === null && isOpenProject(p))
  const otherProjects = projects.filter((p) => p.deletedAt === null && !isOpenProject(p))

  useEffect(() => {
    let active = true
    void getDeepSeekKeyStatus()
      .then((next) => {
        if (active) setKeyStatus(next)
      })
      .catch((e) => {
        if (active) setError(String(e))
      })
    return () => {
      active = false
      parseRequest.current++
      if (liveSession.current)
        void invoke('dictation_cancel', { sessionId: liveSession.current }).catch(() => {})
    }
  }, [])

  const start = async (download: boolean) => {
    const id = newSession()
    recordAfterDownload.current = download
    setPending(true)
    setStopping(false)
    setError('')
    setReview(false)
    setSession(id)
    const prefs = readPreferences()
    try {
      await invoke(download ? 'dictation_download' : 'dictation_start', {
        sessionId: id,
        modelId: prefs.model,
        language: prefs.language,
      })
    } catch (e) {
      setError(String(e))
      setPending(false)
    }
  }

  // Start recording automatically once key + model status are ready.
  useEffect(() => {
    if (started.current || !status || !keyStatus || running(status.progress)) return
    if (!keyStatus.configured) return
    started.current = true
    if (model?.installed) void start(false)
  }, [status, keyStatus, model])

  const runParse = async (text: string, append: boolean) => {
    const req = ++parseRequest.current
    setParsing(true)
    setError('')
    try {
      const next = await parseRambleTranscript(text, projects)
      if (parseRequest.current !== req) return
      setDrafts((current) => (append ? [...current, ...next] : next))
      setReview(true)
      setEditingTranscript(false)
    } catch (e) {
      if (parseRequest.current !== req) return
      setError(String(e instanceof Error ? e.message : e))
    } finally {
      if (parseRequest.current === req) setParsing(false)
    }
  }

  useEffect(() => {
    if (!progress) return
    setPending(false)
    if (progress.phase === 'error' || progress.phase === 'cancelled') setStopping(false)
    if (progress.phase === 'idle' && recordAfterDownload.current) void start(false)
    if (progress.phase === 'review' && consumed.current !== progress.sessionId) {
      consumed.current = progress.sessionId
      setStopping(false)
      const spoken = (progress.transcript ?? '').trim()
      if (!spoken) {
        if (drafts.length > 0) {
          setReview(true)
        } else {
          setError('No speech was detected. Try speaking closer to your microphone.')
        }
        return
      }
      const hadDrafts = drafts.length > 0
      const combined = [transcript.trim(), spoken].filter(Boolean).join(' ')
      setTranscript(combined)
      void runParse(hadDrafts ? spoken : combined, hadDrafts)
    }
  }, [progress])

  const stopAndParse = () => {
    setStopping(true)
    void invoke('dictation_stop', { sessionId: session }).catch((e) => {
      setStopping(false)
      setError(String(e))
    })
  }

  const cancelAndClose = () => {
    parseRequest.current++
    if (liveSession.current) {
      void invoke('dictation_cancel', { sessionId: liveSession.current }).catch(() => {})
      liveSession.current = ''
      setSession('')
    }
    onClose()
  }

  const updateDraft = (id: string, patch: Partial<RambleTaskDraft>) => {
    setDrafts((list) => list.map((item) => (item.id === id ? { ...item, ...patch } : item)))
  }

  const removeDraft = (id: string) => {
    setDrafts((list) => list.filter((item) => item.id !== id))
  }

  const addBlankDraft = () => {
    setDrafts((list) => [
      ...list,
      {
        id: crypto.randomUUID(),
        title: '',
        description: '',
        projectId: null,
        dueDate: null,
        dueTime: null,
        priority: 0,
        tags: [],
      },
    ])
  }

  const submitDrafts = () => {
    const valid = drafts
      .filter((d) => d.title.trim())
      .map((d) => ({
        ...d,
        dueTime: d.dueDate && d.dueTime && TIME_PATTERN.test(d.dueTime.trim()) ? d.dueTime.trim() : null,
      }))
    if (!valid.length) return
    createRambleTasks(valid, notify)
    onClose()
  }

  const problem = error || statusError || progress?.error || ''
  const needsKey = keyStatus !== null && !keyStatus.configured
  const view = review
    ? 'review'
    : needsKey
      ? 'needs-key'
      : problem
        ? 'error'
        : parsing
          ? 'parsing'
          : phase === 'downloading'
            ? 'downloading'
            : phase === 'transcribing' || stopping
              ? 'transcribing'
              : phase === 'recording'
                ? 'recording'
                : status && !model?.installed && !pending && phase !== 'preparing'
                  ? 'setup-model'
                  : 'preparing'

  const validCount = drafts.filter((d) => d.title.trim()).length
  const mentionsKey = /deepseek api key|settings/i.test(problem)

  return (
    <div
      className="ramble-card-shell"
      data-view={view}
      onKeyDown={(event) => {
        if (event.key === 'Enter' && view === 'recording') {
          event.preventDefault()
          stopAndParse()
        }
      }}
    >
      <div className="ramble-header">
        <span className="ramble-title">Ramble</span>
        <div className="ramble-header-right">
          {view === 'recording' && (
            <>
              <div className="ramble-wave-wrap">
                <Waveform sessionId={session} />
              </div>
              <span className="dictation-time">{formatSeconds(progress?.seconds ?? 0)}</span>
              <span className="ramble-mic-badge" aria-hidden="true">
                <Mic />
              </span>
            </>
          )}
          {view === 'review' && (
            <AppTooltip instant label="Ramble more">
              <button
                type="button"
                className="icon-btn"
                aria-label="Ramble more"
                disabled={parsing}
                onClick={() => void start(false)}
              >
                <Mic />
              </button>
            </AppTooltip>
          )}
          {view !== 'recording' && (
            <AppTooltip instant label="Close">
              <button
                type="button"
                className="icon-btn"
                aria-label="Close"
                onClick={cancelAndClose}
              >
                <X />
              </button>
            </AppTooltip>
          )}
        </div>
      </div>

      <div className="ramble-body">
        {view === 'needs-key' && (
          <div className="ramble-center">
            <p className="ramble-prompt-label">DeepSeek API key required</p>
            <p className="ramble-hint">
              Stash transcribes your voice locally with Whisper, then sends the transcript to
              DeepSeek to extract structured tasks.
            </p>
            <div className="ramble-center-actions">
              <button type="button" className="btn btn-primary" onClick={onOpenSettings}>
                Open Settings
              </button>
            </div>
          </div>
        )}

        {view === 'setup-model' && (
          <div className="ramble-center">
            <p className="ramble-prompt-label">Download speech model</p>
            <p className="ramble-hint">
              Download {modelLabels[preferences.model]} once to transcribe your voice privately on
              this Mac.
            </p>
            <div className="ramble-center-actions">
              <button type="button" className="btn btn-primary" onClick={() => void start(true)}>
                Download model
              </button>
            </div>
          </div>
        )}

        {view === 'downloading' && (
          <div className="ramble-center">
            <div className="dictation-status ramble-progress">
              <span>
                Downloading {Math.round((progress?.downloaded ?? 0) / 1e6)} /{' '}
                {Math.round((progress?.total ?? 0) / 1e6)} MB
              </span>
              <progress value={progress?.downloaded ?? 0} max={progress?.total || 1} />
            </div>
          </div>
        )}

        {(view === 'preparing' || view === 'recording') && (
          <div className="ramble-center">
            <p className="ramble-prompt-label">
              {view === 'preparing' ? 'Starting microphone…' : 'Try saying'}
            </p>
            <p className="ramble-prompt-example">
              “Send a proposal today at 17:00, add it to the Work project”
            </p>
          </div>
        )}

        {(view === 'transcribing' || view === 'parsing') && (
          <div className="ramble-center">
            <div className="dictation-status">
              <span className="is-working">
                {view === 'transcribing'
                  ? 'Transcribing speech locally…'
                  : 'Extracting tasks with DeepSeek…'}
              </span>
            </div>
          </div>
        )}

        {view === 'error' && (
          <div className="ramble-center">
            <p className="ramble-error" role="alert">
              {problem}
            </p>
            <div className="ramble-center-actions">
              {mentionsKey && (
                <button type="button" className="btn btn-primary" onClick={onOpenSettings}>
                  Open Settings
                </button>
              )}
              {transcript.trim() && !mentionsKey && (
                <button
                  type="button"
                  className="btn btn-primary"
                  onClick={() => void runParse(transcript, false)}
                >
                  Retry parsing
                </button>
              )}
              <button
                type="button"
                className={mentionsKey || transcript.trim() ? 'btn' : 'btn btn-primary'}
                onClick={() => void start(!model?.installed)}
              >
                Try again
              </button>
            </div>
          </div>
        )}

        {view === 'review' && (
          <div className="ramble-review">
            <div className="ramble-transcript-box">
              {editingTranscript ? (
                <div className="ramble-transcript-edit">
                  <textarea
                    className="field ramble-transcript-input"
                    rows={2}
                    aria-label="Transcript"
                    value={transcript}
                    onChange={(e) => setTranscript(e.target.value)}
                  />
                  <div className="ramble-transcript-actions">
                    <button
                      type="button"
                      className="btn btn-sm"
                      onClick={() => setEditingTranscript(false)}
                    >
                      Done
                    </button>
                    <button
                      type="button"
                      className="btn btn-sm btn-primary"
                      disabled={!transcript.trim() || parsing}
                      onClick={() => void runParse(transcript, false)}
                    >
                      <RefreshCw />
                      Re-parse
                    </button>
                  </div>
                </div>
              ) : (
                <button
                  type="button"
                  className="ramble-transcript-preview"
                  onClick={() => setEditingTranscript(true)}
                >
                  <span className="ramble-transcript-quote">“{transcript}”</span>
                  <span className="ramble-transcript-edit-hint">Edit</span>
                </button>
              )}
            </div>

            {drafts.length === 0 ? (
              <div className="ramble-empty">
                <p>No tasks were extracted from that recording.</p>
                <div className="ramble-center-actions">
                  <button type="button" className="btn" onClick={addBlankDraft}>
                    <Plus />
                    Add task manually
                  </button>
                  <button type="button" className="btn btn-primary" onClick={() => void start(false)}>
                    <Mic />
                    Speak again
                  </button>
                </div>
              </div>
            ) : (
              <div className="ramble-task-list">
                {drafts.map((draft, index) => (
                  <div key={draft.id} className="ramble-task-card">
                    <div className="ramble-task-top">
                      <input
                        type="text"
                        className="field ramble-task-title"
                        aria-label={`Task ${index + 1} title`}
                        placeholder="Task title"
                        value={draft.title}
                        onChange={(e) => updateDraft(draft.id, { title: e.target.value })}
                      />
                      <AppTooltip instant label="Remove task">
                        <button
                          type="button"
                          className="icon-btn-sm"
                          aria-label={`Remove task ${index + 1}`}
                          onClick={() => removeDraft(draft.id)}
                        >
                          <X />
                        </button>
                      </AppTooltip>
                    </div>
                    <div className="ramble-task-meta">
                      <select
                        className="select-native ramble-meta-select"
                        aria-label={`Task ${index + 1} project`}
                        value={draft.projectId ?? ''}
                        onChange={(e) =>
                          updateDraft(draft.id, { projectId: e.target.value || null })
                        }
                      >
                        <option value="">Inbox</option>
                        {openProjects.map((project) => (
                          <option key={project.id} value={project.id}>
                            {project.name}
                          </option>
                        ))}
                        {otherProjects.length > 0 && (
                          <optgroup label="Other projects">
                            {otherProjects.map((project) => (
                              <option key={project.id} value={project.id}>
                                {project.name}
                              </option>
                            ))}
                          </optgroup>
                        )}
                      </select>
                      <DateField
                        label={`Task ${index + 1} due date`}
                        className="ramble-meta-date"
                        value={draft.dueDate}
                        onChange={(dueDate) =>
                          updateDraft(draft.id, {
                            dueDate,
                            dueTime: dueDate ? draft.dueTime : null,
                          })
                        }
                      />
                      {draft.dueDate && (
                        <input
                          type="text"
                          className="field ramble-meta-time"
                          aria-label={`Task ${index + 1} due time`}
                          placeholder="HH:mm"
                          value={draft.dueTime ?? ''}
                          onChange={(e) =>
                            updateDraft(draft.id, { dueTime: e.target.value || null })
                          }
                        />
                      )}
                      <select
                        className={`select-native ramble-meta-priority is-p${draft.priority}`}
                        aria-label={`Task ${index + 1} priority`}
                        value={draft.priority}
                        onChange={(e) =>
                          updateDraft(draft.id, { priority: Number(e.target.value) as Priority })
                        }
                      >
                        {priorities.map((p) => (
                          <option key={p.id} value={p.id}>
                            {p.id === 0 ? 'Priority' : p.label}
                          </option>
                        ))}
                      </select>
                    </div>
                    {draft.tags.length > 0 && (
                      <div className="ramble-task-tags">
                        {draft.tags.map((tag) => (
                          <button
                            key={tag}
                            type="button"
                            className="chip"
                            data-tag={tag}
                            data-tone={tagTone(tag)}
                            aria-label={`Remove tag ${tag}`}
                            onClick={() =>
                              updateDraft(draft.id, {
                                tags: draft.tags.filter((t) => t !== tag),
                              })
                            }
                          >
                            #{tag}
                          </button>
                        ))}
                      </div>
                    )}
                  </div>
                ))}
              </div>
            )}
          </div>
        )}
      </div>

      {view === 'recording' && (
        <div className="ramble-footer">
          <AppTooltip instant label="Cancel">
            <button
              type="button"
              className="icon-btn"
              aria-label="Cancel"
              onClick={cancelAndClose}
            >
              <X />
            </button>
          </AppTooltip>
          <AppTooltip instant label="Stop and extract tasks (Return)">
            <button
              type="button"
              className="icon-btn ramble-submit-btn"
              aria-label="Stop and extract tasks"
              onClick={stopAndParse}
            >
              <ArrowUp />
            </button>
          </AppTooltip>
        </div>
      )}

      {(view === 'preparing' ||
        view === 'downloading' ||
        view === 'transcribing' ||
        view === 'parsing') && (
        <div className="ramble-footer">
          <button type="button" className="btn" onClick={cancelAndClose}>
            Cancel
          </button>
        </div>
      )}

      {view === 'review' && (
        <div className="ramble-footer ramble-footer-review">
          <button type="button" className="btn btn-plain" onClick={addBlankDraft}>
            <Plus />
            Add row
          </button>
          <div className="ramble-footer-actions">
            <button type="button" className="btn" onClick={cancelAndClose}>
              Discard
            </button>
            <button
              type="button"
              className="btn btn-primary"
              disabled={validCount === 0}
              onClick={submitDrafts}
            >
              {validCount === 1 ? 'Add 1 task' : `Add ${validCount} tasks`}
            </button>
          </div>
        </div>
      )}
    </div>
  )
}
