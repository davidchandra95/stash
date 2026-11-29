import { inkColors, highlightColors, dateFormats } from './slashOptions'
import { commands } from './commands'
import { platform } from '../platform'
export interface SlashEntry {
  id: string
  label: string
  icon: string
  command?: string
  children?: SlashEntry[]
  keywords?: string
  color?: string
  path?: string
}
const leaf = (id: string, label?: string, icon = id): SlashEntry => ({
  id,
  command: id,
  label: label ?? commands.find((c) => c.id === id)?.label ?? id,
  icon,
})
const group = (id: string, label: string, children: SlashEntry[], icon = id): SlashEntry => ({
  id,
  label,
  icon,
  children,
})
export function slashCatalog(inTable = false): SlashEntry[] {
  return [
    group(
      'headings',
      'Heading',
      [
        ...Array.from({ length: 6 }, (_, i) => ({
          ...leaf(`h${i + 1}`, `H${i + 1}`, 'heading'),
          keywords: `heading ${i + 1}`,
        })),
        leaf('paragraph', 'Normal text', 'paragraph'),
      ],
      'heading',
    ),
    group(
      'formats',
      'Format',
      ['bold', 'italic', 'underline', 'strike', 'subscript', 'superscript'].map((id) => leaf(id)),
      'bold',
    ),
    group(
      'colors',
      'Text Color',
      inkColors.map(([name, color]) => ({
        ...leaf(`ink-${name}`, name, 'color'),
        color: color ?? undefined,
      })),
      'color',
    ),
    group(
      'highlights',
      'Highlight',
      highlightColors.map(([name, color]) => ({
        ...leaf(`highlight-${name}`, name, 'highlight'),
        color: color ?? undefined,
      })),
      'highlight',
    ),
    group(
      'lists',
      'List',
      [
        leaf('checklist', 'Checklist', 'checklist'),
        leaf('bullet', 'Bullet List', 'bullet'),
        leaf('number', 'Number List', 'number'),
        leaf('indent'),
        leaf('outdent'),
        leaf('checkbox', 'Inline checkbox', 'checklist'),
      ],
      'bullet',
    ),
    group(
      'alignment',
      'Text Align',
      ['left', 'center', 'right', 'justify'].map((a) =>
        leaf(`align-${a}`, a[0].toUpperCase() + a.slice(1), 'align'),
      ),
      'align',
    ),
    group(
      'tables',
      'Table',
      [
        ...Array.from({ length: 9 }, (_, i) =>
          leaf(`table-${i + 2}`, `${i + 2}x${i + 2}`, 'table'),
        ),
        ...(inTable
          ? commands.filter((c) => c.context === 'table').map((c) => leaf(c.id, c.label, 'table'))
          : []),
      ],
      'table',
    ),
    leaf('date', 'Date', 'date'),
    { ...leaf('task', 'Task', 'task'), keywords: 'new task create todo' },
    group(
      'today',
      'Today',
      dateFormats().map((label, i) => leaf(`today-${i}`, label, 'date')),
      'date',
    ),
    group(
      'times',
      'Time',
      [
        leaf(
          'time-12',
          new Date().toLocaleTimeString(undefined, {
            hour: 'numeric',
            minute: '2-digit',
            hour12: true,
          }),
          'time',
        ),
        leaf(
          'time-24',
          new Date().toLocaleTimeString(undefined, {
            hour: '2-digit',
            minute: '2-digit',
            hour12: false,
          }),
          'time',
        ),
      ],
      'time',
    ),
    leaf('divider', 'Text Divider', 'divider'),
    leaf('collapsible', 'Collapsible Section', 'section'),
    leaf('quote', 'Quote', 'quote'),
    leaf('inline-code', 'Code', 'code'),
    leaf('code', 'Code Block', 'code-block'),
    leaf('link', 'Link', 'link'),
    leaf('image', 'Image', 'image'),
    { ...leaf('drawing'), keywords: 'excalidraw diagram sketch' },
    group(
      'sections',
      'Section actions',
      ['wrap', 'unwrap', 'toggle-section', 'expand-all', 'collapse-all'].map((id) =>
        leaf(id, undefined, 'section'),
      ),
      'section',
    ),
  ]
}
export function searchSlash(entries: SlashEntry[], query: string, path = ''): SlashEntry[] {
  const normalized = query.trim().toLowerCase()
  const parts = normalized.split(/\s+/)
  return entries.flatMap((entry) => {
    const full = path ? `${path} / ${entry.label}` : entry.label
    if (entry.children) {
      // Today's previews contain weekday names and dates. Only search them
      // when a query word starts the Today command, not through "da" in Today.
      if (entry.id === 'today' && !parts.some((part) => 'today'.startsWith(part))) return []
      return searchSlash(entry.children, query, full)
    }
    const command = commands.find((c) => c.id === entry.command)
    const text =
      `${full} ${entry.keywords ?? ''} ${command?.label ?? ''} ${command?.keywords ?? ''}`.toLowerCase()
    return parts.every((part) => text.includes(part)) ? [{ ...entry, path }] : []
  })
}
