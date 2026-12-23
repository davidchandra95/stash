import ModelSettings from '../dictation/ModelSettings'
import { supported as dictationSupported } from '../dictation/client'
import '../dictation/dictation.css'
import * as Dialog from '@radix-ui/react-dialog'
import { useEffect, useRef, useState, type ReactNode } from 'react'
import { invoke, isTauri } from '@tauri-apps/api/core'
import FontPicker from '../components/FontPicker'
import HeadingStyles from '../components/HeadingStyles'
import { CustomAccentOption, SurfaceColorOptions } from '../components/ColorSettings'
import ThemePresets from '../components/ThemePresets'
import {
  moveSection,
  notesViewItems,
  setSidebarItemHidden,
  sidebarSectionLabels,
  sidebarSections,
  taskViewItems,
  type SidebarItem,
  type SidebarSection,
} from '../sidebarLayout'
import KeyboardShortcuts from '../components/KeyboardShortcuts'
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
  densities,
  layoutNames,
  layouts,
  newNoteTitles,
  interfaceThemes,
  surfaceColors,
  taskDurationLabel,
  themeAccents,
  uiTextSizes,
} from '../appearance'
import { notebookPath, orderedNotebooks } from '../notebooks'
import { fontFamily } from '../fonts'
import { priorities, taskTags, type Priority } from '../projects/model'
import ReminderSettings from '../projects/ReminderSettings'
import { useProjects } from '../projects/store'
import {
  Bell,
  ChevronDown,
  ChevronUp,
  Keyboard,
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
  type DefaultTaskDate,
  type DefaultTaskDateMode,
  type Density,
  type UiTextSize,
  type InterfaceTheme,
  type NewNoteTitle,
  type NoteStatus,
} from '../model'
import { useMotionEnabled, useReducedMotion } from '../motion'
import { noteListModes, type NoteListMode } from '../noteListPresentation'
import { platform } from '../platform'
import { shortcutCommands } from '../shortcuts'
import { library, useLibrarySelector } from '../storage/useLibrary'

type Category =
  | 'appearance'
  | 'typography'
  | 'editor'
  | 'defaults'
  | 'notifications'
  | 'shortcuts'
  | 'sync'

const categories: { id: Category; label: string; icon: IconComponent }[] = [
  { id: 'appearance', label: 'Appearance', icon: Palette },
  { id: 'typography', label: 'Typography', icon: Type },
  { id: 'editor', label: 'Editor', icon: PenLine },
  { id: 'defaults', label: 'Defaults', icon: Settings2 },
  { id: 'notifications', label: 'Notifications', icon: Bell },
  { id: 'shortcuts', label: 'Shortcuts', icon: Keyboard },
  { id: 'sync', label: 'Sync', icon: RefreshCw },
]

function Switch({
  label,
  checked,
  disabled,
  onChange,
}: {
  label: string
  checked: boolean
  disabled?: boolean
  onChange: (checked: boolean) => void
}) {
  return (
    <button
      type="button"
      role="switch"
      className="switch"
      aria-label={label}
      aria-checked={checked}
      disabled={disabled}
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

function Slider({
  label,
  value,
  min,
  max,
  step = 1,
  format,
  onChange,
}: {
  label: string
  value: number
  min: number
  max: number
  step?: number
  format: (value: number) => string
  onChange: (value: number) => void
}) {
  return (
    <span className="settings-slider">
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
      <output className="tabular">{format(value)}</output>
    </span>
  )
}

type Item = {
  id: string
  category: Category
  group: string
  search: string
  content: ReactNode
}

function useInstalledFonts(open: boolean) {
  const [installed, setInstalled] = useState<string[]>([])
  const [status, setStatus] = useState('')
  useEffect(() => {
    if (!open) return
    let cancelled = false
    if (!isTauri()) {
      setStatus('Installed fonts are available in the Mac app.')
      return
    }
    setStatus('Loading installed fonts…')
    invoke<string[]>('installed_fonts')
      .then((names) => {
        if (cancelled) return
        const sorted = [...new Set(names)].sort((a, b) => a.localeCompare(b))
        setInstalled(sorted)
        setStatus(sorted.length ? '' : 'No installed fonts were found.')
      })
      .catch(() => {
        if (!cancelled) setStatus('Couldn’t load installed fonts. Reopen Settings to try again.')
      })
    return () => {
      cancelled = true
    }
  }, [open])
  return { installed, status }
}

const serifFonts = [
  { value: 'system', label: 'System' },
  { value: 'georgia', label: 'Georgia' },
  { value: 'palatino', label: 'Palatino' },
  { value: 'helvetica', label: 'Helvetica Neue' },
  { value: 'avenir', label: 'Avenir Next' },
]
const codeFonts = [
  { value: 'sf-mono', label: 'SF Mono' },
  { value: 'menlo', label: 'Menlo' },
  { value: 'monaco', label: 'Monaco' },
  { value: 'courier', label: 'Courier New' },
]

export default function Settings({
  open,
  onOpenChange,
  value,
  onChange,
  initialCategory = 'appearance',
  syncSettings,
  onSync,
}: {
  open: boolean
  onOpenChange: (open: boolean) => void
  value: Appearance
  onChange: (value: Appearance) => void
  initialCategory?: Category
  syncSettings?: ReactNode
  onSync: () => void
}) {
  const [category, setCategory] = useState<Category>('appearance')
  const [query, setQuery] = useState('')
  const [shortcutQuery, setShortcutQuery] = useState('')
  const content = useRef<HTMLDivElement>(null)
  const searchInput = useRef<HTMLInputElement>(null)
  const returnFocus = useRef<HTMLElement | null>(null)
  const panel = useRef<HTMLDivElement>(null)
  const [offset, setOffset] = useState({ x: 0, y: 0 })
  const drag = useRef<{
    pointer: number
    x: number
    y: number
    offset: { x: number; y: number }
    bounds: DOMRect
  } | null>(null)
  const motionActive = useMotionEnabled()
  const reducedMotion = useReducedMotion()
  const fonts = useInstalledFonts(open)
  const listMode = useLibrarySelector((state) => state.workspace?.noteListMode ?? 'compact')
  const syncStatus = useLibrarySelector((state) => state.syncStatus)
  const syncing = useLibrarySelector((state) => state.syncing)
  const notebooks = useLibrarySelector((state) => state.notebooks)
  const notes = useLibrarySelector((state) => state.notes)
  const { projects, tasks } = useProjects(open)
  const liveProjects = projects.filter((p) => p.deletedAt === null)
  const defaultTaskProjectId = liveProjects.some((p) => p.id === value.defaultTaskProjectId)
    ? value.defaultTaskProjectId
    : ''
  const availableTaskTags = [
    ...new Set([
      ...taskTags(tasks),
      ...(value.defaultTaskTag ? [value.defaultTaskTag] : []),
    ]),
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

  useEffect(() => {
    if (!open) return
    setCategory(initialCategory)
    setQuery('')
    setShortcutQuery('')
    setOffset({ x: 0, y: 0 })
  }, [open, initialCategory])
  useEffect(() => {
    if (content.current) content.current.scrollTop = 0
  }, [category, query])

  // The title bars move the window like a native one, keeping it fully inside the app window.
  const dragHandle = {
    onPointerDown: (event: React.PointerEvent<HTMLElement>) => {
      if (event.button !== 0 || (event.target as Element).closest('button, input, a')) return
      const bounds = panel.current?.getBoundingClientRect()
      if (!bounds) return
      drag.current = {
        pointer: event.pointerId,
        x: event.clientX,
        y: event.clientY,
        offset,
        bounds,
      }
      event.currentTarget.setPointerCapture(event.pointerId)
      event.preventDefault()
    },
    onPointerMove: (event: React.PointerEvent<HTMLElement>) => {
      const start = drag.current
      if (!start || start.pointer !== event.pointerId) return
      const { bounds } = start
      const dx = Math.max(
        -bounds.left,
        Math.min(window.innerWidth - bounds.right, event.clientX - start.x),
      )
      const dy = Math.max(
        -bounds.top,
        Math.min(window.innerHeight - bounds.bottom, event.clientY - start.y),
      )
      setOffset({ x: start.offset.x + dx, y: start.offset.y + dy })
    },
    onPointerUp: (event: React.PointerEvent<HTMLElement>) => {
      drag.current = null
      event.currentTarget.releasePointerCapture(event.pointerId)
    },
    onLostPointerCapture: () => {
      drag.current = null
    },
  }

  const set = <K extends keyof Appearance>(key: K, next: Appearance[K]) =>
    onChange({ ...value, [key]: next })
  const nativeMac = isTauri() && platform.platform === 'macos'

  const themeAccent = themeAccents[value.interfaceTheme]
  const hidden = value.sidebarHidden
  const showSwitch = (id: SidebarItem, label: string) => (
    <Switch
      label={`Show ${label} in sidebar`}
      checked={!hidden.includes(id)}
      onChange={(checked) =>
        onChange({ ...value, sidebarHidden: setSidebarItemHidden(hidden, id, !checked) })
      }
    />
  )
  const sidebarItem = (
    id: SidebarItem,
    group: string,
    label: string,
    controls: ReactNode,
    description?: string,
  ): Item => ({
    id: `sidebar-${group}-${id}`,
    category: 'appearance',
    group,
    search: `${group} ${label} show hide reorder customize sections views`,
    content: (
      <Row label={label} description={description}>
        {controls}
      </Row>
    ),
  })
  const order = value.sidebarOrder
  const moveButtons = (id: SidebarSection) => (
    <span className="sidebar-order-buttons">
      {([-1, 1] as const).map((delta) => {
        const Icon = delta < 0 ? ChevronUp : ChevronDown
        const label = `Move ${sidebarSectionLabels[id]} ${delta < 0 ? 'up' : 'down'}`
        const end = delta < 0 ? order[0] === id : order.at(-1) === id
        return (
          <button
            key={delta}
            type="button"
            className="icon-btn icon-btn-sm"
            aria-label={label}
            title={label}
            disabled={end}
            onClick={() => onChange({ ...value, sidebarOrder: moveSection(order, id, delta) })}
          >
            <Icon aria-hidden="true" />
          </button>
        )
      })}
    </span>
  )
  const viewsIn = (section: SidebarSection | null) =>
    (
      Object.entries(notesViewItems) as [
        keyof typeof notesViewItems,
        (typeof notesViewItems)[keyof typeof notesViewItems],
      ][]
    ).filter(([, item]) => item.section === section)
  const sidebarItems: Item[] = [
    ...viewsIn(null).map(([id, item]) =>
      sidebarItem(id, 'Sidebar', item.label, showSwitch(id, item.label)),
    ),
    ...order.flatMap((section) => [
      sidebarItem(
        section,
        'Sidebar',
        sidebarSectionLabels[section],
        <>
          {moveButtons(section)}
          {showSwitch(section, sidebarSectionLabels[section])}
        </>,
        'Section',
      ),
      ...viewsIn(section).map(([id, item]) =>
        sidebarItem(
          id,
          'Sidebar',
          item.label,
          showSwitch(id, item.label),
          `In ${sidebarSectionLabels[section]}`,
        ),
      ),
    ]),
    ...(Object.entries(taskViewItems) as [keyof typeof taskViewItems, string][]).map(
      ([id, label]) => sidebarItem(id, 'Projects sidebar', label, showSwitch(id, label)),
    ),
    {
      id: 'sidebar-reset',
      category: 'appearance',
      group: 'Projects sidebar',
      search: 'Sidebar reset default sections order views',
      content: (
        <Row label="Reset sidebar" description="Show every view and restore the section order">
          <button
            type="button"
            className="btn"
            disabled={!hidden.length && order.every((id, i) => id === sidebarSections[i])}
            onClick={() =>
              onChange({ ...value, sidebarHidden: [], sidebarOrder: [...sidebarSections] })
            }
          >
            Reset
          </button>
        </Row>
      ),
    },
  ]
  const items: Item[] = [
    {
      id: 'task-reminders',
      category: 'notifications',
      group: '',
      search: 'Notifications task reminders permission allowed blocked snooze',
      content: <ReminderSettings />,
    },
    ...(dictationSupported()
      ? [
          {
            id: 'dictation',
            category: 'editor' as const,
            group: 'Dictation',
            search:
              'Dictation voice speech microphone English Bahasa Indonesia Whisper model download DeepSeek API key Ramble tasks keychain',
            content: <ModelSettings />,
          },
        ]
      : []),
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
      search: 'Theme interface style native macOS workspace studio indigo warm stone bordered',
      content: (
        <Row
          label="Theme"
          description={
            value.interfaceTheme === 'native'
              ? 'Follows macOS materials and menus'
              : value.interfaceTheme === 'studio'
                ? 'Warm stone framed panels with crisp hairlines'
                : 'Opaque framed panels with indigo accents'
          }
        >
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
        <Row label="Appearance">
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
        <Row
          label="Accent color"
          description={
            value.accent !== 'system'
              ? undefined
              : themeAccent
                ? 'Uses the theme accent color'
                : 'Follows your macOS accent color'
          }
        >
          <span className="accent-options" role="radiogroup" aria-label="Accent color">
            <button
              type="button"
              role="radio"
              className={themeAccent ? 'accent-option' : 'accent-option is-system'}
              aria-label={themeAccent ? 'Theme accent' : 'Multicolor (follow macOS)'}
              aria-checked={value.accent === 'system'}
              style={
                themeAccent ? ({ '--swatch': themeAccent.light } as React.CSSProperties) : undefined
              }
              onClick={() => set('accent', 'system')}
            />
            {accentColors.map((accent) => (
              <button
                key={accent}
                type="button"
                role="radio"
                className="accent-option"
                aria-label={accents[accent].label}
                aria-checked={value.accent === accent}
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
        <Row label="Surface color" description={surfaceColors[value.surfaceColor].description}>
          <SurfaceColorOptions value={value} onChange={onChange} />
        </Row>
      ),
    },
    {
      id: 'translucent-sidebar',
      category: 'appearance',
      group: 'Window',
      search: 'Translucent sidebar transparency vibrancy desktop',
      content: (
        <Row
          label="Translucent sidebar"
          description={
            !nativeMac
              ? 'Available in the Mac app'
              : value.interfaceTheme !== 'native'
                ? 'Available with the Native theme'
                : value.colorMode === 'sepia'
                  ? 'Not available in Sepia'
                  : undefined
          }
        >
          <Switch
            label="Translucent sidebar"
            checked={value.translucentSidebar}
            disabled={
              !nativeMac || value.interfaceTheme !== 'native' || value.colorMode === 'sepia'
            }
            onChange={(checked) => set('translucentSidebar', checked)}
          />
        </Row>
      ),
    },
    {
      id: 'menu-bar-icon',
      category: 'appearance',
      group: 'Window',
      search: 'Menu bar icon tray popover background quick add macos',
      content: (
        <Row
          label="Menu bar icon"
          description={
            !nativeMac
              ? 'Available in the Mac app'
              : 'Keep Stash in the menu bar for quick access when the window is closed'
          }
        >
          <Switch
            label="Menu bar icon"
            checked={value.showMenuBarIcon}
            disabled={!nativeMac}
            onChange={(checked) => set('showMenuBarIcon', checked)}
          />
        </Row>
      ),
    },
    {
      id: 'layout',
      category: 'appearance',
      group: 'Window',
      search: 'Layout cards panels modern standard rounded',
      content: (
        <Row label="Layout" description="Cards groups the sidebar and notes list beside the editor">
          <span className="segmented" role="radiogroup" aria-label="Layout">
            {layouts.map((layout) => (
              <button
                key={layout}
                type="button"
                role="radio"
                aria-checked={value.layout === layout}
                onClick={() => set('layout', layout)}
              >
                {layoutNames[layout]}
              </button>
            ))}
          </span>
        </Row>
      ),
    },
    {
      id: 'note-list',
      category: 'appearance',
      group: 'Window',
      search: 'Note list compact preview text line',
      content: (
        <Row label="Note list" description="Preview adds a line of note text">
          <select
            className="select-native"
            aria-label="Note list"
            value={listMode}
            onChange={(event) => library.setNoteListMode(event.target.value as NoteListMode)}
          >
            {(Object.keys(noteListModes) as NoteListMode[]).map((mode) => (
              <option key={mode} value={mode}>
                {noteListModes[mode]}
              </option>
            ))}
          </select>
        </Row>
      ),
    },
    {
      id: 'density',
      category: 'appearance',
      group: 'Window',
      search: 'Density compact comfortable default spacing row height dense roomy',
      content: (
        <Row label="Density" description="Row, task list and control spacing">
          <span className="segmented" role="radiogroup" aria-label="Density">
            {(Object.keys(densities) as Density[]).map((density) => (
              <button
                key={density}
                type="button"
                role="radio"
                aria-checked={value.density === density}
                onClick={() => set('density', density)}
              >
                {densities[density]}
              </button>
            ))}
          </span>
        </Row>
      ),
    },
    {
      id: 'ui-text-size',
      category: 'appearance',
      group: 'Window',
      search: 'Interface text size font scale small default large ui typography',
      content: (
        <Row
          label="Interface text"
          description="Text size for menus, sidebar and lists; note text uses Editor settings"
        >
          <span className="segmented" role="radiogroup" aria-label="Interface text">
            {(Object.keys(uiTextSizes) as UiTextSize[]).map((uiTextSize) => (
              <button
                key={uiTextSize}
                type="button"
                role="radio"
                aria-checked={value.uiTextSize === uiTextSize}
                onClick={() => set('uiTextSize', uiTextSize)}
              >
                {uiTextSizes[uiTextSize]}
              </button>
            ))}
          </span>
        </Row>
      ),
    },
    {
      id: 'sidebar-counts',
      category: 'appearance',
      group: 'Window',
      search: 'Show note counts sidebar numbers',
      content: (
        <Row label="Show note counts in sidebar">
          <Switch
            label="Show note counts in sidebar"
            checked={value.sidebarCounts}
            onChange={(checked) => set('sidebarCounts', checked)}
          />
        </Row>
      ),
    },
    ...sidebarItems,
    {
      id: 'animations',
      category: 'appearance',
      group: 'Motion',
      search: 'Animations motion panels menus cursor reduce motion',
      content: (
        <Row
          label="Animations"
          description={
            reducedMotion
              ? 'Off while Reduce Motion is on in macOS'
              : 'Panels, menus, and the writing cursor'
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
      content: (
        <Row label="Note text">
          <FontPicker
            label="Note font"
            value={value.noteFont}
            presetOptions={serifFonts}
            installed={fonts.installed}
            onChange={(next) => set('noteFont', next)}
          />
        </Row>
      ),
    },
    {
      id: 'title-font',
      category: 'typography',
      group: 'Fonts',
      search: 'Note title font heading typeface',
      content: (
        <Row label="Note titles">
          <FontPicker
            label="Note title font"
            value={value.titleFont}
            presetOptions={serifFonts}
            installed={fonts.installed}
            onChange={(next) => set('titleFont', next)}
          />
        </Row>
      ),
    },
    {
      id: 'code-font',
      category: 'typography',
      group: 'Fonts',
      search: 'Code font monospace code blocks inline code',
      content: (
        <Row label="Code">
          <FontPicker
            label="Code font"
            value={value.codeFont}
            presetOptions={codeFonts}
            installed={fonts.installed}
            onChange={(next) => set('codeFont', next)}
          />
        </Row>
      ),
    },
    {
      id: 'note-size',
      category: 'typography',
      group: 'Fonts',
      search: 'Note font size text size',
      content: (
        <Row label="Text size">
          <Slider
            label="Note font size"
            value={value.size}
            min={13}
            max={23}
            format={(size) => `${size} pt`}
            onChange={(size) => set('size', size)}
          />
        </Row>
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
            <small className="field-help" role="status">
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
          onChange={(headingStyles) => set('headingStyles', headingStyles)}
        />
      ),
    },
    {
      id: 'writing-width',
      category: 'editor',
      group: 'Writing',
      search: 'Writing width line length column',
      content: (
        <Row label="Writing width">
          <Slider
            label="Writing width"
            value={value.width}
            min={40}
            max={100}
            format={(width) => `${width}%`}
            onChange={(width) => set('width', width)}
          />
        </Row>
      ),
    },
    {
      id: 'line-spacing',
      category: 'editor',
      group: 'Writing',
      search: 'Line spacing line height',
      content: (
        <Row label="Line spacing">
          <Slider
            label="Line spacing"
            value={value.lineSpacing}
            min={0.5}
            max={2.5}
            step={0.1}
            format={(spacing) => `${spacing.toFixed(1)}×`}
            onChange={(spacing) => set('lineSpacing', spacing)}
          />
        </Row>
      ),
    },
    {
      id: 'paragraph-spacing',
      category: 'editor',
      group: 'Writing',
      search: 'Paragraph spacing',
      content: (
        <Row label="Paragraph spacing">
          <Slider
            label="Paragraph spacing"
            value={value.paragraphSpacing}
            min={0}
            max={32}
            format={(spacing) => `${spacing} px`}
            onChange={(spacing) => set('paragraphSpacing', spacing)}
          />
        </Row>
      ),
    },
    {
      id: 'list-spacing',
      category: 'editor',
      group: 'Writing',
      search: 'List item spacing bullets',
      content: (
        <Row label="List item spacing">
          <Slider
            label="List item spacing"
            value={value.listItemSpacing}
            min={-8}
            max={32}
            format={(spacing) => `${spacing} px`}
            onChange={(spacing) => set('listItemSpacing', spacing)}
          />
        </Row>
      ),
    },
    {
      id: 'bottom-space',
      category: 'editor',
      group: 'Writing',
      search: 'Extra space below the note bottom scrolling',
      content: (
        <Row
          label="Extra space below the note"
          description="Half the window height is always added so you can scroll past the end"
        >
          <Slider
            label="Extra space below the note"
            value={value.editorBottomSpace}
            min={0}
            max={400}
            step={8}
            format={(space) => `${space} px`}
            onChange={(space) => set('editorBottomSpace', space)}
          />
        </Row>
      ),
    },
    {
      id: 'typewriter-scroll',
      category: 'editor',
      group: 'Writing',
      search: 'Typewriter scrolling center active line focus',
      content: (
        <Row
          label="Typewriter scrolling"
          description="Keep the active line centered vertically while typing"
        >
          <Switch
            label="Typewriter scrolling"
            checked={value.typewriterScroll}
            onChange={(checked) => set('typewriterScroll', checked)}
          />
        </Row>
      ),
    },
    {
      id: 'formatting-toolbar',
      category: 'editor',
      group: 'Writing',
      search: 'Always show formatting toolbar bold italic',
      content: (
        <Row
          label="Always show formatting toolbar"
          description="Otherwise it appears when you select text"
        >
          <Switch
            label="Always show formatting toolbar"
            checked={value.showFormattingToolbar}
            onChange={(checked) => set('showFormattingToolbar', checked)}
          />
        </Row>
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
      id: 'default-task-date',
      category: 'defaults',
      group: 'Task date & reminders',
      search: 'Default task date today tomorrow next week due date new tasks',
      content: (
        <Row label="Default date" description="Applied when no date is typed or implied by the view">
          <select
            className="select-native"
            aria-label="Default task date"
            value={value.defaultTaskDate}
            onChange={(event) => set('defaultTaskDate', event.target.value as DefaultTaskDate)}
          >
            {(Object.keys(defaultTaskDates) as DefaultTaskDate[]).map((date) => (
              <option key={date} value={date}>
                {defaultTaskDates[date]}
              </option>
            ))}
          </select>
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
              ? 'Timed tasks start as a duration block'
              : 'Timed tasks start at a single due time'
          }
        >
          <span className="segmented" role="radiogroup" aria-label="Default task date mode">
            {(Object.keys(defaultTaskDateModes) as DefaultTaskDateMode[]).map((mode) => (
              <button
                key={mode}
                type="button"
                role="radio"
                aria-checked={value.defaultTaskDateMode === mode}
                onClick={() => set('defaultTaskDateMode', mode)}
              >
                {defaultTaskDateModes[mode]}
              </button>
            ))}
          </span>
        </Row>
      ),
    },
    {
      id: 'default-task-duration',
      category: 'defaults',
      group: 'Task date & reminders',
      search: 'Default task duration length hours minutes calendar block',
      content: (
        <Row label="Default duration" description="Length of new timed blocks and ranges">
          <select
            className="select-native"
            aria-label="Default task duration"
            value={value.defaultTaskDuration}
            onChange={(event) => set('defaultTaskDuration', Number(event.target.value))}
          >
            {defaultTaskDurations.map((minutes) => (
              <option key={minutes} value={minutes}>
                {taskDurationLabel(minutes)}
              </option>
            ))}
          </select>
        </Row>
      ),
    },
    {
      id: 'default-task-timed-reminder',
      category: 'defaults',
      group: 'Task date & reminders',
      search: 'Default reminders due time timed task notification alert',
      content: (
        <Row label="Default reminders (Timed task)">
          <select
            className="select-native"
            aria-label="Default reminders for timed tasks"
            value={value.defaultTaskTimedReminder === null ? 'none' : String(value.defaultTaskTimedReminder)}
            onChange={(event) =>
              set(
                'defaultTaskTimedReminder',
                event.target.value === 'none' ? null : Number(event.target.value),
              )
            }
          >
            {defaultTimedReminderOptions.map((option) => (
              <option key={option.value ?? 'none'} value={option.value ?? 'none'}>
                {option.label}
              </option>
            ))}
          </select>
        </Row>
      ),
    },
    {
      id: 'default-task-allday-reminder',
      category: 'defaults',
      group: 'Task date & reminders',
      search: 'Default reminders all day task morning notification alert',
      content: (
        <Row label="Default reminders (All-day task)">
          <select
            className="select-native"
            aria-label="Default reminders for all-day tasks"
            value={
              value.defaultTaskAllDayReminder === null
                ? 'none'
                : String(value.defaultTaskAllDayReminder)
            }
            onChange={(event) =>
              set(
                'defaultTaskAllDayReminder',
                event.target.value === 'none' ? null : Number(event.target.value),
              )
            }
          >
            {defaultAllDayReminderOptions.map((option) => (
              <option key={option.value ?? 'none'} value={option.value ?? 'none'}>
                {option.label}
              </option>
            ))}
          </select>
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
          <select
            className="select-native"
            aria-label="Default task priority"
            value={value.defaultTaskPriority}
            onChange={(event) => set('defaultTaskPriority', Number(event.target.value) as Priority)}
          >
            {priorities.map((entry) => (
              <option key={entry.id} value={entry.id}>
                {entry.label}
              </option>
            ))}
          </select>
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
          <select
            className="select-native"
            aria-label="Default task tag"
            value={value.defaultTaskTag}
            onChange={(event) => set('defaultTaskTag', event.target.value)}
          >
            <option value="">None</option>
            {availableTaskTags.map((tag) => (
              <option key={tag} value={tag}>
                #{tag}
              </option>
            ))}
          </select>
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
          <select
            className="select-native"
            aria-label="Default task project"
            value={defaultTaskProjectId}
            onChange={(event) => set('defaultTaskProjectId', event.target.value)}
          >
            <option value="">Inbox</option>
            {liveProjects.map((project) => (
              <option key={project.id} value={project.id}>
                {project.name}
              </option>
            ))}
          </select>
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
          <select
            className="select-native"
            aria-label="Default notebook"
            value={defaultNotebookId}
            onChange={(event) => set('defaultNotebookId', event.target.value)}
          >
            <option value="">None</option>
            {orderedNotebooks(notebooks).map((book) => (
              <option key={book.id} value={book.id}>
                {notebookPath(book, notebooks)}
              </option>
            ))}
          </select>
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
          <select
            className="select-native"
            aria-label="Default note status"
            value={value.defaultNoteStatus}
            onChange={(event) =>
              set('defaultNoteStatus', event.target.value as NoteStatus | '')
            }
          >
            <option value="">None</option>
            {noteStatuses.map((status) => (
              <option key={status.id} value={status.id}>
                {status.label}
              </option>
            ))}
          </select>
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
          <select
            className="select-native"
            aria-label="Default note tag"
            value={value.defaultNoteTag}
            onChange={(event) => set('defaultNoteTag', event.target.value)}
          >
            <option value="">None</option>
            {availableNoteTags.map((tag) => (
              <option key={tag} value={tag}>
                #{tag}
              </option>
            ))}
          </select>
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
          <span className="segmented" role="radiogroup" aria-label="New note title">
            {(Object.keys(newNoteTitles) as NewNoteTitle[]).map((mode) => (
              <button
                key={mode}
                type="button"
                role="radio"
                aria-checked={value.newNoteTitle === mode}
                onClick={() => set('newNoteTitle', mode)}
              >
                {newNoteTitles[mode]}
              </button>
            ))}
          </span>
        </Row>
      ),
    },
    {
      id: 'cursor-style',
      category: 'editor',
      group: 'Cursor',
      search: 'Cursor style insertion point caret block underline',
      content: (
        <Row label="Style">
          <select
            className="select-native"
            aria-label="Cursor style"
            value={value.cursorStyle}
            onChange={(e) => set('cursorStyle', e.target.value as Appearance['cursorStyle'])}
          >
            <option value="line">Line</option>
            <option value="line-thin">Thin line</option>
            <option value="block">Block</option>
            <option value="block-outline">Block outline</option>
            <option value="underline">Underline</option>
            <option value="underline-thin">Thin underline</option>
          </select>
        </Row>
      ),
    },
    {
      id: 'cursor-blinking',
      category: 'editor',
      group: 'Cursor',
      search: 'Cursor blinking blink smooth phase expand solid',
      content: (
        <Row label="Blinking">
          <select
            className="select-native"
            aria-label="Cursor blinking"
            value={value.cursorBlinking}
            onChange={(e) => set('cursorBlinking', e.target.value as Appearance['cursorBlinking'])}
          >
            <option value="blinking">Blink</option>
            <option value="smooth">Smooth</option>
            <option value="phase">Phase</option>
            <option value="expand">Expand</option>
            <option value="solid">Don’t blink</option>
          </select>
        </Row>
      ),
    },
    {
      id: 'smooth-caret',
      category: 'editor',
      group: 'Cursor',
      search: 'Smooth caret animation cursor movement',
      content: (
        <Row label="Smooth caret movement">
          <Switch
            label="Smooth caret animation"
            checked={value.cursorSmoothCaretAnimation === 'on'}
            onChange={(checked) => set('cursorSmoothCaretAnimation', checked ? 'on' : 'off')}
          />
        </Row>
      ),
    },
    ...(syncSettings
      ? [
          {
            id: 'sync-status',
            category: 'sync' as const,
            group: 'Status',
            search: 'Sync now status last synced pending changes',
            content: (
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
                  disabled={!syncStatus?.configured || syncing}
                  onClick={onSync}
                >
                  {syncing ? 'Syncing…' : 'Sync now'}
                </button>
              </Row>
            ),
          },
          {
            id: 'auto-sync',
            category: 'sync' as const,
            group: 'Status',
            search: 'Sync automatically auto sync interval minutes background',
            content: (
              <Row label="Sync automatically" description="Waits until you pause typing">
                <select
                  className="select-native"
                  aria-label="Sync automatically"
                  value={value.autoSyncMinutes}
                  disabled={!syncStatus?.configured}
                  onChange={(event) => set('autoSyncMinutes', Number(event.target.value))}
                >
                  {autoSyncIntervals.map((minutes) => (
                    <option key={minutes} value={minutes}>
                      {autoSyncLabel(minutes)}
                    </option>
                  ))}
                </select>
              </Row>
            ),
          },
          {
            id: 'sync-connection',
            category: 'sync' as const,
            group: 'Server',
            search: 'Sync connection sign in server URL username password device token Keychain',
            content: <div className="settings-form">{syncSettings}</div>,
          },
        ]
      : []),
  ]

  const search = query.trim().toLocaleLowerCase()
  const visible = items.filter((item) =>
    search ? item.search.toLocaleLowerCase().includes(search) : item.category === category,
  )
  const shortcutMatches =
    !!search &&
    shortcutCommands.some((command) =>
      `${command.label} ${command.description} ${command.category} keyboard shortcuts`
        .toLowerCase()
        .includes(search),
    )
  const title = search ? 'Search results' : categories.find((c) => c.id === category)!.label
  const shownCategories = categories.filter(
    (cat) => (cat.id !== 'sync' || !!syncSettings) && (search ? true : cat.id === category),
  )

  return (
    <Dialog.Root open={open} onOpenChange={onOpenChange}>
      {(open || motionActive) && (
        <Dialog.Portal>
          <Dialog.Overlay className="dialog-overlay settings-overlay" />
          <Dialog.Content
            ref={panel}
            inert={!open}
            className="settings"
            style={
              {
                '--settings-x': `${offset.x}px`,
                '--settings-y': `${offset.y}px`,
              } as React.CSSProperties
            }
            aria-describedby={undefined}
            onEscapeKeyDown={(event) => {
              if (document.querySelector('.shortcut-recording')) event.preventDefault()
            }}
            onOpenAutoFocus={(event) => {
              returnFocus.current =
                document.activeElement instanceof HTMLElement ? document.activeElement : null
              event.preventDefault()
              searchInput.current?.focus()
            }}
            onCloseAutoFocus={(event) => {
              event.preventDefault()
              returnFocus.current?.focus()
            }}
          >
            <aside className="settings-sidebar">
              <div className="settings-sidebar-bar" {...dragHandle}>
                <Dialog.Close className="window-close" aria-label="Close settings">
                  <X aria-hidden="true" />
                </Dialog.Close>
              </div>
              <label className="field-shell settings-search">
                <Search aria-hidden="true" />
                <input
                  ref={searchInput}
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
                    onClick={() => {
                      setQuery('')
                      searchInput.current?.focus()
                    }}
                  >
                    <X aria-hidden="true" />
                  </button>
                )}
              </label>
              <nav aria-label="Settings categories">
                {categories
                  .filter((cat) => cat.id !== 'sync' || !!syncSettings)
                  .map(({ id, label, icon: Icon }) => {
                    const selected = !search && category === id
                    return (
                      <button
                        key={id}
                        className={`settings-category ${selected ? 'is-selected' : ''}`}
                        aria-current={selected ? 'page' : undefined}
                        onClick={() => {
                          setCategory(id)
                          setQuery('')
                        }}
                      >
                        <Icon className="settings-category-icon" aria-hidden="true" />
                        {label}
                      </button>
                    )
                  })}
              </nav>
            </aside>
            <div className="settings-main">
              <div className="settings-bar" {...dragHandle}>
                <Dialog.Title className="settings-title">{title}</Dialog.Title>
              </div>
              <div className="settings-content" ref={content}>
                <div key={search ? 'search' : category} className="panel-reveal">
                {category === 'shortcuts' && !search && (
                  <>
                    <label className="field-shell shortcuts-search">
                      <Search aria-hidden="true" />
                      <input
                        aria-label="Search shortcuts"
                        placeholder="Filter shortcuts"
                        value={shortcutQuery}
                        onChange={(event) => setShortcutQuery(event.target.value)}
                      />
                    </label>
                    <KeyboardShortcuts
                      value={value.shortcuts ?? {}}
                      onChange={(next) => set('shortcuts', next)}
                      query={shortcutQuery}
                    />
                  </>
                )}
                {shownCategories
                  .filter((cat) => visible.some((item) => item.category === cat.id))
                  .map((cat) => (
                    <section key={cat.id} aria-label={cat.label}>
                      {search && <h2 className="settings-section-title">{cat.label}</h2>}
                      {[
                        ...new Set(
                          visible
                            .filter((item) => item.category === cat.id)
                            .map((item) => item.group),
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
                {shortcutMatches && (
                  <section aria-label="Shortcuts">
                    <h2 className="settings-section-title">Shortcuts</h2>
                    <KeyboardShortcuts
                      value={value.shortcuts ?? {}}
                      onChange={(next) => set('shortcuts', next)}
                      query={search}
                    />
                  </section>
                )}
                {search && !visible.length && !shortcutMatches && (
                  <div className="settings-empty" role="status">
                    <p>No results for “{query.trim()}”</p>
                  </div>
                )}
                </div>
              </div>
            </div>
          </Dialog.Content>
        </Dialog.Portal>
      )}
    </Dialog.Root>
  )
}
