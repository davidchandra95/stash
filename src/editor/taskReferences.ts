import { effectiveDueDate, subscribeDisplayZone } from '../projects/schedule'
import { Node, type Editor } from '@tiptap/core'
import { Plugin, PluginKey, TextSelection, type Selection } from '@tiptap/pm/state'
import type { Node as DocumentNode, NodeType } from '@tiptap/pm/model'
import { closeHistory } from '@tiptap/pm/history'
import { hideMenu } from '../motion'
import { platform } from '../platform'
import { attachDomTooltip } from '../components/AppTooltip'
import { noteLinkContext, validNoteId } from './noteReferences'
import { projectStore } from '../projects/store'
import { createInboxTasks, toggleTask, toggleTaskDoing } from '../projects/actions'
import { dueState, formatTaskTiming, priorities, type Task } from '../projects/model'
import { hasUpcomingReminder } from '../projects/reminders'
import { formatRepeat } from '../projects/repeat'
import { checklistProgress } from '../projects/checklist'
import { tagTone } from '../tags'

/**
 * A mention of a task. The note stores only the task ID (plus a title for when the task isn't
 * available); the checkbox, title and due date always come from the task record, so every note
 * that mentions a task shows its current state and ticking one never rewrites a note.
 */
export const taskLinkPrefix = 'stash://task/'
export const taskLink = (id: string) => `${taskLinkPrefix}${id}`
export function taskIdFromLink(href: string) {
  if (!href.startsWith(taskLinkPrefix)) return null
  const id = href.slice(taskLinkPrefix.length)
  return validNoteId(id) ? id : null
}

const taskLookupCache = new WeakMap<readonly Task[], Map<string, Task>>()
const findTask = (id: string) => {
  const { tasks, ready } = projectStore.getSnapshot()
  let lookup = taskLookupCache.get(tasks)
  if (!lookup) {
    lookup = new Map(tasks.map((task) => [task.id, task]))
    taskLookupCache.set(tasks, lookup)
  }
  return { task: lookup.get(id), ready }
}
export function taskTitle(id: string, fallback: string) {
  return findTask(id).task?.title || fallback || 'Task'
}

/** Open tasks first, then finished ones; prefix matches before other matches. */
export function taskSuggestions(tasks: Task[], query: string, limit = 8) {
  const q = query.trim().toLocaleLowerCase()
  const title = (t: Task) => t.title.toLocaleLowerCase()
  const open = (t: Task) => (t.status === 'todo' || t.status === 'doing' ? 0 : 1)
  const rank = (t: Task) => (!q ? 0 : title(t).startsWith(q) ? 0 : 1)
  return tasks
    .filter((t) => t.deletedAt === null && title(t).includes(q))
    .sort((a, b) => open(a) - open(b) || rank(a) - rank(b) || b.updated - a.updated)
    .slice(0, limit)
}

/**
 * `@query` at the caret, where `@` starts a word. Touch keyboards compose every word, so on
 * mobile the query is read during composition too; otherwise the picker would close at the
 * first letter.
 */
export function mentionMatch(editor: Editor) {
  const { $from, empty } = editor.state.selection
  if (
    !empty ||
    !$from.parent.isTextblock ||
    $from.parent.type.spec.code ||
    (editor.view.composing && !platform.mobile) ||
    $from.marks().some((mark) => mark.type.name === 'code')
  )
    return null
  let hasAt = false
  for (let i = 0; i < $from.parent.childCount; i++) {
    const child = $from.parent.child(i)
    if (child.isText && child.text!.includes('@')) {
      hasAt = true
      break
    }
  }
  if (!hasAt) return null
  const before = $from.parent.textBetween(0, $from.parentOffset, '\n', '￼')
  const result = /(^|[\s([{"'“‘])@([^\n@￼]{0,60})$/.exec(before)
  if (!result) return null
  const at = result.index + result[1].length
  return { from: $from.start() + at, to: $from.pos, query: result[2] }
}

const maxTitleLength = 500
const maxTasksAtOnce = 50
export interface TaskSource {
  from: number
  to: number
  title: string
  /** The checklist item this replaces entirely; its box gives way to the mention's. */
  item: { pos: number; checked: boolean; doing: boolean } | null
}
/**
 * The text a selection would turn into tasks, one per line. A caret stands for its whole
 * checklist item. Lines holding anything a title can't carry (images, mentions, inline
 * checkboxes) stay out, because replacing them would lose it.
 */
export function taskSources(doc: DocumentNode, selection: Selection, mention: NodeType) {
  if (!(selection instanceof TextSelection)) return []
  const { from, to, empty } = selection
  const sources: TaskSource[] = []
  doc.nodesBetween(from, to, (node, pos) => {
    if (!node.isTextblock) return true
    const start = pos + 1,
      end = start + node.content.size,
      $start = doc.resolve(start),
      parent = $start.node(-1),
      checklist = parent.type.name === 'mixedListItem' && parent.attrs.kind === 'task' && $start.index(-1) === 0
    if ((empty && !checklist) || !node.type.contentMatch.matchType(mention)) return false
    const a = empty ? start : Math.max(from, start),
      b = empty ? end : Math.min(to, end)
    let plain = true
    doc.nodesBetween(a, b, (inner) => {
      if (inner.isInline && !inner.isText && inner.type.name !== 'hardBreak') plain = false
    })
    // With every leaf one character wide, string offsets match document positions.
    const text = (x: number, y: number) => doc.textBetween(x, y, ' ', ' ')
    const raw = text(a, b),
      title = raw.trim().replace(/\s+/g, ' ')
    if (!plain || !title || [...title].length > maxTitleLength) return false
    const trimmedFrom = a + raw.length - raw.trimStart().length,
      trimmedTo = b - (raw.length - raw.trimEnd().length),
      whole = !text(start, a).trim() && !text(b, end).trim()
    sources.push({
      from: trimmedFrom,
      to: trimmedTo,
      title,
      item:
        checklist && whole
          ? {
              pos: $start.before(-1),
              checked: Boolean(parent.attrs.checked),
              doing: Boolean(parent.attrs.doing),
            }
          : null,
    })
    return false
  })
  return sources.length > maxTasksAtOnce ? [] : sources
}

/** Runs after the keyboard commits its composition; replacing composing text would bring it back. */
export function afterComposition(editor: Editor, run: () => void) {
  if (!editor.view.composing) {
    run()
    return
  }
  editor.view.dom.blur()
  setTimeout(() => {
    editor.commands.focus()
    run()
  }, 60)
}

declare module '@tiptap/core' {
  interface Commands<ReturnType> {
    taskReference: {
      /** Turns the selected text or current checklist item into tasks and mentions them in place. */
      createTaskFromSelection: () => ReturnType
    }
  }
}

const checkIcon =
  '<svg class="ui-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M20 6 9 17l-5-5"/></svg>'
const calendarIcon =
  '<svg class="ui-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M8 2v3"/><path d="M16 2v3"/><rect x="3" y="3" width="18" height="18" rx="2"/><path d="M3 9h18"/></svg>'
const bellIcon =
  '<svg class="ui-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M10.268 21a2 2 0 0 0 3.464 0"/><path d="M3.262 15.326A1 1 0 0 0 4 17h16a1 1 0 0 0 .74-1.673C19.41 13.956 18 12.499 18 8A6 6 0 0 0 6 8c0 4.499-1.411 5.956-2.738 7.326"/></svg>'
const repeatIcon =
  '<svg class="ui-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m17 2 4 4-4 4"/><path d="M3 11v-1a4 4 0 0 1 4-4h14"/><path d="m7 22-4-4 4-4"/><path d="M21 13v1a4 4 0 0 1-4 4H3"/></svg>'
const listChecksIcon =
  '<svg class="ui-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M13 5h8"/><path d="M13 12h8"/><path d="M13 19h8"/><path d="m3 17 2 2 4-4"/><path d="m3 7 2 2 4-4"/></svg>'

function svgElement(markup: string) {
  const template = document.createElement('template')
  template.innerHTML = markup
  return template.content.firstElementChild!
}
export const taskReferenceKey = new PluginKey('taskReferences')
export const TaskReference = Node.create({
  name: 'taskReference',
  inline: true,
  group: 'inline',
  atom: true,
  selectable: true,
  priority: 1500,
  addAttributes() {
    return {
      taskId: {
        default: '',
        validate: (value: unknown) => {
          if (!validNoteId(value)) throw Error('Invalid task reference ID')
        },
      },
      fallbackTitle: { default: 'Task', validate: 'string' },
    }
  },
  parseHTML() {
    return [
      {
        tag: 'span[data-task-id]',
        getAttrs: (element) => {
          const id = element.getAttribute('data-task-id')
          return validNoteId(id) ? { taskId: id, fallbackTitle: element.textContent || 'Task' } : false
        },
      },
    ]
  },
  addCommands() {
    return {
      createTaskFromSelection:
        () =>
        ({ tr, dispatch, editor }) => {
          if (!editor.isEditable || !projectStore.getSnapshot().ready) return false
          const sources = taskSources(tr.doc, tr.selection, this.type)
          if (!sources.length) return false
          if (!dispatch) return true
          const tasks = createInboxTasks(
            sources.map(({ title, item }) => ({
              title,
              done: !!item?.checked,
              doing: !!item?.doing,
            })),
          )
          closeHistory(tr)
          // Back to front, so earlier positions stay valid.
          sources.forEach((_, index) => {
            const at = sources.length - 1 - index,
              { from, to, item } = sources[at],
              task = tasks[at]
            tr.replaceWith(from, to, this.type.create({ taskId: task.id, fallbackTitle: task.title }))
            if (item)
              tr.setNodeMarkup(item.pos, undefined, {
                ...tr.doc.nodeAt(item.pos)!.attrs,
                kind: 'bullet',
                checked: false,
                doing: false,
              })
          })
          const last = sources[sources.length - 1]
          const shift = sources
            .slice(0, -1)
            .reduce((sum, { from, to }) => sum + to - from - 1, 0)
          tr.setSelection(TextSelection.create(tr.doc, last.from - shift + 1))
          tr.scrollIntoView()
          return true
        },
    }
  },
  renderHTML({ node }) {
    return [
      'span',
      { 'data-task-id': node.attrs.taskId, class: 'task-ref' },
      taskTitle(node.attrs.taskId, node.attrs.fallbackTitle),
    ]
  },
  renderText({ node }) {
    return taskTitle(node.attrs.taskId, node.attrs.fallbackTitle)
  },
  addNodeView() {
    return ({ node, editor }) => {
      let current = node
      const dom = document.createElement('span')
      const check = document.createElement('button')
      const title = document.createElement('span')
      const meta = document.createElement('span')
      dom.className = 'task-ref'
      dom.contentEditable = 'false'
      check.type = 'button'
      check.setAttribute('role', 'checkbox')
      title.className = 'task-ref-title'
      title.setAttribute('role', 'link')
      title.tabIndex = 0
      meta.className = 'task-ref-meta'
      dom.append(check, title, meta)
      const tooltip = attachDomTooltip(title)
      let metaTooltips: ReturnType<typeof attachDomTooltip>[] = []
      const clearMetaTooltips = () => {
        metaTooltips.forEach((item) => item.destroy())
        metaTooltips = []
      }
      const addMetaTooltip = (element: HTMLElement, label: string) => {
        const tip = attachDomTooltip(element)
        tip.update(label)
        metaTooltips.push(tip)
      }
      let initialized = false
      let lastTask: Task | undefined
      let lastReady = false
      let lastEditable = false
      let lastTaskId = ''
      let lastFallbackTitle = ''
      const refresh = (force = false) => {
        const { task, ready } = findTask(current.attrs.taskId)
        if (
          !force &&
          initialized &&
          task === lastTask &&
          ready === lastReady &&
          editor.isEditable === lastEditable &&
          current.attrs.taskId === lastTaskId &&
          current.attrs.fallbackTitle === lastFallbackTitle
        )
          return
        initialized = true
        lastTask = task
        lastReady = ready
        lastEditable = editor.isEditable
        lastTaskId = current.attrs.taskId
        lastFallbackTitle = current.attrs.fallbackTitle
        clearMetaTooltips()
        const missing = ready && (!task || task.deletedAt !== null)
        const label = task?.title || current.attrs.fallbackTitle || 'Task'
        dom.dataset.taskId = current.attrs.taskId
        dom.dataset.status = missing ? 'missing' : (task?.status ?? 'todo')
        check.className = `task-check is-${task?.status ?? 'todo'}`
        check.disabled = !task || missing || !editor.isEditable
        check.setAttribute(
          'aria-checked',
          task?.status === 'done' ? 'true' : task?.status === 'doing' ? 'mixed' : 'false',
        )
        check.setAttribute('aria-label', `${task?.status === 'done' ? 'Reopen' : 'Complete'} “${label}”`)
        check.innerHTML = task?.status === 'done' ? checkIcon : ''
        title.textContent = label
        meta.replaceChildren()
        if (missing) {
          meta.className = 'task-ref-meta is-missing'
          meta.textContent = task ? 'Deleted task' : 'Task not found'
          meta.hidden = false
        } else if (task) {
          meta.className = 'task-ref-meta'
          if (effectiveDueDate(task) || task.schedule) {
            const timing = formatTaskTiming(task)
            if (timing) {
              const due = document.createElement('span')
              due.className = `task-due is-${dueState(task)}`
              due.append(svgElement(calendarIcon), document.createTextNode(timing))
              if (hasUpcomingReminder(task)) {
                const reminder = document.createElement('span')
                reminder.className = 'task-reminder-mark'
                reminder.setAttribute('role', 'img')
                reminder.setAttribute('aria-label', 'Reminder set')
                reminder.append(svgElement(bellIcon))
                due.append(reminder)
              }
              meta.append(due)
            }
          }
          if (task.repeat) {
            const repeatLabel = `Repeats: ${formatRepeat(task.repeat)}`
            const repeat = document.createElement('span')
            repeat.className = 'task-due'
            repeat.setAttribute('role', 'img')
            repeat.setAttribute('aria-label', repeatLabel)
            repeat.append(svgElement(repeatIcon))
            addMetaTooltip(repeat, repeatLabel)
            meta.append(repeat)
          }
          const { done, total } = checklistProgress(task)
          if (total > 0) {
            const subtaskLabel = `${done} of ${total} subtasks done`
            const subtasks = document.createElement('span')
            subtasks.className = `task-due task-subtasks${done === total ? ' is-complete' : ''}`
            subtasks.setAttribute('role', 'img')
            subtasks.setAttribute('aria-label', subtaskLabel)
            subtasks.append(svgElement(listChecksIcon), document.createTextNode(`${done}/${total}`))
            addMetaTooltip(subtasks, subtaskLabel)
            meta.append(subtasks)
          }
          if (task.priority > 0) {
            const priorityLabel = `${priorities[task.priority].label} priority`
            const priority = document.createElement('span')
            priority.className = 'task-priority'
            priority.setAttribute('role', 'img')
            priority.setAttribute('aria-label', priorityLabel)
            const bars = document.createElement('span')
            bars.className = 'priority-bars'
            bars.dataset.priority = String(task.priority)
            bars.setAttribute('aria-hidden', 'true')
            bars.append(
              document.createElement('i'),
              document.createElement('i'),
              document.createElement('i'),
            )
            priority.append(bars)
            addMetaTooltip(priority, priorityLabel)
            meta.append(priority)
          }
          const tags = task.tags ?? []
          if (tags.length) {
            const tagGroup = document.createElement('span')
            tagGroup.className = 'task-tags'
            tagGroup.title = tags.map((tag) => `#${tag}`).join(' ')
            tags.slice(0, 2).forEach((tag) => {
              const chip = document.createElement('span')
              chip.className = 'chip'
              chip.dataset.tone = tagTone(tag)
              chip.dataset.tag = tag
              chip.textContent = `#${tag}`
              tagGroup.append(chip)
            })
            if (tags.length > 2) {
              const more = document.createElement('span')
              more.className = 'chip'
              more.textContent = `+${tags.length - 2}`
              tagGroup.append(more)
            }
            meta.append(tagGroup)
          }
          meta.hidden = !meta.childNodes.length
        } else {
          meta.className = 'task-ref-meta'
          meta.hidden = true
        }
        tooltip.update(missing ? label : `Open task: ${label}`)
      }
      check.onmousedown = (event) => event.preventDefault()
      check.onclick = (event) => {
        event.preventDefault()
        const { task } = findTask(current.attrs.taskId)
        if (task && task.deletedAt === null) {
          if (event.shiftKey) toggleTaskDoing(task)
          else toggleTask(task)
        }
      }
      const open = () => {
        const { task } = findTask(current.attrs.taskId)
        if (task && task.deletedAt === null) noteLinkContext(editor)?.openTask?.(task.id)
      }
      title.onclick = (event) => {
        event.preventDefault()
        open()
      }
      title.onkeydown = (event) => {
        if (event.key === 'Enter' || event.key === ' ') {
          event.preventDefault()
          event.stopPropagation()
          open()
        }
      }
      const unsubscribe = projectStore.subscribe(() => refresh())
      const unsubscribeZone = subscribeDisplayZone(() => refresh(true))
      refresh(true)
      return {
        dom,
        ignoreMutation: () => true,
        stopEvent: (event) =>
          (event.type === 'click' || event.type === 'keydown' || event.type === 'mousedown') &&
          (event.target === check || event.target === title || check.contains(event.target as globalThis.Node)),
        update: (next) => {
          if (next.type !== current.type) return false
          current = next
          refresh()
          return true
        },
        destroy: () => {
          unsubscribe()
          unsubscribeZone()
          clearMetaTooltips()
          tooltip.destroy()
        },
      }
    }
  },
  addProseMirrorPlugins() {
    const editor = this.editor
    let menu: HTMLDivElement | undefined,
      selected = 0,
      previous = '',
      dismissed: number | null = null,
      active = true,
      menuOpen = false
    const match = () => {
      const m = mentionMatch(editor)
      return m && m.from !== dismissed && projectStore.getSnapshot().ready ? m : null
    }
    const options = () => {
      const m = match()
      return m ? taskSuggestions(projectStore.getSnapshot().tasks, m.query) : []
    }
    const hide = () => {
      if (!menuOpen && (!menu || menu.hidden)) return
      menuOpen = false
      if (menu) hideMenu(menu)
      if (!menu || editor.view.dom.getAttribute('aria-controls') === menu.id) {
        editor.view.dom.removeAttribute('aria-activedescendant')
        editor.view.dom.removeAttribute('aria-controls')
      }
    }
    const position = () => {
      if (!menu || menu.hidden) return
      const m = match()
      if (!m) return
      const rect = editor.view.coordsAtPos(m.from)
      menu.style.left = `${Math.max(8, Math.min(rect.left, innerWidth - menu.offsetWidth - 8))}px`
      menu.style.top = `${Math.max(8, rect.bottom + menu.offsetHeight + 8 < innerHeight ? rect.bottom + 5 : rect.top - menu.offsetHeight - 5)}px`
    }
    const insert = (task: Task) => {
      const m = mentionMatch(editor)
      if (!m) return
      editor.view.dispatch(closeHistory(editor.state.tr))
      editor
        .chain()
        .focus()
        .insertContentAt({ from: m.from, to: m.to }, [
          { type: 'taskReference', attrs: { taskId: task.id, fallbackTitle: task.title } },
          { type: 'text', text: ' ' },
        ])
        .run()
      editor.view.dispatch(closeHistory(editor.state.tr))
      hide()
    }
    const choose = (index: number) => {
      const task = options()[index]
      if (!match() || !task) return
      afterComposition(editor, () => insert(task))
    }
    const render = () => {
      if (!menu) return
      const m = match()
      const rows = m && active ? options() : []
      // No empty state: `@` followed by ordinary text shouldn't keep a menu open.
      if (!rows.length) {
        hide()
        return
      }
      const key = `${m!.from}:${m!.query}`
      if (key !== previous) {
        selected = 0
        previous = key
      }
      selected = Math.max(0, Math.min(selected, rows.length - 1))
      const { projects } = projectStore.getSnapshot()
      menu.replaceChildren()
      menu.hidden = false
      menuOpen = true
      const heading = document.createElement('div')
      heading.className = 'task-mention-heading'
      heading.textContent = 'Tasks'
      menu.append(heading)
      rows.forEach((task, index) => {
        const button = document.createElement('button')
        button.type = 'button'
        button.id = `${menu!.id}-${index}`
        button.className = 'slash-option note-link-option task-mention-option'
        button.setAttribute('role', 'option')
        button.setAttribute('aria-selected', String(index === selected))
        const box = document.createElement('span'),
          title = document.createElement('span'),
          detail = document.createElement('span')
        box.className = `task-check is-${task.status}`
        box.setAttribute('aria-hidden', 'true')
        if (task.status === 'done') box.innerHTML = checkIcon
        title.className = 'note-link-title'
        detail.className = 'note-link-detail'
        title.textContent = task.title
        detail.textContent = projects.find((p) => p.id === task.projectId)?.name ?? 'Inbox'
        button.dataset.status = task.status
        button.append(box, title, detail)
        button.onmousedown = (e) => e.preventDefault()
        button.onclick = () => choose(index)
        button.onmouseenter = () => {
          selected = index
          menu
            ?.querySelectorAll('[role=option]')
            .forEach((el, i) => el.setAttribute('aria-selected', String(i === index)))
        }
        menu!.append(button)
      })
      editor.view.dom.setAttribute('aria-controls', menu.id)
      editor.view.dom.setAttribute('aria-activedescendant', `${menu.id}-${selected}`)
      menu.querySelector('[aria-selected=true]')?.scrollIntoView?.({ block: 'nearest' })
      position()
    }
    return [
      new Plugin({
        key: taskReferenceKey,
        props: {
          handleKeyDown: (_view, event) => {
            if (event.isComposing || editor.view.composing) return false
            const m = match()
            if (!m || !active || menu?.hidden !== false) return false
            if (event.key === 'Escape') {
              dismissed = m.from
              hide()
              return true
            }
            const rows = options()
            if (!rows.length) return false
            if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
              selected =
                (selected + (event.key === 'ArrowDown' ? 1 : -1) + rows.length) % rows.length
              render()
              return true
            }
            if (event.key === 'Enter' || event.key === 'Tab') {
              choose(selected)
              return true
            }
            return false
          },
          handleDOMEvents: {
            blur: () => {
              active = false
              hide()
              return false
            },
            focus: () => {
              active = true
              render()
              return false
            },
            compositionstart: () => {
              if (!platform.mobile) hide()
              return false
            },
          },
        },
        view: (view) => {
          menu = document.createElement('div')
          menu.className = 'slash-menu task-mention-menu'
          menu.id = `task-mentions-${crypto.randomUUID()}`
          menu.setAttribute('role', 'listbox')
          menu.setAttribute('aria-label', 'Mention a task')
          menu.hidden = true
          document.body.append(menu)
          const deactivate = () => {
            active = false
            hide()
          }
          view.dom.addEventListener('writing-deactivate', deactivate)
          window.addEventListener('resize', position)
          document.addEventListener('scroll', position, true)
          return {
            update: (_view, oldState) => {
              if (
                dismissed !== null &&
                (oldState.selection.$from.start() !== editor.state.selection.$from.start() ||
                  !mentionMatch(editor))
              )
                dismissed = null
              render()
            },
            destroy: () => {
              view.dom.removeEventListener('writing-deactivate', deactivate)
              window.removeEventListener('resize', position)
              document.removeEventListener('scroll', position, true)
              menu?.remove()
            },
          }
        },
      }),
    ]
  },
})
