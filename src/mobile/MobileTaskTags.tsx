import { useLayoutEffect, useMemo, useRef, useState } from 'react'
import { Check, Tag, X } from '../icons'
import { updateTask } from '../projects/actions'
import { taskTags, type Task } from '../projects/model'
import { maxTags } from '../projects/TaskTags'
import { tagTone, taskTagName } from '../tags'
import MobilePopup from './MobilePopup'

function TagChip({ tag, removable = false }: { tag: string; removable?: boolean }) {
  return (
    <span className="chip" data-tone={tagTone(tag)} data-tag={tag}>
      <span className="truncate">{tag}</span>
      {removable && <X aria-hidden="true" />}
    </span>
  )
}

type Props = { task: Task; tasks: Task[]; disabled: boolean }

export default function MobileTaskTags({ task, tasks, disabled }: Props) {
  const anchor = useRef<HTMLButtonElement>(null)
  const [open, setOpen] = useState(false)
  const tags = task.tags ?? []
  const close = () => setOpen(false)
  const [position, setPosition] = useState<{
    side: 'top' | 'bottom'
    sideOffset: number
    maxHeight: number
  }>()
  // Keep the entry next to the field as matches change. On rotation the keyboard
  // can cover the field completely, so clamp the entry to the visible viewport.
  useLayoutEffect(() => {
    const field = anchor.current
    if (!field || !open) return
    const viewport = window.visualViewport
    const place = () => {
      const top = viewport?.offsetTop ?? 0
      const height = viewport?.height ?? window.innerHeight
      const bounds = field.getBoundingClientRect()
      const above = bounds.top - top
      const below = top + height - bounds.bottom
      // Prefer the space away from the keyboard if it can fit three lines of
      // chips and one suggestion. Scroll extra matches instead of flipping.
      const margin = 10
      const gap = 4
      const frame = 14 // 6px padding and 1px border on each side
      const useTop = above >= 4 * 44 + margin + gap + frame || above > below
      const side = useTop ? 'top' : 'bottom'
      const room = useTop ? above : below
      const sideOffset = Math.max(gap, room - height + margin)
      const maxHeight = Math.max(0, room - sideOffset - margin - frame)
      setPosition((old) =>
        old?.side === side && old.sideOffset === sideOffset && old.maxHeight === maxHeight
          ? old
          : { side, sideOffset, maxHeight },
      )
    }
    place()
    const resize = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(place)
    resize?.observe(field)
    viewport?.addEventListener('resize', place)
    window.addEventListener('resize', place)
    return () => {
      resize?.disconnect()
      viewport?.removeEventListener('resize', place)
      window.removeEventListener('resize', place)
    }
  }, [open])
  return (
    <>
      <label htmlFor="mobile-task-tags">
        <Tag aria-hidden="true" />
        Tags
      </label>
      <button
        id="mobile-task-tags"
        type="button"
        ref={anchor}
        className={`mobile-task-value mobile-task-tags${tags.length ? '' : ' is-empty'}`}
        aria-label={tags.length ? `Tags: ${tags.join(', ')}` : 'Add tags'}
        aria-haspopup="dialog"
        aria-expanded={open}
        disabled={disabled}
        onClick={() => setOpen(true)}
      >
        {tags.length ? tags.map((tag) => <TagChip tag={tag} key={tag} />) : 'Add tag'}
      </button>
      {open && !disabled && (
        <MobilePopup
          anchor={anchor}
          title="Edit tags"
          close={close}
          side={position?.side}
          sideOffset={position?.sideOffset}
        >
          <TagPicker task={task} tasks={tasks} close={close} maxHeight={position?.maxHeight} />
        </MobilePopup>
      )}
    </>
  )
}

function TagPicker({
  task,
  tasks,
  close,
  maxHeight,
}: {
  task: Task
  tasks: Task[]
  close: () => void
  maxHeight?: number
}) {
  const [draft, setDraft] = useState('')
  const entry = useRef<HTMLDivElement>(null)
  const input = useRef<HTMLInputElement>(null)
  const tags = task.tags ?? []
  const full = tags.length >= maxTags
  const query = taskTagName(draft)
  const available = useMemo(() => taskTags(tasks), [tasks])
  const matches = available.filter((tag) => !tags.includes(tag) && (!query || tag.includes(query)))
  const create = query && !available.includes(query)
  const add = (tag: string) => {
    if (!full && !tags.includes(tag)) updateTask(task, { tags: [...tags, tag] })
    setDraft('')
    input.current?.focus({ preventScroll: true })
  }
  const remove = (tag: string) => {
    updateTask(task, { tags: tags.filter((value) => value !== tag) })
  }
  // Keep the input visible after the selected chips wrap to another line.
  useLayoutEffect(() => {
    const box = entry.current
    if (box) box.scrollTop = box.scrollHeight
  }, [tags.length])

  return (
    <div className="mobile-tag-picker" style={{ maxHeight }}>
      <div className="mobile-tag-top">
        <div className="mobile-tag-entry" ref={entry}>
          {tags.map((tag) => (
            <button
              key={tag}
              type="button"
              aria-label={`Remove tag ${tag}`}
              onMouseDown={(event) => event.preventDefault()}
              onClick={() => remove(tag)}
            >
              <TagChip tag={tag} removable />
            </button>
          ))}
          <input
            ref={input}
            autoFocus
            aria-label="Find or create a tag"
            placeholder={
              full ? `${maxTags} tags max` : tags.length ? 'Add tag' : 'Find or create a tag'
            }
            disabled={full}
            value={draft}
            maxLength={50}
            autoComplete="off"
            autoCapitalize="none"
            autoCorrect="off"
            enterKeyHint={query ? 'enter' : 'done'}
            onChange={(event) => {
              const value = event.target.value
              if (value.endsWith(',') && !(event.nativeEvent as InputEvent).isComposing) {
                const tag = taskTagName(value.slice(0, -1))
                if (tag) add(tag)
                else setDraft('')
              } else setDraft(value)
            }}
            onKeyDown={(event) => {
              if (event.nativeEvent.isComposing) return
              if (event.key === 'Enter') {
                event.preventDefault()
                if (query) add(query)
                else close()
              } else if (event.key === 'Backspace' && !draft && tags.length) {
                remove(tags[tags.length - 1])
              }
            }}
          />
        </div>
        <button
          className="mobile-tag-done"
          type="button"
          aria-label="Done editing tags"
          onClick={() => {
            if (query) add(query)
            close()
          }}
        >
          <Check aria-hidden="true" />
        </button>
      </div>
      {!full && (create || matches.length > 0) && (
        <div
          className="mobile-tag-options"
          role="group"
          aria-label="Tag options"
          onMouseDown={(event) => event.preventDefault()}
        >
          {create && (
            <button type="button" onClick={() => add(query)}>
              Create <TagChip tag={query} />
            </button>
          )}
          {matches.map((tag) => (
            <button key={tag} type="button" onClick={() => add(tag)}>
              <TagChip tag={tag} />
            </button>
          ))}
        </div>
      )}
    </div>
  )
}
