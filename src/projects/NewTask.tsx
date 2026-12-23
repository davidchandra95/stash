import {
  addDays,
  calendarDate,
  displayZone,
  resolveWallTime,
  subscribeDisplayZone,
  type TaskSchedule,
} from './schedule'
import { useEffect, useId, useLayoutEffect, useRef, useState, type ReactNode } from 'react'
import * as Dropdown from '@radix-ui/react-dropdown-menu'
import * as Popover from '@radix-ui/react-popover'
import ChoiceField from '../components/ChoiceField'
import AppTooltip from '../components/AppTooltip'
import { useApp } from '../app/context'
import type { Appearance } from '../model'
import { platform } from '../platform'
import { AlignLeft, ArrowUp, Calendar, ChevronRight, Flag, Hash, Inbox, Plus, Tag, X } from '../icons'
import { createTaskConfirmed } from './actions'
import { daysBetween, formatDate, priorities, today, type Priority, type Task } from './model'
import ProjectRing from './ProjectRing'
import MobilePopup, { PopupChoice } from '../mobile/MobilePopup'
import MobileDraftDescription from '../mobile/MobileDraftDescription'
import type { TaskRepeat } from './repeat'
import SmartDatePicker, { formatTime12, repeatShortLabel } from './SmartDatePicker'
import {
  findPriorityTrigger,
  findProjectMention,
  matchProjectMentions,
  moveDismissedDates,
  recognizeDates,
  recognizePriority,
  recognizeTags,
  recognizeTimes,
  removePriorityTrigger,
  removeProjectMention,
  taskTitle,
  type InputSpan,
  type ProjectMentionOption,
  type ScheduleMatch,
} from './smartInput'
import { useProjects } from './store'

/** Re-evaluate calendar phrases at local midnight and when returning to the app. */
function useToday() {
  const [current, setCurrent] = useState(today)
  useEffect(() => {
    let timer: ReturnType<typeof setTimeout>
    const refresh = () => {
      setCurrent(today())
      const next = calendarDate(today()).add({ days: 1 }).toZonedDateTime(displayZone())
      clearTimeout(timer)
      timer = setTimeout(refresh, next.epochMilliseconds - Date.now() + 50)
    }
    refresh()
    const unsubscribe = subscribeDisplayZone(refresh)
    document.addEventListener('visibilitychange', refresh)
    return () => {
      clearTimeout(timer)
      unsubscribe()
      document.removeEventListener('visibilitychange', refresh)
    }
  }, [])
  return current
}

export default function NewTask(props: {
  projectId: string | null
  disabled: boolean
  dueToday?: boolean
  tags?: string[]
}) {
  const app = useApp()
  return <NewTaskForm {...props} appearance={app.appearance} onAppearance={app.setAppearance} />
}

export function NewTaskForm({
  projectId,
  disabled,
  dueToday = false,
  defaultDue,
  tags = [],
  variant = 'inline',
  renderDatePicker,
  appearance,
  onAppearance,
  onCreated,
  onCancel,
  onOptionsOpenChange,
}: {
  projectId: string | null
  disabled: boolean
  dueToday?: boolean
  /** The day a new task falls on unless its text or picker says otherwise. */
  defaultDue?: string
  /** Tags every new task starts with, so a task added from a tag's page stays on it. */
  tags?: string[]
  /**
   * The phone sheet has a description and toolbar under the title. Its date picker
   * expands inside the sheet.
   */
  renderDatePicker?: (props: {
    date: string | null
    time: string | null
    endTime: string | null
    onChange: (next: { date: string | null; time: string | null; endTime?: string | null }) => void
  }) => ReactNode
  /** `quickAdd` starts as a compact spotlight row and expands its action bar on first keystroke. */
  variant?: 'inline' | 'quickAdd'
  appearance: Appearance
  onAppearance: (appearance: Appearance) => void
  onCreated?: (task: Task) => void
  onCancel?: () => void
  onOptionsOpenChange?: (open: boolean) => void
}) {
  const [draft, setDraft] = useState('')
  const [description, setDescription] = useState('')
  const [showDescription, setShowDescription] = useState(false)
  const [priority, setPriority] = useState<Priority | null>(null)
  const [repeat, setRepeat] = useState<TaskRepeat | null>(null)
  const [plusMenuOpen, setPlusMenuOpen] = useState(false)
  const [projectMenuOpen, setProjectMenuOpen] = useState(false)
  const [priorityMenuOpen, setPriorityMenuOpen] = useState(false)
  const priorityChip = useRef<HTMLButtonElement>(null)
  const projectChip = useRef<HTMLButtonElement>(null)
  const [priorityTriggerIndex, setPriorityTriggerIndex] = useState(0)
  const [dismissedPriorityStart, setDismissedPriorityStart] = useState<number | null>(null)
  const descriptionInput = useRef<HTMLInputElement>(null)
  const sheetDescription = useRef<HTMLTextAreaElement>(null)
  const [caret, setCaret] = useState(-1)
  const [focused, setFocused] = useState(false)
  const [selectedProject, setSelectedProject] = useState<{ id: string | null } | null>(null)
  const [mentionIndex, setMentionIndex] = useState(0)
  const [dismissedMentionStart, setDismissedMentionStart] = useState<number | null>(null)
  const [dismissed, setDismissed] = useState<InputSpan[]>([])
  const [explicit, setExplicit] = useState<{
    date: string | null
    time: string | null
    endTime?: string | null
  } | null>(null)
  const { projects } = useProjects(true)
  const enabled = appearance.smartTaskDates
  const keepDateWords = appearance.keepTaskDateWords
  const [open, setOpen] = useState(false)
  const [error, setError] = useState('')
  const [saving, setSaving] = useState(false)
  const [offset, setOffset] = useState<'' | 'earlier' | 'later'>('')
  const input = useRef<HTMLInputElement>(null)
  const mirror = useRef<HTMLDivElement>(null)
  // Touch keyboards compose every word, and Enter ends the word, so only desktop IMEs hold Enter.
  const composing = useRef(false)
  const imeComposing = () => !platform.mobile && composing.current
  const id = useId()
  const current = useToday()
  const mentionTrigger =
    focused && !disabled && !saving && caret >= 0 ? findProjectMention(draft, caret) : null
  const mentionCandidates =
    mentionTrigger && mentionTrigger.start !== dismissedMentionStart
      ? matchProjectMentions(mentionTrigger.query, projects)
      : []
  const mentionOpen = mentionCandidates.length > 0
  const activeMention = Math.min(mentionIndex, Math.max(0, mentionCandidates.length - 1))
  const priorityTrigger =
    focused && !disabled && !saving && caret >= 0 && !mentionOpen
      ? findPriorityTrigger(draft, caret)
      : null
  const priorityTriggerOpen =
    !!priorityTrigger && priorityTrigger.start !== dismissedPriorityStart
  const priorityLevels: Priority[] = [3, 2, 1, 0]
  const activePriorityOption = priorityTriggerOpen
    ? Math.min(priorityTriggerIndex, priorityLevels.length - 1)
    : 0
  const pickedOption: ProjectMentionOption | null = (() => {
    if (!selectedProject) return null
    if (selectedProject.id === null) return { id: null, name: 'Inbox', project: null }
    const found = projects.find((p) => p.id === selectedProject.id && p.deletedAt === null)
    return found ? { id: found.id, name: found.name, project: found } : null
  })()
  useEffect(() => {
    onOptionsOpenChange?.(open || mentionOpen)
  }, [open, mentionOpen, onOptionsOpenChange])
  const setOptionsOpen = (next: boolean) => {
    setOpen(next)
  }
  const eligible = (candidate: InputSpan) =>
    !dismissed.some((item) => item.start === candidate.start && item.text === candidate.text)
  const automatic = enabled && explicit === null
  const allTags = enabled ? recognizeTags(draft) : []
  const tagMatches = allTags.filter(eligible)
  // "#today" is a tag, not a date; words inside an active "@project" query aren't dates either.
  const outsideTags = (candidate: InputSpan) =>
    !allTags.some((tag) => candidate.start < tag.end && tag.start < candidate.end) &&
    !(
      mentionOpen &&
      mentionTrigger &&
      candidate.start < mentionTrigger.end &&
      mentionTrigger.start < candidate.end
    )
  const dateMatch = automatic
    ? recognizeDates(draft, current).filter(eligible).filter(outsideTags).at(-1)
    : undefined
  const timeMatch = automatic
    ? recognizeTimes(draft).filter(eligible).filter(outsideTags).at(-1)
    : undefined
  const scheduleMatches = [dateMatch, timeMatch].filter((match): match is ScheduleMatch => !!match)
  const rawPriorityMatch = recognizePriority(draft)
  const priorityMatch =
    rawPriorityMatch &&
    !dismissed.some(
      (item) => item.start === rawPriorityMatch.start && item.end === rawPriorityMatch.end,
    )
      ? rawPriorityMatch
      : null
  const explicitOrParsedPriority: Priority | null = priority ?? priorityMatch?.priority ?? null
  const effectivePriority: Priority = explicitOrParsedPriority ?? appearance.defaultTaskPriority
  const matches: InputSpan[] = [
    ...scheduleMatches,
    ...tagMatches,
    ...(priorityMatch ? [priorityMatch] : []),
  ].sort((a, b) => a.start - b.start)
  const defaultDueDate = (() => {
    if (dueToday) return current
    if (defaultDue) return defaultDue
    switch (appearance.defaultTaskDate) {
      case 'today':
        return current
      case 'tomorrow':
        return addDays(current, 1)
      case 'nextWeek':
        return addDays(current, 8 - calendarDate(current).dayOfWeek)
      default:
        return null
    }
  })()
  const dueDate = explicit
    ? explicit.date
    : (dateMatch?.date ?? (timeMatch ? current : defaultDueDate))
  const dueTime = dueDate ? (explicit ? explicit.time : (timeMatch?.time ?? null)) : null
  const dayLabel = dueDate
    ? daysBetween(current, dueDate) === 0
      ? 'Today'
      : daysBetween(current, dueDate) === 1
        ? 'Tomorrow'
        : formatDate(dueDate, current)
    : 'No due date'
  const endTime = dueTime ? (explicit ? explicit.endTime : timeMatch?.endTime) : null
  const nextDay = endTime && dueTime && endTime < dueTime
  const label = `${dayLabel}${dueTime ? `, ${dueTime}${endTime ? ` to ${endTime}${nextDay ? ' next day' : ''}` : ''}` : ''}`
  const prefix = dueTime ? 'Schedule' : 'Due'
  const spanKey = matches.map((match) => `${match.start}:${match.end}`).join(',')
  const placeholder = dueToday ? 'New task due today' : 'New task'
  const syncScroll = () => {
    if (mirror.current && input.current)
      mirror.current.style.transform = `translateX(${-input.current.scrollLeft}px)`
  }
  useLayoutEffect(syncScroll, [draft, spanKey])

  const reset = () => {
    setDraft('')
    setDescription('')
    setShowDescription(false)
    setPriority(null)
    setRepeat(null)
    setCaret(-1)
    setSelectedProject(null)
    setMentionIndex(0)
    setDismissedMentionStart(null)
    setPriorityTriggerIndex(0)
    setDismissedPriorityStart(null)
    setDismissed([])
    setExplicit(null)
    setOffset('')
    setError('')
    if (sheet) setOpen(false)
  }
  const formatDateToken = (iso: string) => {
    const [y, m, d] = iso.split('-').map(Number)
    const dt = new Date(y, m - 1, d)
    const mon = dt.toLocaleDateString('en-US', { month: 'short' })
    return `${d} ${mon}`
  }
  const setScheduleWithToken = (next: {
    date: string | null
    time: string | null
    endTime?: string | null
  }) => {
    let nextText = draft
    let nextCaret = caret >= 0 ? caret : draft.length

    if (next.date) {
      const token = formatDateToken(next.date)
      if (dateMatch) {
        nextText = `${draft.slice(0, dateMatch.start)}${token}${draft.slice(dateMatch.end)}`
        nextCaret = dateMatch.start + token.length
      } else {
        const sep = draft.length === 0 || /\s$/.test(draft) ? '' : ' '
        nextText = `${draft}${sep}${token} `
        nextCaret = nextText.length
      }
      setDismissed((items) => moveDismissedDates(draft, nextText, items))
      setDraft(nextText)
      setCaret(nextCaret)
      // If a time was also chosen explicitly, keep explicit; otherwise let smart recognition drive the highlighted date token.
      setExplicit(next.time ? next : null)
    } else {
      if (scheduleMatches.length) {
        let stripped = draft
        for (const span of [...scheduleMatches].sort((a, b) => b.start - a.start)) {
          stripped = removePriorityTrigger(stripped, { start: span.start, end: span.end }).text
        }
        nextText = stripped
        nextCaret = stripped.length
        setDismissed((items) => moveDismissedDates(draft, nextText, items))
        setDraft(nextText)
        setCaret(nextCaret)
      }
      setExplicit({ date: null, time: null })
      setRepeat(null)
    }

    requestAnimationFrame(() => {
      if (input.current) {
        input.current.focus()
        input.current.setSelectionRange(nextCaret, nextCaret)
        syncScroll()
      }
    })
  }
  const setPriorityWithToken = (level: Priority, trigger?: { start: number; end: number }) => {
    const digit = level > 0 ? 4 - level : null
    let nextText = draft
    let nextCaret = caret >= 0 ? caret : draft.length

    if (trigger) {
      if (digit) {
        const token = `!!${digit}`
        const before = draft.slice(0, trigger.start)
        const after = draft.slice(trigger.end)
        const padAfter = after.length === 0 || !/^\s/.test(after) ? ' ' : ''
        nextText = `${before}${token}${padAfter}${after}`
        nextCaret = before.length + token.length + padAfter.length
      } else {
        const removed = removePriorityTrigger(draft, trigger)
        nextText = removed.text
        nextCaret = removed.caret
      }
    } else if (priorityMatch) {
      if (digit) {
        const token = `!!${digit}`
        nextText = `${draft.slice(0, priorityMatch.start)}${token}${draft.slice(priorityMatch.end)}`
        nextCaret = priorityMatch.start + token.length
      } else {
        const removed = removePriorityTrigger(draft, {
          start: priorityMatch.start,
          end: priorityMatch.end,
        })
        nextText = removed.text
        nextCaret = removed.caret
      }
    } else if (digit) {
      const token = `!!${digit}`
      const sep = draft.length === 0 || /\s$/.test(draft) ? '' : ' '
      nextText = `${draft}${sep}${token} `
      nextCaret = nextText.length
    }

    setDismissed((items) => moveDismissedDates(draft, nextText, items))
    setDraft(nextText)
    setCaret(nextCaret)
    setPriority(digit ? null : 0)
    setDismissedPriorityStart(null)
    setPriorityTriggerIndex(0)
    requestAnimationFrame(() => {
      if (input.current) {
        input.current.focus()
        input.current.setSelectionRange(nextCaret, nextCaret)
        syncScroll()
      }
    })
  }
  const pickPriorityFromTrigger = (level: Priority) => {
    if (!priorityTrigger) return
    setPriorityWithToken(level, priorityTrigger)
  }
  const pickProject = (option: ProjectMentionOption) => {
    if (!mentionTrigger) return
    const next = removeProjectMention(draft, mentionTrigger)
    setDismissed((items) => moveDismissedDates(draft, next.text, items))
    setDraft(next.text)
    setCaret(next.caret)
    setSelectedProject({ id: option.id })
    setDismissedMentionStart(null)
    setMentionIndex(0)
    requestAnimationFrame(() => {
      if (input.current) {
        input.current.focus()
        input.current.setSelectionRange(next.caret, next.caret)
        syncScroll()
      }
    })
  }
  const readCaret = (element: HTMLInputElement) =>
    element.selectionStart !== null && element.selectionStart === element.selectionEnd
      ? element.selectionStart
      : -1
  const cancelMatch = (match?: InputSpan) => {
    setDismissed((items) => [...items, ...(match ? [match] : matches)])
    input.current?.focus()
  }

  const quickAdd = variant === 'quickAdd'
  const sheet = !!renderDatePicker
  const expanded =
    quickAdd && (draft.length > 0 || showDescription || (explicitOrParsedPriority ?? 0) > 0)
  const liveProjects = projects.filter((p) => p.deletedAt === null)
  const defaultProject =
    projectId === null && appearance.defaultTaskProjectId
      ? (liveProjects.find((p) => p.id === appearance.defaultTaskProjectId) ?? null)
      : null
  const destinationOption =
    pickedOption ??
    (projectId
      ? (() => {
          const proj = liveProjects.find((p) => p.id === projectId)
          return proj ? { id: proj.id, name: proj.name, project: proj } : null
        })()
      : defaultProject
        ? { id: defaultProject.id, name: defaultProject.name, project: defaultProject }
        : null) ?? { id: null, name: 'Inbox', project: null }

  useEffect(() => {
    onOptionsOpenChange?.(
      open || plusMenuOpen || projectMenuOpen || priorityMenuOpen || priorityTriggerOpen,
    )
  }, [open, plusMenuOpen, projectMenuOpen, priorityMenuOpen, priorityTriggerOpen, onOptionsOpenChange])

  const openDescription = () => {
    setShowDescription(true)
    queueMicrotask(() => descriptionInput.current?.focus())
  }
  const insertTagPrefix = () => {
    setDraft((prev) => {
      if (sheet && /(?:^|\s)#$/.test(prev)) return prev
      return prev.length === 0 || prev.endsWith(' ') ? `${prev}#` : `${prev} #`
    })
    queueMicrotask(() => {
      const el = input.current
      if (!el) return
      el.focus()
      const end = el.value.length
      el.setSelectionRange(end, end)
    })
  }
  const priorityCode = (level: Priority) => `P${4 - level}`
  const renderPlusMenu = (inFooter: boolean) => (
    <Dropdown.Root
      open={plusMenuOpen && (inFooter ? expanded : !expanded)}
      onOpenChange={(next) => setPlusMenuOpen(next)}
    >
      <Dropdown.Trigger asChild>
        <button
          type="button"
          className="quick-add-plus-chip quick-add-plus-btn"
          aria-label="Add task details"
          disabled={disabled || saving}
        >
          <Plus aria-hidden="true" />
        </button>
      </Dropdown.Trigger>
      <Dropdown.Portal>
        <Dropdown.Content
          className="menu quick-add-plus-menu"
          align="start"
          sideOffset={6}
          collisionPadding={8}
        >
          <Dropdown.Item className="menu-item" onSelect={openDescription}>
            <AlignLeft className="menu-icon" aria-hidden="true" />
            <span className="menu-text">Description</span>
            <kbd className="menu-shortcut" aria-hidden="true">
              ↓
            </kbd>
          </Dropdown.Item>
          <Dropdown.Sub>
            <Dropdown.SubTrigger className="menu-item">
              <Flag className="menu-icon" aria-hidden="true" filled={effectivePriority > 0} />
              <span className="menu-text">Priority</span>
              <kbd className="menu-shortcut" aria-hidden="true">
                !!
              </kbd>
              <ChevronRight className="menu-icon account-sub-chevron" aria-hidden="true" />
            </Dropdown.SubTrigger>
            <Dropdown.Portal>
              <Dropdown.SubContent className="menu" sideOffset={6} collisionPadding={8}>
                {priorityLevels.map((level) => (
                  <Dropdown.Item
                    key={level}
                    className="menu-item"
                    onSelect={() => setPriorityWithToken(level)}
                  >
                    <Flag
                      className="menu-icon quick-add-priority-flag"
                      data-priority={level}
                      filled={level > 0}
                      aria-hidden="true"
                    />
                    <span className="menu-text">
                      {priorityCode(level)} · {priorities[level].label}
                    </span>
                    <kbd className="menu-shortcut" aria-hidden="true">
                      !!{4 - level}
                    </kbd>
                  </Dropdown.Item>
                ))}
              </Dropdown.SubContent>
            </Dropdown.Portal>
          </Dropdown.Sub>
          <Dropdown.Item className="menu-item" onSelect={insertTagPrefix}>
            <Hash className="menu-icon" aria-hidden="true" />
            <span className="menu-text">Tags</span>
            <kbd className="menu-shortcut" aria-hidden="true">
              #
            </kbd>
          </Dropdown.Item>
          <Dropdown.Sub>
            <Dropdown.SubTrigger className="menu-item">
              <Inbox className="menu-icon" aria-hidden="true" />
              <span className="menu-text">Project</span>
              <kbd className="menu-shortcut" aria-hidden="true">
                @
              </kbd>
              <ChevronRight className="menu-icon account-sub-chevron" aria-hidden="true" />
            </Dropdown.SubTrigger>
            <Dropdown.Portal>
              <Dropdown.SubContent className="menu" sideOffset={6} collisionPadding={8}>
                <Dropdown.Item
                  className="menu-item"
                  onSelect={() => setSelectedProject({ id: null })}
                >
                  <Inbox className="menu-icon" aria-hidden="true" />
                  <span className="menu-text">Inbox</span>
                </Dropdown.Item>
                {liveProjects.map((project) => (
                  <Dropdown.Item
                    key={project.id}
                    className="menu-item"
                    onSelect={() => setSelectedProject({ id: project.id })}
                  >
                    <span className="menu-icon" aria-hidden="true">
                      <ProjectRing project={project} ratio={null} />
                    </span>
                    <span className="menu-text">{project.name}</span>
                  </Dropdown.Item>
                ))}
              </Dropdown.SubContent>
            </Dropdown.Portal>
          </Dropdown.Sub>
          <Dropdown.Item
            className="menu-item"
            onSelect={() => {
              setOpen(true)
            }}
          >
            <Calendar className="menu-icon" aria-hidden="true" />
            <span className="menu-text">Date &amp; time</span>
          </Dropdown.Item>
        </Dropdown.Content>
      </Dropdown.Portal>
    </Dropdown.Root>
  )

  return (
    <form
      className={`new-task${quickAdd ? ' new-task--quick-add' : ''}${expanded ? ' is-expanded' : ''}`}
      data-expanded={expanded || undefined}
      onSubmit={async (event) => {
        event.preventDefault()
        if (disabled || saving || imeComposing() || !draft.trim()) return
        setError('')
        try {
          let schedule: TaskSchedule | null = null
          if (dueDate && dueTime) {
            const zone = displayZone()
            const start = resolveWallTime(dueDate, dueTime, zone, offset || undefined)
            if (endTime) {
              schedule = {
                kind: 'range',
                start,
                end: resolveWallTime(
                  endTime < dueTime ? addDays(dueDate, 1) : dueDate,
                  endTime,
                  zone,
                  offset || undefined,
                ),
                timeZone: zone,
              }
            } else if (appearance.defaultTaskDateMode === 'range') {
              schedule = {
                kind: 'range',
                start,
                end: start + (appearance.defaultTaskDuration || 60) * 60_000,
                timeZone: zone,
              }
            } else {
              schedule = { kind: 'point', start, timeZone: zone }
            }
          }
          setSaving(true)
          // Keeping date words never keeps a tag or priority token: they live on the task instead.
          const title = taskTitle(
            draft,
            keepDateWords
              ? [...tagMatches, ...(priorityMatch ? [priorityMatch] : [])]
              : matches,
          )
          const targetProjectId = pickedOption
            ? pickedOption.id
            : (projectId ?? defaultProject?.id ?? null)
          const defaultTag = appearance.defaultTaskTag.trim()
          const created = await createTaskConfirmed(targetProjectId, title, {
            description: description.trim(),
            priority: effectivePriority,
            repeat,
            tags: [
              ...new Set([
                ...tags,
                ...(defaultTag ? [defaultTag] : []),
                ...tagMatches.map((match) => match.tag),
              ]),
            ].slice(0, 20),
            dueDate: schedule ? null : dueDate,
            dueTime: null,
            schedule,
            dueLinked: !!schedule,
          })
          reset()
          onCreated?.(created)
        } catch (error) {
          setError(String(error))
        } finally {
          setSaving(false)
        }
      }}
    >
      {!quickAdd && <Plus aria-hidden="true" />}
      {quickAdd && <span className="quick-add-lead">{renderPlusMenu(false)}</span>}
      <Popover.Root open={mentionOpen || priorityTriggerOpen} modal={false}>
        <Popover.Anchor asChild>
          <div className="smart-task-field">
            <div className="smart-task-overlay" aria-hidden="true">
              <div className="smart-task-mirror" ref={mirror}>
                {matches.map((match, index) => (
                  <span key={`${match.start}:${match.text}`}>
                    {draft.slice(index ? matches[index - 1].end : 0, match.start)}
                    <button
                      type="button"
                      tabIndex={-1}
                      className="smart-task-match"
                      disabled={disabled || saving}
                      onMouseDown={(event) => event.preventDefault()}
                      onClick={() => cancelMatch(match)}
                    >
                      {match.text}
                    </button>
                  </span>
                ))}
                {draft.slice(matches.at(-1)?.end ?? 0)}
              </div>
            </div>
            <input
              ref={input}
              className="new-task-input"
              role="combobox"
              aria-label={placeholder}
              aria-describedby={`${id}-preview`}
              aria-autocomplete="list"
              aria-expanded={mentionOpen || priorityTriggerOpen}
              aria-controls={
                mentionOpen
                  ? `${id}-projects`
                  : priorityTriggerOpen
                    ? `${id}-priorities`
                    : undefined
              }
              aria-activedescendant={
                mentionOpen
                  ? `${id}-project-${activeMention}`
                  : priorityTriggerOpen
                    ? `${id}-priority-${activePriorityOption}`
                    : undefined
              }
              placeholder={
                quickAdd ? 'Add a task, e.g. Submit report by Friday' : placeholder
              }
              value={draft}
              maxLength={500}
              disabled={disabled}
              // Android closes the keyboard for a read-only field; the sheet ignores typing instead.
              readOnly={saving && !sheet}
              autoFocus={quickAdd || sheet}
              autoComplete="off"
              enterKeyHint="done"
              onFocus={(event) => {
                setFocused(true)
                setCaret(readCaret(event.currentTarget))
              }}
              onBlur={() => {
                setFocused(false)
              }}
              onScroll={syncScroll}
              onSelect={(event) => {
                syncScroll()
                setCaret(readCaret(event.currentTarget))
              }}
              onKeyUp={(event) => {
                syncScroll()
                setCaret(readCaret(event.currentTarget))
              }}
              onCompositionStart={() => {
                composing.current = true
              }}
              onCompositionEnd={() => {
                composing.current = false
              }}
              onChange={(event) => {
                if (saving) return
                const next = event.target.value
                setDismissed((items) => moveDismissedDates(draft, next, items))
                setDraft(next)
                setCaret(readCaret(event.target))
                setDismissedMentionStart(null)
                setMentionIndex(0)
                setDismissedPriorityStart(null)
                setPriorityTriggerIndex(0)
              }}
              onKeyDown={(event) => {
                if (saving) return
                // These menus keep focus in the title so Android keeps the keyboard.
                // Escape belongs to the menu and must never clear the draft underneath.
                if (sheet && (priorityMenuOpen || projectMenuOpen)) {
                  if (event.key === 'Enter') event.preventDefault()
                  return
                }
                if (
                  !platform.mobile &&
                  (event.nativeEvent.isComposing || composing.current || event.keyCode === 229)
                ) {
                  if (event.key === 'Enter') event.preventDefault()
                  return
                }
                if (priorityTriggerOpen) {
                  if (event.key === 'ArrowDown') {
                    event.preventDefault()
                    setPriorityTriggerIndex((index) => (index + 1) % priorityLevels.length)
                    return
                  }
                  if (event.key === 'ArrowUp') {
                    event.preventDefault()
                    setPriorityTriggerIndex(
                      (index) => (index - 1 + priorityLevels.length) % priorityLevels.length,
                    )
                    return
                  }
                  if (event.key === 'Enter' || event.key === 'Tab') {
                    event.preventDefault()
                    pickPriorityFromTrigger(priorityLevels[activePriorityOption])
                    return
                  }
                  if (event.key === 'Escape') {
                    event.preventDefault()
                    event.stopPropagation()
                    if (priorityTrigger) setDismissedPriorityStart(priorityTrigger.start)
                    return
                  }
                }
                if (mentionOpen) {
                  if (event.key === 'ArrowDown') {
                    event.preventDefault()
                    setMentionIndex((index) => (index + 1) % mentionCandidates.length)
                    return
                  }
                  if (event.key === 'ArrowUp') {
                    event.preventDefault()
                    setMentionIndex(
                      (index) => (index - 1 + mentionCandidates.length) % mentionCandidates.length,
                    )
                    return
                  }
                  if (event.key === 'Enter' || event.key === 'Tab') {
                    event.preventDefault()
                    pickProject(mentionCandidates[activeMention])
                    return
                  }
                  if (quickAdd && event.key === 'ArrowDown') {
                  event.preventDefault()
                  openDescription()
                  return
                }
                if (event.key === 'Escape') {
                    event.preventDefault()
                    event.stopPropagation()
                    if (mentionTrigger) setDismissedMentionStart(mentionTrigger.start)
                    return
                  }
                }
                if (sheet && event.key === 'ArrowDown' && !event.nativeEvent.isComposing) {
                  event.preventDefault()
                  sheetDescription.current?.focus()
                  return
                }
                if (quickAdd && event.key === 'ArrowDown') {
                  event.preventDefault()
                  openDescription()
                  return
                }
                if (event.key === 'Escape') {
                  event.preventDefault()
                  if (onCancel) {
                    event.stopPropagation()
                    onCancel()
                  } else reset()
                }
                if (matches.length && ['Backspace', 'Delete'].includes(event.key)) {
                  const { selectionStart: start, selectionEnd: end } = event.currentTarget
                  const match = matches.find(
                    (match) =>
                      (start === match.start && end === match.end) ||
                      (start === end &&
                        (event.key === 'Backspace' ? end === match.end : start === match.start)),
                  )
                  if (match) {
                    event.preventDefault()
                    cancelMatch(match)
                  }
                }
              }}
            />
          </div>
        </Popover.Anchor>
        <Popover.Portal>
          {mentionOpen ? (
            <Popover.Content
              id={`${id}-projects`}
              role="listbox"
              aria-label="Projects"
              className="menu smart-task-project-menu"
              side="bottom"
              align="start"
              sideOffset={6}
              collisionPadding={8}
              onOpenAutoFocus={(event) => event.preventDefault()}
              onCloseAutoFocus={(event) => event.preventDefault()}
            >
              {mentionCandidates.map((option, index) => (
                <button
                  key={option.id ?? 'inbox'}
                  id={`${id}-project-${index}`}
                  type="button"
                  role="option"
                  aria-selected={index === activeMention}
                  className="menu-item"
                  onMouseDown={(event) => event.preventDefault()}
                  onMouseEnter={() => setMentionIndex(index)}
                  onClick={() => pickProject(option)}
                >
                  {option.project ? (
                    <span className="menu-icon" aria-hidden="true">
                      <ProjectRing project={option.project} ratio={null} />
                    </span>
                  ) : (
                    <Inbox aria-hidden="true" className="ui-icon menu-icon" />
                  )}
                  <span className="menu-text">{option.name}</span>
                </button>
              ))}
            </Popover.Content>
          ) : (
            <Popover.Content
              id={`${id}-priorities`}
              role="listbox"
              aria-label="Priority"
              className="menu smart-task-project-menu"
              side="bottom"
              align="start"
              sideOffset={6}
              collisionPadding={8}
              onOpenAutoFocus={(event) => event.preventDefault()}
              onCloseAutoFocus={(event) => event.preventDefault()}
            >
              {priorityLevels.map((level, index) => (
                <button
                  key={level}
                  id={`${id}-priority-${index}`}
                  type="button"
                  role="option"
                  aria-selected={index === activePriorityOption}
                  className="menu-item"
                  onMouseDown={(event) => event.preventDefault()}
                  onMouseEnter={() => setPriorityTriggerIndex(index)}
                  onClick={() => pickPriorityFromTrigger(level)}
                >
                  <Flag
                    aria-hidden="true"
                    className="ui-icon menu-icon quick-add-priority-flag"
                    data-priority={level}
                    filled={level > 0}
                  />
                  <span className="menu-text">
                    {priorityCode(level)} · {priorities[level].label}
                  </span>
                  <kbd className="menu-shortcut" aria-hidden="true">
                    !!{4 - level}
                  </kbd>
                </button>
              ))}
            </Popover.Content>
          )}
        </Popover.Portal>
      </Popover.Root>
      <span className="sr-only" id={`${id}-preview`} role="status">
        {pickedOption ? `Project: ${pickedOption.name}. ` : ''}
        {`${prefix}: ${label}${dueDate ? ` (${dueDate})` : ''}.${dueTime ? ' Due day follows the schedule.' : ''}`}
        {matches.length > 0 &&
          ` Recognized ${matches.map((match) => `“${match.text}”`).join(' and ')}. ${keepDateWords ? 'Recognized words stay in the title.' : 'Recognized words are removed when added.'} Select recognized words and press Delete to keep them as text.`}
      </span>
      {quickAdd && (
        <div className="quick-add-inline-actions">
          {onCancel && (
            <button
              type="button"
              className="icon-btn quick-add-close"
              aria-label="Close quick add"
              disabled={saving}
              onClick={onCancel}
            >
              <X aria-hidden="true" />
            </button>
          )}
          <button
            type="submit"
            className="quick-add-submit"
            aria-label="Add task"
            disabled={disabled || saving || !draft.trim()}
          >
            <ArrowUp aria-hidden="true" />
          </button>
        </div>
      )}
      {quickAdd && showDescription && (
        <input
          ref={descriptionInput}
          className="quick-add-description"
          type="text"
          aria-label="Description"
          placeholder="Description"
          value={description}
          disabled={disabled || saving}
          onChange={(event) => setDescription(event.target.value)}
          onKeyDown={(event) => {
            if (event.key === 'ArrowUp') {
              event.preventDefault()
              input.current?.focus()
              return
            }
            if (event.key === 'Escape') {
              event.preventDefault()
              if (onCancel) {
                event.stopPropagation()
                onCancel()
              }
            }
          }}
        />
      )}
      {!quickAdd && !sheet && pickedOption && (
        <span className="smart-task-project">
          {pickedOption.project ? (
            <ProjectRing project={pickedOption.project} ratio={null} />
          ) : (
            <Inbox aria-hidden="true" />
          )}
          <span className="smart-task-project-name">{pickedOption.name}</span>
          <AppTooltip instant label="Clear project">
            <button
              type="button"
              className="icon-btn icon-btn-sm"
              aria-label={`Clear project ${pickedOption.name}`}
              disabled={disabled || saving}
              onClick={() => {
                setSelectedProject(null)
                input.current?.focus()
              }}
            >
              <X aria-hidden="true" />
            </button>
          </AppTooltip>
        </span>
      )}
      {sheet && (
        <MobileDraftDescription
          ref={sheetDescription}
          value={description}
          onChange={setDescription}
          disabled={disabled}
          saving={saving}
        />
      )}
      {sheet && (
        <div className="add-task-buttons">
          <div className="add-task-chips">
            <button
              type="button"
              className={`detail-chip is-date${dueDate ? ' is-set' : ''}`}
              aria-expanded={open}
              aria-label={`${prefix}: ${label}. Change date`}
              disabled={disabled || saving}
              onClick={() => {
                // The picker takes the keyboard's place.
                if (!open) {
                  input.current?.blur()
                  sheetDescription.current?.blur()
                }
                setOptionsOpen(!open)
              }}
            >
              <Calendar aria-hidden="true" />
              <span className="truncate">
                {dueDate
                  ? `${dayLabel}${dueTime ? ` · ${formatTime12(dueTime)}${endTime ? ` – ${formatTime12(endTime)}` : ''}` : ''}`
                  : 'Date'}
              </span>
            </button>
            <button
              type="button"
              className="detail-chip is-priority"
              data-priority={effectivePriority}
              aria-label={`Priority: ${priorities[effectivePriority].label}`}
              disabled={disabled || saving}
              ref={priorityChip}
              aria-haspopup="dialog"
              aria-expanded={priorityMenuOpen}
              onMouseDown={(event) => event.preventDefault()}
              onClick={() => setPriorityMenuOpen(true)}
            >
              <Flag aria-hidden="true" filled={effectivePriority > 0} />
            </button>
            {enabled && (
              <button
                type="button"
                className="detail-chip is-tag"
                aria-label="Add tag to title"
                disabled={disabled || saving || draft.length + (draft.endsWith(' ') ? 1 : 2) > 500}
                onMouseDown={(event) => event.preventDefault()}
                onClick={insertTagPrefix}
              >
                <Tag aria-hidden="true" />
              </button>
            )}
            {priorityMenuOpen && (
              <MobilePopup anchor={priorityChip} title="Priority" keepInput close={() => setPriorityMenuOpen(false)}>
                <div className="mobile-sheet-actions mobile-draft-choices">
                  {priorities.map(({ id, label }) => (
                    <PopupChoice key={id} selected={id === effectivePriority}
                      onClick={() => setPriority(id as Priority)}>
                      <Flag aria-hidden="true" filled={id > 0} data-priority={id} />
                      {label}
                    </PopupChoice>
                  ))}
                </div>
              </MobilePopup>
            )}
            <button
              ref={projectChip}
              type="button"
              className="detail-chip is-project"
              aria-label={`Project: ${destinationOption.name}`}
              aria-haspopup="dialog"
              aria-expanded={projectMenuOpen}
              disabled={disabled || saving}
              onMouseDown={(event) => event.preventDefault()}
              onClick={() => setProjectMenuOpen(true)}
            >
              {destinationOption.project ? (
                <ProjectRing project={destinationOption.project} ratio={null} />
              ) : (
                <Inbox aria-hidden="true" />
              )}
              <span className="truncate">{destinationOption.name}</span>
            </button>
            {projectMenuOpen && (
              <MobilePopup anchor={projectChip} title="Project" keepInput close={() => setProjectMenuOpen(false)}>
                <div className="mobile-sheet-actions mobile-draft-choices">
                  {[null, ...liveProjects].map((project) => (
                    <PopupChoice key={project?.id ?? 'inbox'}
                      selected={(project?.id ?? null) === destinationOption.id}
                      onClick={() => setSelectedProject({ id: project?.id ?? null })}>
                      {project ? (
                        <ProjectRing project={project} ratio={null} />
                      ) : (
                        <Inbox aria-hidden="true" />
                      )}
                      <span className="truncate">{project?.name ?? 'Inbox'}</span>
                    </PopupChoice>
                  ))}
                </div>
              </MobilePopup>
            )}
          </div>
          <button
            type="submit"
            className="add-task-submit"
            // Keep focus steady while the save is pending.
            onMouseDown={(event) => event.preventDefault()}
            aria-label="Add task"
            disabled={disabled || saving || !draft.trim()}
          >
            <ArrowUp aria-hidden="true" />
          </button>
        </div>
      )}
      {open &&
        renderDatePicker?.({
          date: dueDate,
          time: dueTime,
          endTime: endTime ?? null,
          onChange: setExplicit,
        })}
      {!sheet && (
      <div className={quickAdd ? 'quick-add-footer-wrap' : 'smart-task-date-inline-wrap'}>
        <div className={quickAdd ? 'quick-add-footer' : 'smart-task-date'}>
          {quickAdd && (
            <span className="quick-add-footer-pills">
              {renderPlusMenu(true)}
              <Dropdown.Root open={projectMenuOpen} onOpenChange={setProjectMenuOpen}>
                <Dropdown.Trigger asChild>
                  <button
                    type="button"
                    className="smart-task-project quick-add-pill"
                    aria-label={`Project: ${destinationOption.name}`}
                    disabled={disabled || saving}
                  >
                    {destinationOption.project ? (
                      <ProjectRing project={destinationOption.project} ratio={null} />
                    ) : (
                      <Inbox aria-hidden="true" />
                    )}
                    <span className="smart-task-project-name">{destinationOption.name}</span>
                  </button>
                </Dropdown.Trigger>
                <Dropdown.Portal>
                  <Dropdown.Content className="menu" align="start" sideOffset={6} collisionPadding={8}>
                    <Dropdown.Item
                      className="menu-item"
                      onSelect={() => setSelectedProject({ id: null })}
                    >
                      <Inbox className="menu-icon" aria-hidden="true" />
                      <span className="menu-text">Inbox</span>
                    </Dropdown.Item>
                    {liveProjects.map((project) => (
                      <Dropdown.Item
                        key={project.id}
                        className="menu-item"
                        onSelect={() => setSelectedProject({ id: project.id })}
                      >
                        <span className="menu-icon" aria-hidden="true">
                          <ProjectRing project={project} ratio={null} />
                        </span>
                        <span className="menu-text">{project.name}</span>
                      </Dropdown.Item>
                    ))}
                  </Dropdown.Content>
                </Dropdown.Portal>
              </Dropdown.Root>
            </span>
          )}
          <div className="smart-task-date">
            <div className={quickAdd && dueDate ? 'quick-add-pill-group is-date-active' : 'smart-task-date-inline-wrap'}>
            <Popover.Root open={open && !disabled} onOpenChange={setOptionsOpen}>
              <AppTooltip
                label={
                  dueDate ? `${prefix}: ${label}. Change date` : 'Set due date and smart input options'
                }
              >
                <Popover.Trigger asChild>
                  <button
                    type="button"
                    className={`btn btn-plain btn-sm smart-task-date-trigger${dueDate ? ' has-date' : ''}${quickAdd ? ' quick-add-pill' : ''}`}
                    aria-label={`${prefix}: ${label}. Change date`}
                    disabled={disabled || saving}
                  >
                    <Calendar aria-hidden="true" />
                    {(dueDate || quickAdd) && (
                      <span>
                        {dueDate ? label : 'Date'}
                        {repeat ? ` · ${repeatShortLabel(repeat)}` : ''}
                      </span>
                    )}
                  </button>
                </Popover.Trigger>
              </AppTooltip>
          <Popover.Portal>
            {quickAdd ? (
              <Popover.Content
                className="popover smart-date-popover"
                align="start"
                sideOffset={6}
                collisionPadding={8}
                aria-label="Task date and time"
              >
                <SmartDatePicker
                  current={current}
                  dueDate={dueDate}
                  dueTime={dueTime}
                  endTime={endTime ?? null}
                  repeat={repeat}
                  defaultDuration={appearance.defaultTaskDuration}
                  disabled={disabled || saving}
                  onScheduleChange={setScheduleWithToken}
                  onRepeatChange={setRepeat}
                  onClose={() => setOptionsOpen(false)}
                />
              </Popover.Content>
            ) : (
            <Popover.Content
              className="popover smart-date-popover"
              align="end"
              sideOffset={6}
              collisionPadding={8}
              aria-label="Task date and smart input"
            >
              <SmartDatePicker
                current={current}
                dueDate={dueDate}
                dueTime={dueTime}
                endTime={endTime ?? null}
                repeat={repeat}
                showRepeat={false}
                defaultDuration={appearance.defaultTaskDuration}
                disabled={disabled || saving}
                onScheduleChange={(next) => {
                  if (!disabled && !saving) setExplicit(next)
                }}
                onClose={() => setOptionsOpen(false)}
              />
              <div className="smart-date-inline-prefs">
                {explicit && (
                  <button
                    type="button"
                    className="btn-link"
                    disabled={disabled || saving}
                    onClick={() => {
                      setExplicit(null)
                      setDismissed([])
                    }}
                  >
                    Use date and time from text
                  </button>
                )}
                <label className="smart-task-option">
                  <input
                    type="checkbox"
                    checked={enabled}
                    disabled={disabled || saving}
                    onChange={(event) =>
                      onAppearance({ ...appearance, smartTaskDates: event.target.checked })
                    }
                  />
                  Recognize dates and times
                </label>
                <label className="smart-task-option">
                  <input
                    type="checkbox"
                    checked={keepDateWords}
                    disabled={disabled || !enabled}
                    onChange={(event) =>
                      onAppearance({ ...appearance, keepTaskDateWords: event.target.checked })
                    }
                  />
                  Keep recognized words in title
                </label>
              </div>
            </Popover.Content>
            )}
          </Popover.Portal>
        </Popover.Root>
        {quickAdd && dueDate && (
          <AppTooltip instant label="Clear due date">
            <button
              type="button"
              className="quick-add-pill-clear"
              aria-label="Clear due date"
              disabled={disabled || saving}
              onClick={() => setScheduleWithToken({ date: null, time: null })}
            >
              <X aria-hidden="true" />
            </button>
          </AppTooltip>
        )}
        </div>
        {!quickAdd && matches.length > 0 && (
          <AppTooltip instant label="Cancel recognition and keep words">
            <button
              type="button"
              className="icon-btn icon-btn-sm"
              aria-label="Cancel schedule recognition"
              disabled={disabled || saving}
              onClick={() => cancelMatch()}
            >
              <X aria-hidden="true" />
            </button>
          </AppTooltip>
        )}
        {!quickAdd && !matches.length && dueDate && (
          <AppTooltip instant label="Clear due date">
            <button
              type="button"
              className="icon-btn icon-btn-sm"
              aria-label="Clear due date"
              disabled={disabled || saving}
              onClick={() => setExplicit({ date: null, time: null })}
            >
              <X aria-hidden="true" />
            </button>
          </AppTooltip>
        )}
        {quickAdd ? (
          effectivePriority > 0 ? (
            <div className="quick-add-pill-group is-priority-active" data-priority={effectivePriority}>
              <Dropdown.Root open={priorityMenuOpen} onOpenChange={setPriorityMenuOpen}>
                <Dropdown.Trigger asChild>
                  <button
                    type="button"
                    className="btn btn-plain btn-sm smart-task-priority quick-add-pill has-priority"
                    data-priority={effectivePriority}
                    aria-label={`Priority: ${priorities[effectivePriority].label}`}
                    disabled={disabled || saving}
                  >
                    <Flag
                      className="ui-icon quick-add-priority-flag"
                      data-priority={effectivePriority}
                      filled
                      aria-hidden="true"
                    />
                    <span>{priorityCode(effectivePriority)}</span>
                  </button>
                </Dropdown.Trigger>
                <Dropdown.Portal>
                  <Dropdown.Content className="menu" align="start" sideOffset={6} collisionPadding={8}>
                    {priorityLevels.map((level) => (
                      <Dropdown.Item
                        key={level}
                        className="menu-item"
                        onSelect={() => setPriorityWithToken(level)}
                      >
                        <Flag
                          className="menu-icon quick-add-priority-flag"
                          data-priority={level}
                          filled={level > 0}
                          aria-hidden="true"
                        />
                        <span className="menu-text">
                          {priorityCode(level)} · {priorities[level].label}
                        </span>
                        <kbd className="menu-shortcut" aria-hidden="true">
                          !!{4 - level}
                        </kbd>
                      </Dropdown.Item>
                    ))}
                  </Dropdown.Content>
                </Dropdown.Portal>
              </Dropdown.Root>
              <AppTooltip instant label="Remove priority">
                <button
                  type="button"
                  className="quick-add-pill-clear"
                  aria-label="Remove priority"
                  disabled={disabled || saving}
                  onClick={() => setPriorityWithToken(0)}
                >
                  <X aria-hidden="true" />
                </button>
              </AppTooltip>
            </div>
          ) : null
        ) : (
          <AppTooltip
            instant
            label={
              effectivePriority
                ? `Priority: ${priorities[effectivePriority].label} (click to cycle)`
                : 'Set priority'
            }
          >
            <button
              type="button"
              className={`btn btn-plain btn-sm smart-task-priority${effectivePriority ? ' has-priority' : ''}`}
              data-priority={effectivePriority}
              aria-label={`Priority: ${priorities[effectivePriority].label}`}
              disabled={disabled || saving}
              onClick={() => setPriorityMenuOpen(true)}
            >
              <Flag aria-hidden="true" />
              {effectivePriority > 0 && <span>{priorities[effectivePriority].label}</span>}
            </button>
          </AppTooltip>
        )}
          </div>
          {quickAdd && (
            <div className="quick-add-footer-actions">
              {onCancel && (
                <button
                  type="button"
                  className="icon-btn quick-add-close"
                  aria-label="Cancel quick add"
                  disabled={saving}
                  onClick={onCancel}
                >
                  <X aria-hidden="true" />
                </button>
              )}
              <button
                type="submit"
                className="quick-add-submit is-ready"
                aria-label="Add task"
                disabled={disabled || saving || !draft.trim()}
              >
                <ArrowUp aria-hidden="true" />
              </button>
            </div>
          )}
        </div>
      </div>
      )}
      {!quickAdd && !sheet && draft.trim() && (
        <button
          type="submit"
          className="btn btn-primary btn-sm new-task-submit"
          disabled={disabled || saving}
        >
          Add
        </button>
      )}
      {error && (
        <div className="smart-task-error">
          <p className="field-error" role="alert">
            {error}
          </p>
          {error.includes('occurs twice') && (
            <label className="field-label">
              Repeated time
              <ChoiceField<typeof offset>
                className="field"
                label="Repeated time"
                value={offset}
                options={[
                  { value: '', label: 'Choose offset' },
                  { value: 'earlier', label: 'Earlier offset' },
                  { value: 'later', label: 'Later offset' },
                ]}
                onChange={setOffset}
              />
            </label>
          )}
        </div>
      )}
    </form>
  )
}
