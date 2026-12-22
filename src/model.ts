import type { TaskFilter } from './projects/filters'
import type { Priority } from './projects/model'
import type { ShortcutOverrides } from './shortcuts'
import { richWritingFixture } from './editor/fixtures'
import type { JSONContent } from '@tiptap/react'
import { generateText } from '@tiptap/core'
import { normalizeContent } from './editor/clipboard'
import { writingExtensions } from './editor/extensions'
import type { CursorSettings } from './editor/cursor'
import { tagFooterContent, tagsFromContent, type TagColor } from './tags'
import type { HeadingStyles } from './headingStyles'
import type { SidebarItem, SidebarSection } from './sidebarLayout'

export type {
  CursorBlinking,
  CursorSettings,
  CursorSmoothCaretAnimation,
  CursorStyle,
} from './editor/cursor'

export interface Note {
  id: string
  title: string
  notebookIds: string[]
  quickAccess: boolean
  tags: string[]
  content: JSONContent
  text: string
  pinned: boolean
  trashed: boolean
  /** Where the note stands; null or absent means no status. */
  status?: NoteStatus | null
  hasTasks?: boolean
  updated: number
  source?: FileSource | null
}
export type NoteStatus = 'active' | 'onHold' | 'completed' | 'dropped'
/** `tone` is a `data-tone` color name. */
export const noteStatuses: readonly { id: NoteStatus; label: string; tone: string }[] = [
  { id: 'active', label: 'Active', tone: 'blue' },
  { id: 'onHold', label: 'On Hold', tone: 'gold' },
  { id: 'completed', label: 'Completed', tone: 'green' },
  { id: 'dropped', label: 'Dropped', tone: 'red' },
]
export const noteStatusLabel = (status: NoteStatus) =>
  noteStatuses.find((entry) => entry.id === status)!.label
export const isNoteStatus = (value: unknown): value is NoteStatus =>
  noteStatuses.some((entry) => entry.id === value)
export interface FileSource {
  rootId: string
  relativePath: string
  fingerprint: string
  unavailable?: string | null
  trashPath?: string | null
  markdown?: string
}
export interface LinkedRoot {
  id: string
  path: string
  error?: string | null
}
export interface Notebook {
  id: string
  name: string
  color: string
  icon: NotebookIcon
  parentId?: string | null
  rootId?: string | null
  relativePath?: string | null
}
/**
 * Either one of the original 24 ids (such as `graduationCap`) or a Lucide icon name in kebab
 * case (such as `graduation-cap`). Unknown names render as the default notebook glyph.
 */
export type NotebookIcon = string
export type View =
  | 'all'
  | 'today'
  | 'todo'
  | 'uncategorized'
  | 'pinned'
  | 'quickAccess'
  | 'trash'
  | `book:${string}`
  | `tag:${string}`
  | `status:${NoteStatus}`

export type WindowLayout = 'standard' | 'cards'
export type ColorMode = 'light' | 'sepia' | 'dark' | 'system'
/** `native` follows macOS; `workspace` is an opaque indigo theme; `studio` is a warm alabaster/stone theme. */
export type InterfaceTheme = 'native' | 'workspace' | 'studio'
export type AccentColor =
  | 'system'
  | 'blue'
  | 'indigo'
  | 'purple'
  | 'pink'
  | 'red'
  | 'orange'
  | 'yellow'
  | 'green'
  | 'teal'
  | 'graphite'
  | 'custom'
/** How strongly the accent washes the window surfaces. */
export type SurfaceColor = 'neutral' | 'tinted' | 'vivid'
/** Desktop row and control heights; Android keeps its touch sizes. */
export type Density = 'compact' | 'default' | 'comfortable'
/** Desktop interface text scale; Android keeps its touch sizes and editor text keeps its own size. */
export type UiTextSize = 'small' | 'default' | 'large'

export interface Appearance extends CursorSettings {
  shortcuts?: ShortcutOverrides
  animationsEnabled: boolean
  colorMode: ColorMode
  interfaceTheme: InterfaceTheme
  accent: AccentColor
  /** Hex color used when `accent` is `custom`. */
  customAccent: string
  surfaceColor: SurfaceColor
  /** Tag colors picked by hand, keyed by lowercase tag name; other tags use tagTone(). */
  tagColors: Record<string, TagColor>
  /** Presets the user saved; built-in ones live in themePresets.ts. */
  themePresets: ThemePreset[]
  /** Desktop only. */
  density: Density
  /** Desktop only. Interface typography scale. */
  uiTextSize: UiTextSize
  /** Desktop only. Order of the notes sidebar sections. */
  sidebarOrder: SidebarSection[]
  /** Schema version of `sidebarOrder`, so untouched legacy defaults migrate once. */
  sidebarOrderVersion?: number
  /** Desktop only. Sidebar views and sections that are hidden. */
  sidebarHidden: SidebarItem[]
  /** Desktop only. Saved task filters, shown under Filters in the Projects sidebar. */
  taskFilters: TaskFilter[]
  /** Desktop macOS only. Lets the desktop show through the sidebar. */
  translucentSidebar: boolean
  /** Desktop only. Keeps Stash in the menu bar for quick access when the window is closed. */
  showMenuBarIcon: boolean
  /** Desktop only. Cards puts the sidebar and notes list on one rounded panel, the editor on another. */
  layout: WindowLayout
  sidebarCounts: boolean
  titleFont: string
  noteFont: string
  codeFont: string
  headingStyles: HeadingStyles
  size: number
  width: number
  lineSpacing: number
  paragraphSpacing: number
  listItemSpacing: number
  editorBottomSpace: number
  /** Desktop only. Keeps the active line near vertical center while typing. */
  typewriterScroll: boolean
  /** Desktop only. When off, the writing toolbar appears for selections and open pickers. */
  showFormattingToolbar: boolean
  /** Notebook for notes created outside a notebook view; '' leaves them uncategorized. */
  defaultNotebookId: string
  /** Status for notes created outside a status view; '' leaves them without a status. */
  defaultNoteStatus: NoteStatus | ''
  /** Tag automatically added to new notes; '' adds no tag. */
  defaultNoteTag: string
  /** `firstLine` starts new notes in the body and titles them from their first line. */
  newNoteTitle: NewNoteTitle
  /** Due date applied to new tasks when no date is typed or implied by the view. */
  defaultTaskDate: DefaultTaskDate
  /** Whether new timed tasks default to a single due/start point or a duration range. */
  defaultTaskDateMode: DefaultTaskDateMode
  /** Android only: which edge of a task or subtask row holds its checkbox. */
  mobileCheckboxSide: MobileCheckboxSide
  /** Default duration in minutes for new ranged tasks and calendar drafts. */
  defaultTaskDuration: number
  /** Default reminder offset in minutes for timed tasks; null turns them off by default. */
  defaultTaskTimedReminder: number | null
  /** Default reminder offset in minutes for all-day tasks; null turns them off by default. */
  defaultTaskAllDayReminder: number | null
  /** Priority applied to new tasks when none is specified. */
  defaultTaskPriority: Priority
  /** Tag automatically added to new tasks; '' adds no tag. */
  defaultTaskTag: string
  /** Project for tasks created outside a project view; '' puts them in Inbox. */
  defaultTaskProjectId: string
  spellcheck: boolean
  /** Date and time smart recognition in task creation fields. Device preference. */
  smartTaskDates: boolean
  keepTaskDateWords: boolean
  /** Minutes between automatic syncs; 0 turns automatic sync off. */
  autoSyncMinutes: number
}
export type NewNoteTitle = 'field' | 'firstLine'
export type DefaultTaskDate = 'none' | 'today' | 'tomorrow' | 'nextWeek'
export type DefaultTaskDateMode = 'date' | 'range'
export type MobileCheckboxSide = 'right' | 'left'
/** A named look: the appearance settings it carries are applied together. */
export type ThemePreset = {
  id: string
  name: string
  settings: Partial<
    Pick<
      Appearance,
      | 'interfaceTheme'
      | 'colorMode'
      | 'accent'
      | 'customAccent'
      | 'surfaceColor'
      | 'titleFont'
      | 'noteFont'
      | 'codeFont'
    >
  >
}
const now = Date.now()
export const initialNotebooks: Notebook[] = [
  { id: 'personal', name: 'Personal', color: '#688b60', icon: 'notebook' },
  { id: 'work', name: 'Work', color: '#6282ad', icon: 'briefcase' },
  { id: 'learning', name: 'Learning', color: '#a37454', icon: 'graduationCap' },
]
const sample = (
  id: string,
  title: string,
  notebook: string,
  tags: string[],
  content: string,
  pinned = false,
  days = 0,
): Note => {
  const normalized = normalizeContent(content, writingExtensions)
  if (tags.length) normalized.content!.push(tagFooterContent(tags))
  const text = generateText(normalized, writingExtensions)
  return {
    id,
    title,
    notebookIds: notebook ? [notebook] : [],
    quickAccess: false,
    tags: tagsFromContent(normalized),
    content: normalized,
    pinned,
    trashed: false,
    status: null,
    text,
    updated: now - days * 86400000,
  }
}
let cachedInitialNotes: Note[] | null = null

export function getInitialNotes(): Note[] {
  if (cachedInitialNotes) return cachedInitialNotes
  cachedInitialNotes = [
    sample('writing-lab', 'A garden journal', 'learning', ['writing', 'ideas'], richWritingFixture),
    sample(
      'welcome',
      'A little room to think',
      'personal',
      ['ideas', 'writing'],
      `<p>A place for the things you want to remember, the ideas you are still working through, and the occasional very good sentence.</p><h2>Make yourself at home</h2><p>This is your working notebook. Start with a thought, turn it into a list, or give it a little structure. There is no right way to begin.</p><blockquote><p>Keep the tools quiet. Give the ideas room.</p></blockquote><h2>A few things to try</h2><ul data-type="taskList"><li data-type="taskItem" data-checked="true"><p>Find a comfortable writing space</p></li><li data-type="taskItem" data-checked="false"><p>Choose a different font for your notes</p></li><li data-type="taskItem" data-checked="false"><p>Add a table or a snippet of code</p></li></ul><p>Open <strong>Settings</strong> to make the writing area yours. Your interface, notes, and code each have their own font.</p><hr><p><em>Sample content for exploring your notebook.</em></p>`,
      true,
    ),
    sample(
      'week',
      'The week ahead',
      'personal',
      ['planning'],
      '<p>A little less rushing, a little more intention.</p><h2>Make time for</h2><ul data-type="taskList"><li data-type="taskItem" data-checked="false"><p>Read a chapter before opening the laptop</p></li><li data-type="taskItem" data-checked="false"><p>Take a long walk without a destination</p></li><li data-type="taskItem" data-checked="true"><p>Clear a little space on the desk</p></li></ul>',
      false,
      1,
    ),
    sample(
      'design',
      'Notes on a quieter interface',
      'work',
      ['design', 'ideas'],
      '<p>The best interface helps you find your place and then gets out of the way.</p><h2>Principles</h2><ul><li><p>Give every control a clear purpose.</p></li><li><p>Keep navigation compact and writing generous.</p></li><li><p>Let typography do the organizing.</p></li></ul><h2>Small decisions</h2><table><tbody><tr><th><p>Area</p></th><th><p>Direction</p></th></tr><tr><td><p>Navigation</p></td><td><p>Compact and familiar</p></td></tr><tr><td><p>Editor</p></td><td><p>Comfortable, with a quiet toolbar</p></td></tr><tr><td><p>Color</p></td><td><p>One subtle accent</p></td></tr></tbody></table>',
      true,
    ),
    sample(
      'code',
      'Useful little snippets',
      'learning',
      ['code'],
      '<p>A small collection of patterns worth keeping close.</p><h2>A friendly greeting</h2><pre><code class="language-typescript">type Person = { name: string }\n\nfunction greet(person: Person): string {\n  return `Hello, ${person.name}.`\n}</code></pre><p>Select a code language from the toolbar while your cursor is inside the block.</p><h2>Things to remember</h2><ul><li><p>Prefer clarity over cleverness.</p></li><li><p>Keep the examples small enough to understand.</p></li></ul>',
      false,
      2,
    ),
    sample(
      'reading',
      'Between the pages',
      'personal',
      ['reading'],
      '<p>Sometimes a book gives you a new thought. Sometimes it gives a name to a thought you already had.</p><blockquote><p>A notebook is a conversation with your future self.</p></blockquote><h2>To come back to</h2><p>What makes an ordinary day feel well spent?</p>',
      false,
      3,
    ),
    sample(
      'meeting',
      'Monday catch-up',
      'work',
      ['planning'],
      '<h2>What we talked about</h2><p>Start with the writing experience. Try the small interactions before adding more features.</p><h2>Next steps</h2><ul data-type="taskList"><li data-type="taskItem" data-checked="false"><p>Review tables and code editing</p></li><li data-type="taskItem" data-checked="false"><p>Try the light and dark appearances</p></li></ul>',
      false,
      1,
    ),
    sample(
      'scratch',
      'Something worth remembering',
      '',
      ['ideas'],
      '<p>Leave room for the unexpected.</p>',
      false,
      4,
    ),
  ]
  return cachedInitialNotes
}
// Runs when an edit clears the saved flag. Matches has_tasks in storage/mod.rs.
const knownContentTasks = new WeakMap<JSONContent, boolean>()
/** Records task presence already read from the editor document this content was serialized from. */
export function rememberContentHasTasks(content: JSONContent, value: boolean) {
  knownContentTasks.set(content, value)
}
function containsTask(node: JSONContent): boolean {
  const known = knownContentTasks.get(node)
  if (known !== undefined) return known
  const found =
    node.type === 'inlineCheckbox' ||
    node.attrs?.kind === 'task' ||
    (node.content?.some(containsTask) ?? false)
  knownContentTasks.set(node, found)
  return found
}
export interface TaskProgress {
  done: number
  total: number
}
const noTasks: TaskProgress = { done: 0, total: 0 }
const taskCounts = new WeakMap<JSONContent, TaskProgress>()
/**
 * Checked and total checkboxes in a document: inline checkboxes and checklist items. Counts are
 * cached per node, so an edit re-reads only the nodes it replaced.
 */
export function taskProgress(node: JSONContent): TaskProgress {
  const known = taskCounts.get(node)
  if (known) return known
  let done = 0
  let total = 0
  if (node.type === 'inlineCheckbox' || (node.type === 'mixedListItem' && node.attrs?.kind === 'task')) {
    total = 1
    done = node.attrs?.checked ? 1 : 0
  }
  for (const child of node.content ?? []) {
    const counts = taskProgress(child)
    done += counts.done
    total += counts.total
  }
  const counts = total ? { done, total } : noTasks
  taskCounts.set(node, counts)
  return counts
}
export function hasTasks(note: Pick<Note, 'hasTasks'> & Partial<Pick<Note, 'content'>>): boolean {
  return note.hasTasks ?? (note.content ? containsTask(note.content) : false)
}
export type NoteViewFields = Pick<
  Note,
  'trashed' | 'pinned' | 'quickAccess' | 'status' | 'notebookIds' | 'tags' | 'updated' | 'hasTasks'
> &
  Partial<Pick<Note, 'content'>>
export function matchesView(note: NoteViewFields, view: View): boolean {
  if (view === 'trash') return note.trashed
  if (note.trashed) return false
  if (view === 'pinned') return note.pinned
  if (view === 'quickAccess') return note.quickAccess
  if (view === 'uncategorized') return !note.notebookIds.length
  if (view === 'todo') return hasTasks(note)
  if (view === 'today') return new Date(note.updated).toDateString() === new Date().toDateString()
  if (view.startsWith('book:')) return note.notebookIds.includes(view.slice(5))
  if (view.startsWith('tag:')) return note.tags.includes(view.slice(4))
  if (view.startsWith('status:')) return note.status === view.slice(7)
  return true
}
