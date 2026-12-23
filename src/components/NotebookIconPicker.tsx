import { memo, useEffect, useMemo, useRef, useState } from 'react'
import { useVirtualizer } from '@tanstack/react-virtual'
import AppTooltip from './AppTooltip'
import { Search } from '../icons'
import { lucideIconNames } from '../lucideIconNames'
import { useLucideCatalog } from '../lucideCatalog'
import { lucideNameForNotebookIcon, notebookIconOptions } from '../notebookIcons'
import { notebookColorValue } from '../notebookColors'
import type { NotebookIcon } from '../model'
import { platform } from '../platform'

const label = (name: string) => {
  const text = name.replace(/-/g, ' ')
  return text[0].toUpperCase() + text.slice(1)
}

/** Names that match every word of the query, with names that start with it first. */
function search(query: string) {
  const words = query
    .toLowerCase()
    .split(/[\s-]+/)
    .filter(Boolean)
  if (!words.length) return lucideIconNames.map(([name]) => name)
  const joined = words.join('-')
  const prefix: string[] = []
  const rest: string[] = []
  for (const [name, ...aliases] of lucideIconNames) {
    const matches = [name, ...aliases].some((candidate) =>
      words.every((word) => candidate.includes(word)),
    )
    if (!matches) continue
    ;(name.startsWith(joined) ? prefix : rest).push(name)
  }
  return [...prefix, ...rest]
}

type RowProps = {
  names: readonly string[]
  selected: string
  color: string | undefined
  catalog: NonNullable<ReturnType<typeof useLucideCatalog>>
  onPick: (name: string) => void
  onHint: (name: string | null) => void
}

const IconRow = memo(function IconRow({
  names,
  selected,
  color,
  catalog,
  onPick,
  onHint,
}: RowProps) {
  return (
    <>
      {names.map((name) => {
        const Icon = catalog.get(name)
        return Icon ? (
          <button
            type="button"
            key={name}
            className="icon-btn catalog-icon"
            aria-label={label(name)}
            aria-pressed={selected === name}
            style={selected === name ? { color } : undefined}
            onClick={() => onPick(name)}
            onMouseEnter={() => onHint(name)}
            onMouseLeave={() => onHint(null)}
            onFocus={() => onHint(name)}
            onBlur={() => onHint(null)}
          >
            <Icon aria-hidden="true" />
          </button>
        ) : null
      })}
    </>
  )
})

/** A short list of favorites, then every Lucide icon behind a search field. */
export default function NotebookIconPicker({
  value,
  color,
  disabled,
  onChange,
}: {
  value: NotebookIcon
  color: string
  disabled?: boolean
  onChange: (icon: NotebookIcon) => void
}) {
  // The virtual rows and the CSS grid must agree on how many touch targets fit.
  const columns = platform.mobile ? 6 : 11
  const rowHeight = platform.mobile ? 44 : 30
  const visibleRows = platform.mobile ? 4 : 5
  const catalog = useLucideCatalog()
  const scroll = useRef<HTMLDivElement>(null)
  const [query, setQuery] = useState('')
  const [hint, setHint] = useState<string | null>(null)
  const names = useMemo(() => search(query), [query])
  const rows = Math.ceil(names.length / columns)
  const virtual = useVirtualizer({
    count: rows,
    getScrollElement: () => scroll.current,
    estimateSize: () => rowHeight,
    overscan: 4,
    initialRect: { width: 0, height: rowHeight * visibleRows },
  })
  useEffect(() => {
    scroll.current?.scrollTo?.({ top: 0 })
  }, [query])

  const accent = notebookColorValue(color)
  const selected = lucideNameForNotebookIcon(value)
  const status = !catalog
    ? 'Loading icons…'
    : !names.length
      ? `No icons match “${query.trim()}”`
      : hint
        ? label(hint)
        : query.trim()
          ? `${names.length.toLocaleString()} of ${lucideIconNames.length.toLocaleString()} icons`
          : `${lucideIconNames.length.toLocaleString()} icons`

  return (
    <div className="notebook-icon-picker">
      <div className="notebook-icons">
        {notebookIconOptions.map(({ id, label: text, icon: Icon }) => (
          <AppTooltip instant label={text} disabled={disabled} key={id}>
            <button
              type="button"
              className="icon-btn notebook-icon"
              aria-label={text}
              aria-pressed={value === id}
              style={value === id ? { color: accent } : undefined}
              onClick={() => onChange(id)}
            >
              <Icon aria-hidden="true" />
            </button>
          </AppTooltip>
        ))}
      </div>
      <div className="field-shell">
        <Search aria-hidden="true" />
        <input
          type="search"
          aria-label="Search icons"
          placeholder="Search all icons"
          autoComplete="off"
          spellCheck={false}
          value={query}
          onChange={(event) => setQuery(event.target.value)}
        />
      </div>
      <div ref={scroll} className="catalog-scroll" style={{ height: rowHeight * visibleRows }}>
        {catalog && (
          <div className="catalog-grid" style={{ height: virtual.getTotalSize() }}>
            {virtual.getVirtualItems().map((row) => (
              <div
                key={row.index}
                className="catalog-row"
                style={{ height: rowHeight, transform: `translateY(${row.start}px)` }}
              >
                <IconRow
                  names={names.slice(row.index * columns, (row.index + 1) * columns)}
                  selected={selected}
                  color={accent}
                  catalog={catalog}
                  onPick={onChange}
                  onHint={setHint}
                />
              </div>
            ))}
          </div>
        )}
      </div>
      <p className="field-help catalog-status" aria-live="polite">
        {status}
      </p>
    </div>
  )
}
