import AppTooltip from './AppTooltip'
import { useShortcutActions } from '../useShortcuts'
import { MotionPresence, motion } from '../motion'
import {
  useCallback,
  useContext,
  useEffect,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
} from 'react'
import type { HTMLAttributes, RefObject } from 'react'
import { createPortal } from 'react-dom'
import { useEditorState, type Editor } from '@tiptap/react'
import type { Node as ProseMirrorNode } from '@tiptap/pm/model'
import type { Transaction } from '@tiptap/pm/state'
import { Mapping } from '@tiptap/pm/transform'
import { replaceBodyText } from '../editor/replace'
import { ChevronDown, ChevronRight, ChevronUp, Search, X } from '../icons'
import type { Note } from '../model'
import { SplitEditorContext, sessionEditor } from './noteEditorView'
import { retainEditorView } from '../editor/lifecycle'
import { referenceTitle } from '../editor/noteReferences'
import { foldedHeadings, toggleHeadingFold } from '../editor/headingFolds'
import { resolveMatch, type MatchNavigation } from '../search'
import {
  clearReveals,
  documentMatches,
  literalMatches,
  outline,
  scrollToPosition,
  scrollToMatch,
  setFind,
  type HeadingEntry,
} from '../editor/noteTools'

/** The title highlights beside this editor, since two groups can each show a title. */
const titleHighlights = (editor: Editor) =>
  editor.view.dom.closest('.note-article')?.querySelector<HTMLElement>('.note-title-highlights') ??
  document.querySelector<HTMLElement>('.note-title-highlights')

/** How long typing must pause before the table of contents follows the document. */
export const outlineDelayMs = 150

type OutlineSnapshot = { editor: Editor; doc: ProseMirrorNode; folds: number[] }
const snapshotOf = (editor: Editor): OutlineSnapshot => ({
  editor,
  doc: editor.state.doc,
  folds: foldedHeadings(editor.state),
})
/**
 * The document and folds the table of contents shows. Rebuilding the outline on every
 * keystroke was a large share of typing cost, so edits update it once typing pauses; other
 * transactions, such as folding, update it at once. `onMap` receives the positions mapping
 * from the previous snapshot so outline-local state stays aligned with it.
 */
function useOutlineSnapshot(
  editor: Editor,
  enabled: boolean,
  onMap: (mapping: Mapping) => void,
) {
  const [snapshot, setSnapshot] = useState(() => snapshotOf(editor))
  const flush = useRef(() => {})
  const map = useRef(onMap)
  map.current = onMap
  useLayoutEffect(() => {
    if (!enabled) {
      flush.current = () => {}
      return
    }
    let timer: ReturnType<typeof setTimeout> | undefined
    let pending = new Mapping()
    const publish = () => {
      clearTimeout(timer)
      timer = undefined
      if (editor.isDestroyed) return
      if (pending.maps.length) map.current(pending)
      pending = new Mapping()
      const next = snapshotOf(editor)
      setSnapshot((previous) =>
        previous.editor === next.editor &&
        previous.doc === next.doc &&
        previous.folds.join() === next.folds.join()
          ? previous
          : next,
      )
    }
    const onTransaction = ({ transaction }: { transaction: Transaction }) => {
      if (!transaction.docChanged) return publish()
      pending.appendMapping(transaction.mapping)
      clearTimeout(timer)
      timer = setTimeout(publish, outlineDelayMs)
    }
    flush.current = () => {
      if (timer !== undefined) publish()
    }
    publish()
    editor.on('transaction', onTransaction)
    return () => {
      clearTimeout(timer)
      flush.current = () => {}
      editor.off('transaction', onTransaction)
    }
  }, [editor, enabled])
  const flushNow = useCallback(() => flush.current(), [])
  // The subscription can still hold the previous editor's snapshot during a tab switch.
  return [snapshot.editor === editor ? snapshot : snapshotOf(editor), flushNow] as const
}

export default function NoteTools({
  note,
  contentsOpen,
  findOpen,
  onFindOpenChange,
  disabled,
  readOnly = false,
  contentsDividerProps,
  contentsMode = 'docked',
  onContentsOpenChange,
  contentsLauncher,
  focusContentsOnOpen = false,
  searchNavigation,
  searchNotes = [note],
  onSearchNavigationComplete,
}: {
  note: Note
  contentsOpen: boolean
  findOpen: boolean
  onFindOpenChange: (open: boolean) => void
  disabled: boolean
  readOnly?: boolean
  searchNavigation?: MatchNavigation | null
  searchNotes?: Note[]
  onSearchNavigationComplete?: () => void
  contentsDividerProps?: HTMLAttributes<HTMLDivElement>
  contentsMode?: 'docked' | 'overlay'
  onContentsOpenChange?: (open: boolean) => void
  contentsLauncher?: RefObject<HTMLButtonElement | null>
  focusContentsOnOpen?: boolean
}) {
  const split = useContext(SplitEditorContext)
  const editor = sessionEditor(split)(note.id, note.content, undefined, !!note.source)
  useLayoutEffect(() => retainEditorView(editor), [editor])
  const [query, setQuery] = useState('')
  // Only Find reads the live document; the outline follows its own snapshot. Re-rendering on
  // every keystroke otherwise is wasted work.
  const followDocument = findOpen && !!query
  useEditorState({
    editor,
    selector: ({ editor }) => (followDocument ? editor.state.doc : null),
    equalityFn: Object.is,
  })
  // The subscription can still hold the previous editor's snapshot during a tab switch.
  // Always calculate positions against the currently mounted editor.
  const doc = editor.state.doc
  const [collapsed, setCollapsed] = useState<Set<number>>(new Set())
  const [outlineState, flushOutline] = useOutlineSnapshot(editor, contentsOpen, (mapping) =>
    setCollapsed(
      (old) =>
        new Set(
          [...old].flatMap((pos) => {
            const mapped = mapping.mapResult(pos)
            return mapped.deleted ? [] : [mapped.pos]
          }),
        ),
    ),
  )
  const outlineDoc = outlineState.doc
  // The outline is only read while the contents are shown.
  const headings = useMemo(
    () => (contentsOpen ? outline(outlineDoc) : []),
    [outlineDoc, contentsOpen],
  )
  // Sections folded in the note also collapse here.
  const folded = useMemo(() => new Set(outlineState.folds), [outlineState.folds])
  const [replaceOpen, setReplaceOpen] = useState(false)
  const [replacement, setReplacement] = useState('')
  const replacementInput = useRef<HTMLInputElement>(null)
  const [index, setIndex] = useState(0)
  const [navigationError, setNavigationError] = useState('')
  const pendingReveal = useRef<import('../editor/searchText').DocumentMatch | null>(null)
  const handledNavigation = useRef<MatchNavigation | null>(null)
  const [visibleSections, setVisibleSections] = useState<Set<number>>(new Set())
  const [activeSection, setActiveSection] = useState<number | null>(null)
  const input = useRef<HTMLInputElement>(null)
  const [slot, setSlot] = useState<Element | null>(null)
  const [titleSlot, setTitleSlot] = useState<Element | null>(null)
  const contents = useRef<HTMLElement>(null)
  const closeContents = () => {
    onContentsOpenChange?.(false)
    contentsLauncher?.current?.focus({ preventScroll: true })
  }
  useEffect(() => {
    if (contentsOpen && focusContentsOnOpen)
      (
        contents.current?.querySelector<HTMLElement>('.outline-heading') ??
        contents.current?.querySelector<HTMLElement>('button')
      )?.focus({ preventScroll: true })
    // Resizing or changing display mode must not move keyboard focus.
  }, [contentsOpen])
  useEffect(() => {
    if (!contentsOpen || contentsMode !== 'overlay' || !onContentsOpenChange) return
    const outside = (event: globalThis.PointerEvent) => {
      if (!(event.target instanceof Node)) return
      if (
        contents.current?.contains(event.target) ||
        contentsLauncher?.current?.contains(event.target)
      )
        return
      // Portaled controls sit above the non-modal outline and own their dismissal.
      if (
        event.target instanceof Element &&
        event.target.closest(
          '[role="dialog"], [role="alertdialog"], [role="menu"], [data-radix-popper-content-wrapper]',
        )
      )
        return
      closeContents()
    }
    const escape = (event: globalThis.KeyboardEvent) => {
      if (event.key !== 'Escape') return
      // A tooltip on an outline item can consume Escape; close both together.
      if (
        event.defaultPrevented &&
        !(event.target instanceof Node && contents.current?.contains(event.target))
      )
        return
      if (
        document.querySelector(
          '[role="dialog"]:not([inert]), [role="alertdialog"]:not([inert]), [role="menu"]:not([inert]), .slash-menu:not([hidden])',
        )
      )
        return
      event.preventDefault()
      closeContents()
    }
    const outlineEscape = (event: globalThis.KeyboardEvent) => {
      // Tooltip dismissal can stop bubbling before the outline sees Escape.
      if (event.target instanceof Node && contents.current?.contains(event.target)) escape(event)
    }
    document.addEventListener('pointerdown', outside)
    document.addEventListener('keydown', escape)
    document.addEventListener('keydown', outlineEscape, true)
    return () => {
      document.removeEventListener('pointerdown', outside)
      document.removeEventListener('keydown', escape)
      document.removeEventListener('keydown', outlineEscape, true)
    }
  }, [contentsOpen, contentsMode, onContentsOpenChange, contentsLauncher])
  const titleMatches = useMemo(
    () => literalMatches(note.title, findOpen ? query : ''),
    [note.title, findOpen, query],
  )
  const bodyMatches = useMemo(
    () =>
      documentMatches(doc, findOpen ? query : '', (id, fallback) =>
        referenceTitle(editor, id, fallback),
      ),
    [doc, findOpen, query, editor, searchNotes],
  )
  const total = titleMatches.length + bodyMatches.length
  const current = Math.min(index, Math.max(0, total - 1))
  useEffect(() => {
    setCollapsed(new Set())
    setIndex(0)
    setNavigationError('')
    setReplaceOpen(false)
    setReplacement('')
    pendingReveal.current = null
    handledNavigation.current = null
    return () => {
      if (editor.isDestroyed) return
      setFind(editor, '', -1)
      clearReveals(editor)
    }
  }, [editor])
  useLayoutEffect(() => {
    if (editor.isDestroyed) return
    setFind(editor, findOpen ? query : '', current - titleMatches.length)
  }, [editor, findOpen, query, current, titleMatches.length])
  useEffect(() => {
    if (findOpen) input.current?.focus()
  }, [findOpen, editor])
  useShortcutActions(
    {
      find: () => {
        onFindOpenChange(true)
        input.current?.focus()
        input.current?.select()
      },
    },
    disabled,
  )
  useEffect(() => {
    if (!contentsOpen) return
    const scroll = editor.view.dom.closest('.note-scroll')
    if (!scroll) return
    const flat: HeadingEntry[] = []
    const visit = (entries: HeadingEntry[]) =>
      entries.forEach((heading) => {
        flat.push(heading)
        visit(heading.children)
      })
    visit(headings)
    const update = () => {
      if (editor.isDestroyed) return
      const viewport = scroll.getBoundingClientRect()
      const editorBottom = editor.view.dom.getBoundingClientRect().bottom
      const visible = new Set<number>()
      let pending: { pos: number; top: number } | null = null
      for (const heading of flat) {
        const element = editor.view.nodeDOM(heading.pos)
        if (!(element instanceof HTMLElement) || !element.getClientRects().length) continue
        const top = element.getBoundingClientRect().top
        if (pending) {
          if (pending.top < viewport.bottom && top > viewport.top) visible.add(pending.pos)
          pending = null
        }
        // Headings are in document order; once one starts below the viewport, later ones do too.
        if (top >= viewport.bottom) break
        pending = { pos: heading.pos, top }
      }
      if (pending && pending.top < viewport.bottom && editorBottom > viewport.top)
        visible.add(pending.pos)
      setVisibleSections((previous) =>
        previous.size === visible.size && [...visible].every((pos) => previous.has(pos))
          ? previous
          : visible,
      )
      const primary = visible.size ? [...visible][0] : null
      setActiveSection((previous) => (previous === primary ? previous : primary))
    }
    let frame = 0
    const scheduleUpdate = () => {
      if (frame) return
      frame = requestAnimationFrame(() => {
        frame = 0
        update()
      })
    }
    update()
    // Browsers already coalesce scroll events per frame; throttle resize/line-wrap observers.
    scroll.addEventListener('scroll', update, { passive: true })
    window.addEventListener('resize', scheduleUpdate)
    const resize =
      typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(scheduleUpdate)
    resize?.observe(scroll)
    resize?.observe(editor.view.dom)
    return () => {
      if (frame) cancelAnimationFrame(frame)
      scroll.removeEventListener('scroll', update)
      window.removeEventListener('resize', scheduleUpdate)
      resize?.disconnect()
    }
  }, [editor, outlineDoc, headings, contentsOpen])
  useEffect(() => {
    if (!contentsOpen || activeSection === null) return
    const row = contents.current?.querySelector<HTMLElement>('.outline-row[data-active="true"]')
    row?.scrollIntoView({ block: 'nearest' })
  }, [activeSection, contentsOpen])
  const revealMatch = (value: number) => {
    if (!total) return
    const next = (value + total) % total
    setIndex(next)
    if (next < titleMatches.length) {
      const title =
        editor.view.dom
          .closest('.note-article')
          ?.querySelector<HTMLTextAreaElement | HTMLInputElement>('.note-title') ??
        document.querySelector<HTMLTextAreaElement | HTMLInputElement>('.note-title')
      title?.scrollIntoView({ block: 'center' })
      const highlights = titleHighlights(editor)
      const mark = highlights?.querySelectorAll<HTMLElement>('mark')[next]
      if (title && highlights && mark) {
        title.scrollLeft = Math.max(0, mark.offsetLeft - title.clientWidth / 2)
        highlights.scrollLeft = title.scrollLeft
      }
    } else scrollToMatch(editor, bodyMatches[next - titleMatches.length])
  }
  // Jump as a query changes, but keep the find field focused while typing.
  useEffect(() => {
    if (findOpen && query && total && !navigationError) revealMatch(current)
  }, [query, findOpen, editor, total, navigationError])
  useEffect(() => {
    if (
      !searchNavigation ||
      searchNavigation.noteId !== note.id ||
      disabled ||
      handledNavigation.current === searchNavigation
    )
      return
    handledNavigation.current = searchNavigation
    const match = resolveMatch(editor.state.doc, searchNavigation, searchNotes)
    setQuery(searchNavigation.query)
    if (match) {
      const matches = documentMatches(editor.state.doc, searchNavigation.query, (id, fallback) =>
        referenceTitle(editor, id, fallback),
      )
      const bodyIndex = matches.findIndex(
        (candidate) => candidate.from === match.from && candidate.offset === match.offset,
      )
      const titleCount = literalMatches(note.title, searchNavigation.query).length
      setIndex(titleCount + bodyIndex)
      pendingReveal.current = match
      setNavigationError('')
    } else {
      setNavigationError('This match changed. Search again to find its current location.')
    }
    onSearchNavigationComplete?.()
  }, [
    searchNavigation,
    editor,
    note.id,
    disabled,
    searchNotes,
    note.title,
    onSearchNavigationComplete,
  ])
  useEffect(() => {
    const match = pendingReveal.current
    if (!match || !findOpen || !slot) return
    pendingReveal.current = null
    scrollToMatch(editor, match)
    input.current?.focus({ preventScroll: true })
  })
  const writesBlocked = disabled || readOnly || !!note.trashed || !editor.isEditable
  const activeBodyMatch = bodyMatches[current - titleMatches.length]
  const replace = (all: boolean) => {
    if (writesBlocked || editor.isDestroyed) return
    // Re-read the document and title matches immediately before any write.
    const freshTitle = literalMatches(note.title, query)
    const freshBody = documentMatches(editor.state.doc, query, (id, fallback) =>
      referenceTitle(editor, id, fallback),
    )
    const match = freshBody[current - freshTitle.length]
    if (!all && (!match || match.atom)) return
    const result = replaceBodyText(editor, query, replacement, all ? undefined : match)
    if (result) {
      const next = documentMatches(editor.state.doc, query, (id, fallback) =>
        referenceTitle(editor, id, fallback),
      )
      const nextIndex = next.findIndex((candidate) => candidate.from >= result.next)
      setIndex(nextIndex >= 0 ? freshTitle.length + nextIndex : 0)
      setNavigationError('')
    }
    replacementInput.current?.focus({ preventScroll: true })
  }
  const close = () => {
    onFindOpenChange(false)
    editor.view.focus()
  }
  const tree = (entries: HeadingEntry[]) => (
    <ul>
      {entries.map((heading) => {
        const closed = collapsed.has(heading.pos) || folded.has(heading.pos)
        return (
          <li key={heading.pos}>
            <div
              className="outline-row"
              data-visible={visibleSections.has(heading.pos) || undefined}
              data-active={activeSection === heading.pos ? 'true' : undefined}
            >
              {heading.children.length ? (
                <button
                  className="outline-disclosure"
                  aria-label={`${closed ? 'Expand' : 'Collapse'} ${heading.title}`}
                  aria-expanded={!closed}
                  onClick={() => {
                    // Expanding a section folded in the note unfolds it there as well.
                    if (folded.has(heading.pos)) toggleHeadingFold(editor, heading.pos)
                    setCollapsed((old) => {
                      const next = new Set(old)
                      if (closed) next.delete(heading.pos)
                      else next.add(heading.pos)
                      return next
                    })
                  }}
                >
                  <ChevronRight aria-hidden="true" />
                </button>
              ) : (
                <span className="outline-disclosure" aria-hidden="true" />
              )}
              <AppTooltip
                label={heading.number ? `${heading.number} ${heading.title}` : heading.title}
              >
                <button
                  className="outline-heading"
                  onClick={() => {
                    scrollToPosition(editor, heading.pos + 1, 'top')
                    if (contentsMode === 'overlay') closeContents()
                  }}
                >
                  {heading.number && <span className="outline-number">{heading.number} </span>}
                  {heading.title}
                </button>
              </AppTooltip>
            </div>
            {heading.children.length > 0 && (
              <MotionPresence open={!closed} collapse duration={motion.collapse} initial={false}>
                <div>{tree(heading.children)}</div>
              </MotionPresence>
            )}
          </li>
        )
      })}
    </ul>
  )
  // Rendering is skipped on renders that change nothing here, such as plain typing.
  const outlineTree = useMemo(
    () =>
      headings.length ? (
        <nav aria-label="Note headings" className="outline-tree">
          {tree(headings)}
        </nav>
      ) : (
        <p className="outline-empty">Headings in this note appear here.</p>
      ),
    // `tree` reads these values and the props that closing the contents uses.
    [
      headings,
      collapsed,
      folded,
      visibleSections,
      activeSection,
      editor,
      contentsMode,
      onContentsOpenChange,
      contentsLauncher,
    ],
  )
  useLayoutEffect(() => {
    setSlot(document.getElementById('note-find-slot'))
    setTitleSlot(titleHighlights(editor))
  }, [note.id])
  useEffect(() => {
    if (findOpen) input.current?.focus()
  }, [slot, findOpen])
  const markedTitle = () => {
    const pieces = []
    let last = 0
    titleMatches.forEach((match, i) => {
      pieces.push(
        note.title.slice(last, match.from),
        <mark key={i} className={current === i ? 'current-match' : ''}>
          {note.title.slice(match.from, match.to)}
        </mark>,
      )
      last = match.to
    })
    pieces.push(note.title.slice(last))
    return pieces
  }
  return (
    <>
      {slot &&
        createPortal(
          <MotionPresence open={findOpen} collapse duration={motion.find}>
            <div className="find-bar" role="search" aria-label="Find in current note">
              <div className="find-row">
                <button
                  className="icon-btn icon-btn-sm find-replace-toggle"
                  aria-label="Show replacement"
                  aria-expanded={replaceOpen}
                  disabled={disabled}
                  onClick={() => setReplaceOpen((open) => !open)}
                >
                  <ChevronRight aria-hidden="true" />
                </button>
                <label className="field-shell find-field">
                  <Search aria-hidden="true" />
                  <input
                    ref={input}
                    value={query}
                    disabled={disabled}
                    aria-label="Find in current note"
                    placeholder="Find in note"
                    onChange={(event) => {
                      setQuery(event.target.value)
                      setIndex(0)
                      setNavigationError('')
                    }}
                    onKeyDown={(event) => {
                      if (event.nativeEvent.isComposing) return
                      if (event.key === 'Enter') {
                        event.preventDefault()
                        revealMatch(current + (event.shiftKey ? -1 : 1))
                      }
                      if (event.key === 'Escape') {
                        event.preventDefault()
                        event.stopPropagation()
                        close()
                      }
                    }}
                  />
                  <span className="find-count" role="status">
                    {total ? `${current + 1} of ${total}` : query ? 'No matches' : ''}
                  </span>
                </label>
                <span className="find-nav">
                  <button
                    className="icon-btn icon-btn-sm"
                    aria-label="Previous match"
                    disabled={!total || disabled}
                    onClick={() => revealMatch(current - 1)}
                  >
                    <ChevronUp aria-hidden="true" />
                  </button>
                  <button
                    className="icon-btn icon-btn-sm"
                    aria-label="Next match"
                    disabled={!total || disabled}
                    onClick={() => revealMatch(current + 1)}
                  >
                    <ChevronDown aria-hidden="true" />
                  </button>
                </span>
                <button className="btn btn-sm" aria-label="Close find" onClick={close}>
                  Done
                </button>
              </div>
              {replaceOpen && (
                <div className="find-row find-replace-row">
                  <input
                    ref={replacementInput}
                    className="field find-field"
                    aria-label="Replace with"
                    placeholder="Replace with"
                    value={replacement}
                    disabled={writesBlocked}
                    onChange={(event) => setReplacement(event.target.value)}
                    onKeyDown={(event) => {
                      if (event.nativeEvent.isComposing) return
                      if (event.key === 'Enter') {
                        event.preventDefault()
                        replace(event.shiftKey)
                      }
                      if (event.key === 'Escape') {
                        event.preventDefault()
                        event.stopPropagation()
                        close()
                      }
                    }}
                  />
                  <button
                    className="btn btn-sm"
                    disabled={writesBlocked || !activeBodyMatch || !!activeBodyMatch.atom}
                    onClick={() => replace(false)}
                  >
                    Replace
                  </button>
                  <button
                    className="btn btn-sm"
                    disabled={writesBlocked || !bodyMatches.some((match) => !match.atom)}
                    onClick={() => replace(true)}
                  >
                    Replace all
                  </button>
                </div>
              )}
            </div>
          </MotionPresence>,
          slot,
        )}
      {findOpen && navigationError && (
        <p className="pane-banner find-error" role="status">
          {navigationError}
        </p>
      )}
      {titleSlot && createPortal(markedTitle(), titleSlot)}
      {contentsOpen && contentsMode === 'docked' && contentsDividerProps && (
        <div {...contentsDividerProps} />
      )}
      <MotionPresence open={contentsOpen} duration={motion.contents}>
        <aside
          ref={contents}
          id={onContentsOpenChange ? 'note-contents' : undefined}
          className="note-outline"
          aria-label="Table of contents"
          data-mode={contentsMode}
          // Positions from a pending edit must be current before an outline control acts.
          onPointerDownCapture={flushOutline}
          onFocusCapture={flushOutline}
        >
          <header className="outline-header">
            <h2>Contents</h2>
            {onContentsOpenChange && (
              <AppTooltip instant label="Close table of contents">
                <button
                  className="icon-btn icon-btn-sm"
                  aria-label="Close table of contents"
                  onClick={closeContents}
                >
                  <X aria-hidden="true" />
                </button>
              </AppTooltip>
            )}
          </header>
          {outlineTree}
        </aside>
      </MotionPresence>
    </>
  )
}
