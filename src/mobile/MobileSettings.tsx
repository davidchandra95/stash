import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react'
import { invoke, isTauri } from '@tauri-apps/api/core'
import HeadingStyles from '../components/HeadingStyles'
import { CustomAccentOption, SurfaceColorOptions } from '../components/ColorSettings'
import ThemePresets from '../components/ThemePresets'
import {
  accentColors,
  accents,
  autoSyncIntervals,
  autoSyncLabel,
  colorModes,
  defaultAllDayReminderOptions,
  defaultTaskDateModes,
  defaultTaskDates,
  defaultTaskDurations,
  defaultTimedReminderOptions,
  newNoteTitles,
  interfaceThemes,
  surfaceColors,
  taskDurationLabel,
  themeAccents,
} from '../appearance'
import { notebookPath, orderedNotebooks } from '../notebooks'
import { fontFamily } from '../fonts'
import { priorities, taskTags } from '../projects/model'
import ReminderSettings from '../projects/ReminderSettings'
import { useProjects } from '../projects/store'
import {
  Bell,
  Flag,
  ChevronRight,
  Palette,
  PenLine,
  RefreshCw,
  Search,
  Settings2,
  Type,
  X,
  type IconComponent,
} from '../icons'
import {
  noteStatuses,
  type Appearance,
  type ColorMode,
  type InterfaceTheme,
  type MobileCheckboxSide,
} from '../model'
import { useReducedMotion } from '../motion'
import { noteListModes } from '../noteListPresentation'
import { library, useLibrarySelector } from '../storage/useLibrary'
import MobileSelect, { optionsFromLabels } from './MobileSelect'
import type { SettingsCategory } from './navigation'

/*
 * Mobile settings: the desktop Settings content (src/app/Settings.tsx) laid out as pages.
 * Desktop-only items are left out: translucent sidebar, writing width, the formatting toolbar
 * (always shown on mobile), cursor drawing (mobile uses the native caret) and shortcuts.
 */

const categories: { id: SettingsCategory; label: string; icon: IconComponent }[] = [
  { id: 'appearance', label: 'Appearance', icon: Palette },
  { id: 'typography', label: 'Typography', icon: Type },
  { id: 'editor', label: 'Editor', icon: PenLine },
  { id: 'defaults', label: 'Defaults', icon: Settings2 },
  { id: 'notifications', label: 'Notifications', icon: Bell },
  { id: 'sync', label: 'Sync', icon: RefreshCw },
]

// Android has no named Mac fonts; these presets resolve to its sans, serif and mono families.
const systemFonts = [
  { value: 'system', label: 'System sans' },
  { value: 'georgia', label: 'System serif' },
  { value: 'menlo', label: 'System monospace' },
]
const presetLabels: Record<string, string> = {
  helvetica: 'Helvetica Neue',
  avenir: 'Avenir Next',
  palatino: 'Palatino',
  'sf-mono': 'SF Mono',
  monaco: 'Monaco',
  courier: 'Courier New',
}

function Switch({
  label,
  checked,
  onChange,
}: {
  label: string
  checked: boolean
  onChange: (checked: boolean) => void
}) {
  return (
    <button
      type="button"
      role="switch"
      className="switch"
      aria-label={label}
      aria-checked={checked}
      onClick={() => onChange(!checked)}
    />
  )
}

function Row({
  label,
  description,
  children,
  stacked,
}: {
  label: string
  description?: ReactNode
  children: ReactNode
  stacked?: boolean
}) {
  return (
    <div className={`settings-row ${stacked ? 'is-stacked' : ''}`}>
      <span className="settings-label">
        {label}
        {description && <small>{description}</small>}
      </span>
      <span className="settings-control">{children}</span>
    </div>
  )
}

/** A slider row: the label and value on one line, a full-width track below. */
function SliderRow({
  label,
  value,
  min,
  max,
  step = 1,
  format,
  description,
  onChange,
}: {
  label: string
  value: number
  min: number
  max: number
  step?: number
  format: (value: number) => string
  description?: string
  onChange: (value: number) => void
}) {
  return (
    <div className="settings-row is-stacked">
      <span className="settings-label">
        <span className="settings-slider-label">
          {label}
          <output className="tabular">{format(value)}</output>
        </span>
        {description && <small>{description}</small>}
      </span>
      <input
        className="slider"
        type="range"
        aria-label={label}
        aria-valuetext={format(value)}
        min={min}
        max={max}
        step={step}
        value={value}
        onChange={(event) => onChange(Number(event.target.value))}
      />
    </div>
  )
}

type Item = {
  id: string
  category: SettingsCategory
  group: string
  search: string
  content: ReactNode
}

/** Installed font families, when the native app can list them. Android currently lists none. */
function useInstalledFonts() {
  const [installed, setInstalled] = useState<string[]>([])
  const [status, setStatus] = useState('')
  useEffect(() => {
    if (!isTauri()) return
    let cancelled = false
    invoke<string[]>('installed_fonts')
      .then((names) => {
        if (!cancelled) setInstalled([...new Set(names)].sort((a, b) => a.localeCompare(b)))
      })
      .catch((error) => {
        console.error('Could not load installed fonts', error)
        if (!cancelled)
          setStatus('Couldn’t load this device’s fonts. Reopen Settings to try again.')
      })
    return () => {
      cancelled = true
    }
  }, [])
  return { installed, status }
}

export default function MobileSettings({
  value,
  onChange,
  category,
  onCategory,
  syncSettings,
  onSync,
  syncDisabled = false,
}: {
  value: Appearance
  onChange: (value: Appearance) => void
  /** The open category page; the category list when undefined. */
  category?: SettingsCategory
  onCategory: (category: SettingsCategory) => void
  syncSettings?: ReactNode
  onSync?: () => void
  syncDisabled?: boolean
}) {
  const [query, setQuery] = useState('')
  const page = useRef<HTMLDivElement>(null)
  const reducedMotion = useReducedMotion()
  const fonts = useInstalledFonts()
  const listMode = useLibrarySelector((state) => state.workspace?.noteListMode ?? 'compact')
  const syncStatus = useLibrarySelector((state) => state.syncStatus)
  const syncing = useLibrarySelector((state) => state.syncing)
  const notebooks = useLibrarySelector((state) => state.notebooks)
  const notes = useLibrarySelector((state) => state.notes)
  const { projects, tasks } = useProjects(true)
  const liveProjects = projects.filter((p) => p.deletedAt === null)
  const defaultTaskProjectId = liveProjects.some((p) => p.id === value.defaultTaskProjectId)
    ? value.defaultTaskProjectId
    : ''
  const availableTaskTags = [
    ...new Set([...taskTags(tasks), ...(value.defaultTaskTag ? [value.defaultTaskTag] : [])]),
  ].sort((a, b) => a.localeCompare(b))
  const availableNoteTags = [
    ...new Set([
      ...notes.flatMap((n) => (n.trashed ? [] : n.tags)),
      ...(value.defaultNoteTag ? [value.defaultNoteTag] : []),
    ]),
  ].sort((a, b) => a.localeCompare(b))
  const defaultNotebookId = notebooks.some((book) => book.id === value.defaultNotebookId)
    ? value.defaultNotebookId
    : ''
  useLayoutEffect(() => {
    if (page.current) page.current.scrollTop = 0
  }, [category, query])

  const set = <K extends keyof Appearance>(key: K, next: Appearance[K]) =>
    onChange({ ...value, [key]: next })
  const fontSelect = (label: string, key: 'noteFont' | 'titleFont' | 'codeFont') => {
    const current = value[key]
    const installed = fonts.installed.map((name) => ({
      value: `font:${name}`,
      label: name,
      group: 'Installed',
    }))
    // Keep a font chosen elsewhere selectable instead of showing the wrong choice.
    const known = [...systemFonts, ...installed].some((option) => option.value === current)
    const extra = known
      ? []
      : [
          {
            value: current,
            label: current.startsWith('font:')
              ? current.slice(5)
              : (presetLabels[current] ?? current),
          },
        ]
    return (
      <MobileSelect
        label={label}
        value={current}
        options={[...systemFonts, ...extra, ...installed]}
        onChange={(font) => set(key, font)}
      />
    )
  }

  const themeAccent = themeAccents[value.interfaceTheme]
  const items: Item[] = [
    {
      id: 'theme-presets',
      category: 'appearance',
      group: '',
      search: 'Theme presets preset look save custom calm ocean sunset paper midnight studio',
      content: <ThemePresets value={value} onChange={onChange} />,
    },
    {
      id: 'interface-theme',
      category: 'appearance',
      group: '',
      search: 'Theme interface style native workspace studio indigo warm stone bordered',
      content: (
        <Row label="Theme" stacked>
          <span className="segmented" role="radiogroup" aria-label="Theme">
            {(Object.keys(interfaceThemes) as InterfaceTheme[]).map((theme) => (
              <button
                key={theme}
                type="button"
                role="radio"
                aria-checked={value.interfaceTheme === theme}
                onClick={() => set('interfaceTheme', theme)}
              >
                {interfaceThemes[theme]}
              </button>
            ))}
          </span>
        </Row>
      ),
    },
    {
      id: 'color-mode',
      category: 'appearance',
      group: '',
      search: 'Appearance color mode light sepia dark auto system theme',
      content: (
        <Row label="Appearance" stacked>
          <span className="mode-options" role="radiogroup" aria-label="Appearance">
            {(Object.keys(colorModes) as ColorMode[]).map((mode) => (
              <button
                key={mode}
                type="button"
                role="radio"
                aria-checked={value.colorMode === mode}
                className="mode-option"
                onClick={() => set('colorMode', mode)}
              >
                <span className={`mode-preview is-${mode}`} aria-hidden="true">
                  <i />
                </span>
                {colorModes[mode]}
              </button>
            ))}
          </span>
        </Row>
      ),
    },
    {
      id: 'accent',
      category: 'appearance',
      group: '',
      search:
        'Accent color highlight selection blue indigo purple pink red orange yellow green teal graphite custom picker',
      content: (
        <Row label="Accent color" stacked>
          {/* Android doesn't report an accent color, so the automatic choice shows as Blue
              unless the theme brings its own accent. */}
          <span className="accent-options" role="radiogroup" aria-label="Accent color">
            {themeAccent && (
              <button
                type="button"
                role="radio"
                className="accent-option"
                aria-label="Theme accent"
                aria-checked={value.accent === 'system'}
                style={{ '--swatch': themeAccent.light } as React.CSSProperties}
                onClick={() => set('accent', 'system')}
              />
            )}
            {accentColors.map((accent) => (
              <button
                key={accent}
                type="button"
                role="radio"
                className="accent-option"
                aria-label={accents[accent].label}
                aria-checked={
                  value.accent === accent ||
                  (!themeAccent && accent === 'blue' && value.accent === 'system')
                }
                style={{ '--swatch': accents[accent].light } as React.CSSProperties}
                onClick={() => set('accent', accent)}
              />
            ))}
            <CustomAccentOption value={value} onChange={onChange} />
          </span>
        </Row>
      ),
    },
    {
      id: 'surface-color',
      category: 'appearance',
      group: '',
      search: 'Surface color tint tinted vivid neutral colorful background window',
      content: (
        <Row
          label="Surface color"
          stacked
          description={surfaceColors[value.surfaceColor].description}
        >
          <SurfaceColorOptions value={value} onChange={onChange} />
        </Row>
      ),
    },
    {
      id: 'note-list',
      category: 'appearance',
      group: 'Lists',
      search: 'Note list compact preview text line',
      content: (
        <Row label="Note list" description="Preview adds a line of note text">
          <MobileSelect
            label="Note list"
            value={listMode}
            options={optionsFromLabels(noteListModes)}
            onChange={(next) => library.setNoteListMode(next)}
          />
        </Row>
      ),
    },
    {
      id: 'sidebar-counts',
      category: 'appearance',
      group: 'Lists',
      search: 'Show note counts navigation lists sidebar numbers',
      content: (
        <Row label="Show note counts in navigation">
          <Switch
            label="Show note counts in navigation"
            checked={value.sidebarCounts}
            onChange={(checked) => set('sidebarCounts', checked)}
          />
        </Row>
      ),
    },
    {
      id: 'checkbox-side',
      category: 'appearance',
      group: 'Lists',
      search: 'Checkbox side left right handed tasks subtasks checklist thumb',
      content: (
        <Row label="Checkbox side" description="On tasks and subtasks">
          <MobileSelect
            label="Checkbox side"
            value={value.mobileCheckboxSide}
            options={optionsFromLabels<MobileCheckboxSide>({ right: 'Right', left: 'Left' })}
            onChange={(next) => set('mobileCheckboxSide', next)}
          />
        </Row>
      ),
    },
    {
      id: 'animations',
      category: 'appearance',
      group: 'Motion',
      search: 'Animations motion sheets menus scrolling reduce motion',
      content: (
        <Row
          label="Animations"
          description={
            reducedMotion
              ? 'Off while this device reduces motion'
              : 'Page transitions, taps, sheets, and menus'
          }
        >
          <Switch
            label="Animations"
            checked={value.animationsEnabled}
            onChange={(checked) => set('animationsEnabled', checked)}
          />
        </Row>
      ),
    },
    {
      id: 'note-font',
      category: 'typography',
      group: 'Fonts',
      search: 'Note font body text content typeface',
      content: <Row label="Note text">{fontSelect('Note font', 'noteFont')}</Row>,
    },
    {
      id: 'title-font',
      category: 'typography',
      group: 'Fonts',
      search: 'Note title font heading typeface',
      content: <Row label="Note titles">{fontSelect('Note title font', 'titleFont')}</Row>,
    },
    {
      id: 'code-font',
      category: 'typography',
      group: 'Fonts',
      search: 'Code font monospace code blocks inline code',
      content: <Row label="Code">{fontSelect('Code font', 'codeFont')}</Row>,
    },
    {
      id: 'note-size',
      category: 'typography',
      group: 'Fonts',
      search: 'Note font size text size',
      content: (
        <SliderRow
          label="Text size"
          value={value.size}
          min={13}
          max={23}
          format={(size) => `${size} px`}
          onChange={(size) => set('size', size)}
        />
      ),
    },
    {
      id: 'font-preview',
      category: 'typography',
      group: 'Fonts',
      search: 'Font preview',
      content: (
        <div className="font-preview" aria-label="Preview">
          <strong style={{ fontFamily: fontFamily(value.titleFont) }}>
            A little room to think
          </strong>
          <span style={{ fontFamily: fontFamily(value.noteFont), fontSize: value.size }}>
            Keep the tools quiet. Give the ideas room.
          </span>
          <code style={{ fontFamily: fontFamily(value.codeFont) }}>const idea = 'small'</code>
          {fonts.status && (
            <small className="field-error" role="alert">
              {fonts.status}
            </small>
          )}
        </div>
      ),
    },
    {
      id: 'heading-styles',
      category: 'typography',
      group: 'Headings',
      search: 'Heading styles H1 H2 H3 H4 H5 H6 font weight italic color',
      content: (
        <HeadingStyles
          styles={value.headingStyles}
          noteFont={value.noteFont}
          installed={fonts.installed}
          mobile
          onChange={(headingStyles) => set('headingStyles', headingStyles)}
        />
      ),
    },
    {
      id: 'line-spacing',
      category: 'editor',
      group: 'Writing',
      search: 'Line spacing line height',
      content: (
        <SliderRow
          label="Line spacing"
          value={value.lineSpacing}
          min={0.5}
          max={2.5}
          step={0.1}
          format={(spacing) => `${spacing.toFixed(1)}×`}
          onChange={(spacing) => set('lineSpacing', spacing)}
        />
      ),
    },
    {
      id: 'paragraph-spacing',
      category: 'editor',
      group: 'Writing',
      search: 'Paragraph spacing',
      content: (
        <SliderRow
          label="Paragraph spacing"
          value={value.paragraphSpacing}
          min={0}
          max={32}
          format={(spacing) => `${spacing} px`}
          onChange={(spacing) => set('paragraphSpacing', spacing)}
        />
      ),
    },
    {
      id: 'list-spacing',
      category: 'editor',
      group: 'Writing',
      search: 'List item spacing bullets',
      content: (
        <SliderRow
          label="List item spacing"
          value={value.listItemSpacing}
          min={-8}
          max={32}
          format={(spacing) => `${spacing} px`}
          onChange={(spacing) => set('listItemSpacing', spacing)}
        />
      ),
    },
    {
      id: 'bottom-space',
      category: 'editor',
      group: 'Writing',
      search: 'Space at the bottom of the editor extra space below the note scrolling',
      content: (
        <SliderRow
          label="Space at the bottom of the editor"
          description="At least 112 px, so the last line can scroll above the keyboard"
          value={value.editorBottomSpace}
          min={0}
          max={400}
          step={8}
          format={(space) => `${space} px`}
          onChange={(space) => set('editorBottomSpace', space)}
        />
      ),
    },
    {
      id: 'spellcheck',
      category: 'editor',
      group: 'Writing',
      search: 'Check spelling spellcheck spell checker typos',
      content: (
        <Row label="Check spelling">
          <Switch
            label="Check spelling"
            checked={value.spellcheck}
            onChange={(checked) => set('spellcheck', checked)}
          />
        </Row>
      ),
    },
    {
      id: 'task-recognition',
      category: 'defaults',
      group: 'Task date & reminders',
      search: 'Recognize dates and times in tasks smart input',
      content: (
        <Row label="Recognize dates and times" description="Try typing tomorrow at 2pm">
          <Switch
            label="Recognize dates and times"
            checked={value.smartTaskDates}
            onChange={(checked) => set('smartTaskDates', checked)}
          />
        </Row>
      ),
    },
    {
      id: 'task-date-words',
      category: 'defaults',
      group: 'Task date & reminders',
      search: 'Keep recognized words in task title dates and times',
      content: (
        <Row label="Keep recognized words in title">
          <Switch
            label="Keep recognized words in title"
            checked={value.keepTaskDateWords}
            onChange={(checked) => set('keepTaskDateWords', checked)}
          />
        </Row>
      ),
    },
    {
      id: 'default-task-date',
      category: 'defaults',
      group: 'Task date & reminders',
      search: 'Default task date today tomorrow next week due date new tasks',
      content: (
        <Row
          label="Default date"
          description="Applied when no date is typed or implied by the view"
        >
          <MobileSelect
            label="Default task date"
            value={value.defaultTaskDate}
            options={optionsFromLabels(defaultTaskDates)}
            onChange={(next) => set('defaultTaskDate', next)}
          />
        </Row>
      ),
    },
    {
      id: 'default-task-date-mode',
      category: 'defaults',
      group: 'Task date & reminders',
      search: 'Default date mode duration range point schedule new tasks',
      content: (
        <Row
          label="Default date mode"
          description={
            value.defaultTaskDateMode === 'range'
              ? 'Set a start and end time'
              : 'Set a single due time'
          }
        >
          <MobileSelect
            label="Default task date mode"
            value={value.defaultTaskDateMode}
            options={optionsFromLabels(defaultTaskDateModes)}
            onChange={(next) => set('defaultTaskDateMode', next)}
          />
        </Row>
      ),
    },
    {
      id: 'default-task-duration',
      category: 'defaults',
      group: 'Task date & reminders',
      search: 'Default task duration length hours minutes calendar block',
      content: (
        <Row label="Default duration" description="For new time blocks">
          <MobileSelect
            label="Default task duration"
            value={value.defaultTaskDuration}
            options={defaultTaskDurations.map((value) => ({
              value,
              label: taskDurationLabel(value),
            }))}
            onChange={(next) => set('defaultTaskDuration', next)}
          />
        </Row>
      ),
    },
    {
      id: 'default-task-timed-reminder',
      category: 'defaults',
      group: 'Task date & reminders',
      search: 'Default reminders due time timed task notification alert',
      content: (
        <Row label="Timed task reminder">
          <MobileSelect
            label="Default reminders for timed tasks"
            value={value.defaultTaskTimedReminder}
            options={defaultTimedReminderOptions}
            onChange={(next) => set('defaultTaskTimedReminder', next)}
          />
        </Row>
      ),
    },
    {
      id: 'default-task-allday-reminder',
      category: 'defaults',
      group: 'Task date & reminders',
      search: 'Default reminders all day task morning notification alert',
      content: (
        <Row label="All-day reminder">
          <MobileSelect
            label="Default reminders for all-day tasks"
            value={value.defaultTaskAllDayReminder}
            options={defaultAllDayReminderOptions}
            onChange={(next) => set('defaultTaskAllDayReminder', next)}
          />
        </Row>
      ),
    },
    {
      id: 'default-task-priority',
      category: 'defaults',
      group: 'Task organization',
      search: 'Default task priority low medium high none new tasks',
      content: (
        <Row label="Default priority">
          <MobileSelect
            label="Default task priority"
            value={value.defaultTaskPriority}
            options={priorities.map(({ id, label }) => ({
              value: id,
              label,
              icon: <Flag aria-hidden="true" filled={id > 0} data-priority={id} />,
            }))}
            onChange={(next) => set('defaultTaskPriority', next)}
          />
        </Row>
      ),
    },
    {
      id: 'default-task-tag',
      category: 'defaults',
      group: 'Task organization',
      search: 'Default task tag label new tasks',
      content: (
        <Row label="Default tag">
          <MobileSelect
            label="Default task tag"
            value={value.defaultTaskTag}
            options={[
              { value: '', label: 'None' },
              ...availableTaskTags.map((tag) => ({ value: tag, label: '#' + tag })),
            ]}
            onChange={(next) => set('defaultTaskTag', next)}
          />
        </Row>
      ),
    },
    {
      id: 'default-task-project',
      category: 'defaults',
      group: 'Task organization',
      search: 'Default project list inbox new tasks location',
      content: (
        <Row label="Default project" description="Used outside a project view">
          <MobileSelect
            label="Default task project"
            value={defaultTaskProjectId}
            options={[
              { value: '', label: 'Inbox' },
              ...liveProjects.map(({ id, name }) => ({ value: id, label: name })),
            ]}
            onChange={(next) => set('defaultTaskProjectId', next)}
          />
        </Row>
      ),
    },
    {
      id: 'default-notebook',
      category: 'defaults',
      group: 'New notes',
      search: 'Default notebook new notes location uncategorized',
      content: (
        <Row label="Default notebook" description="Used outside a notebook view">
          <MobileSelect
            label="Default notebook"
            value={defaultNotebookId}
            options={[
              { value: '', label: 'None' },
              ...orderedNotebooks(notebooks).map((book) => ({
                value: book.id,
                label: notebookPath(book, notebooks),
              })),
            ]}
            onChange={(next) => set('defaultNotebookId', next)}
          />
        </Row>
      ),
    },
    {
      id: 'default-note-status',
      category: 'defaults',
      group: 'New notes',
      search: 'Default note status active on hold completed dropped new notes',
      content: (
        <Row label="Default status" description="Used outside a status view">
          <MobileSelect
            label="Default note status"
            value={value.defaultNoteStatus}
            options={[
              { value: '' as const, label: 'None' },
              ...noteStatuses.map(({ id, label }) => ({ value: id, label })),
            ]}
            onChange={(next) => set('defaultNoteStatus', next)}
          />
        </Row>
      ),
    },
    {
      id: 'default-note-tag',
      category: 'defaults',
      group: 'New notes',
      search: 'Default note tag label new notes',
      content: (
        <Row label="Default tag">
          <MobileSelect
            label="Default note tag"
            value={value.defaultNoteTag}
            options={[
              { value: '', label: 'None' },
              ...availableNoteTags.map((tag) => ({ value: tag, label: '#' + tag })),
            ]}
            onChange={(next) => set('defaultNoteTag', next)}
          />
        </Row>
      ),
    },
    {
      id: 'new-note-title',
      category: 'defaults',
      group: 'New notes',
      search: 'New note title first line name',
      content: (
        <Row
          label="Title"
          description={
            value.newNoteTitle === 'firstLine'
              ? 'Start typing in the note; its first line becomes the title'
              : 'Start in the title field'
          }
        >
          <MobileSelect
            label="New note title"
            value={value.newNoteTitle}
            options={optionsFromLabels(newNoteTitles)}
            onChange={(next) => set('newNoteTitle', next)}
          />
        </Row>
      ),
    },
    {
      id: 'task-reminders',
      category: 'notifications',
      group: '',
      search: 'Notifications task reminders permission allowed blocked snooze',
      content: <ReminderSettings />,
    },
    ...(syncSettings
      ? [
          {
            id: 'sync-status',
            category: 'sync' as const,
            group: 'Status',
            search: 'Sync now status last synced pending changes',
            content: (
              <>
                <Row
                  label={syncStatus?.configured ? 'Connected' : 'Not connected'}
                  description={
                    syncStatus?.configured
                      ? syncStatus.lastSuccess
                        ? `Last synced ${new Date(syncStatus.lastSuccess).toLocaleString()}${syncStatus.pending ? ` · ${syncStatus.pending} changes waiting` : ''}`
                        : 'Not synced yet'
                      : 'Add a server below to sync this library.'
                  }
                >
                  <button
                    type="button"
                    className="btn"
                    disabled={!syncStatus?.configured || syncing || syncDisabled}
                    onClick={onSync}
                  >
                    {syncing ? 'Syncing…' : 'Sync now'}
                  </button>
                </Row>
                {syncStatus?.warnings.map((warning) => (
                  <p key={warning} className="status-line" role="status">
                    {warning}
                  </p>
                ))}
              </>
            ),
          },
          {
            id: 'auto-sync',
            category: 'sync' as const,
            group: 'Status',
            search: 'Sync automatically auto sync interval minutes background',
            content: (
              <Row label="Sync automatically" description="Waits until you pause typing">
                <MobileSelect
                  label="Sync automatically"
                  value={value.autoSyncMinutes}
                  disabled={!syncStatus?.configured}
                  options={autoSyncIntervals.map((value) => ({
                    value,
                    label: autoSyncLabel(value),
                  }))}
                  onChange={(next) => set('autoSyncMinutes', next)}
                />
              </Row>
            ),
          },
          {
            id: 'sync-connection',
            category: 'sync' as const,
            group: 'Server',
            search: 'Sync connection sign in server URL username password device token Keystore',
            content: <div className="settings-form">{syncSettings}</div>,
          },
        ]
      : []),
  ]

  const search = query.trim().toLocaleLowerCase()
  const visible = items.filter((item) =>
    search ? item.search.toLocaleLowerCase().includes(search) : item.category === category,
  )
  const shown = categories.filter((cat) => visible.some((item) => item.category === cat.id))

  return (
    <div className="mobile-settings" ref={page}>
      {!category && (
        <label className="field-shell settings-search">
          <Search aria-hidden="true" />
          <input
            aria-label="Search settings"
            placeholder="Search"
            value={query}
            onChange={(event) => setQuery(event.target.value)}
          />
          {query && (
            <button
              type="button"
              className="icon-btn"
              aria-label="Clear settings search"
              onClick={() => setQuery('')}
            >
              <X aria-hidden="true" />
            </button>
          )}
        </label>
      )}
      {!category && !search ? (
        <nav aria-label="Settings categories" className="settings-group">
          {categories
            .filter((cat) => cat.id !== 'sync' || !!syncSettings)
            .map(({ id, label, icon: Icon }) => (
              <button
                key={id}
                className="settings-item mobile-settings-category"
                onClick={() => onCategory(id)}
              >
                <Icon className="settings-category-icon" aria-hidden="true" />
                <span className="settings-label">{label}</span>
                <ChevronRight aria-hidden="true" className="ui-icon mobile-chevron" />
              </button>
            ))}
        </nav>
      ) : (
        <div className="settings-content">
          {shown.map((cat) => (
            <section key={cat.id} aria-label={cat.label}>
              {search && <h2 className="settings-section-title">{cat.label}</h2>}
              {[
                ...new Set(
                  visible.filter((item) => item.category === cat.id).map((item) => item.group),
                ),
              ].map((group) => (
                <section key={group || 'main'} aria-label={group || cat.label}>
                  {group && <h3 className="settings-group-title">{group}</h3>}
                  <div className="settings-group">
                    {visible
                      .filter((item) => item.category === cat.id && item.group === group)
                      .map((item) => (
                        <div key={item.id} className="settings-item">
                          {item.content}
                        </div>
                      ))}
                  </div>
                </section>
              ))}
            </section>
          ))}
          {search && !visible.length && (
            <div className="settings-empty" role="status">
              <p>No results for “{query.trim()}”</p>
            </div>
          )}
        </div>
      )}
    </div>
  )
}
