// @vitest-environment jsdom
import { afterEach, describe, expect, it } from 'vitest'
import { Editor } from '@tiptap/core'
import { writingExtensions } from './extensions'
import { parseMarkdown, serializeMarkdown, validateMarkdown } from './markdown'
import { mentionMatch, taskIdFromLink, taskSuggestions } from './taskReferences'
import { noteMentionsTask } from '../projects/mentions'
import { platform } from '../platform'
import { projectStore } from '../projects/store'
import type { Task } from '../projects/model'

const task = (id: string, title: string, fields: Partial<Task> = {}): Task => ({
  id,
  title,
  description: '',
  status: 'todo',
  projectId: null,
  priority: 0,
  startDate: null,
  dueDate: null,
  dueTime: null,
  completedAt: null,
  sort: 1,
  deletedAt: null,
  created: 1,
  updated: 1,
  revision: 1,
  ...fields,
})

const editors: Editor[] = []
afterEach(() => {
  while (editors.length) editors.pop()?.destroy()
})

function editorWith(text: string) {
  const editor = new Editor({ extensions: writingExtensions, content: `<p>${text}</p>` })
  editors.push(editor)
  editor.commands.focus('end')
  return editor
}

describe('@ mentions', () => {
  it('opens only where @ starts a word', () => {
    expect(mentionMatch(editorWith('Ask @lau'))?.query).toBe('lau')
    expect(mentionMatch(editorWith('@'))?.query).toBe('')
    expect(mentionMatch(editorWith('(@launch email'))?.query).toBe('launch email')
    expect(mentionMatch(editorWith('mail me at ana@example'))).toBeNull()
    expect(mentionMatch(editorWith('no mention'))).toBeNull()
  })

  it('reads the query during composition only on mobile, where every word composes', () => {
    const editor = editorWith('Ask @lau')
    editor.view.dom.dispatchEvent(new CompositionEvent('compositionstart', { bubbles: true }))
    expect(editor.view.composing).toBe(true)
    expect(mentionMatch(editor)).toBeNull()
    platform.mobile = true
    expect(mentionMatch(editor)?.query).toBe('lau')
    platform.mobile = false
  })

  it('suggests open tasks before finished ones, prefix matches first', () => {
    const tasks = [
      task('a', 'Plan launch party', { updated: 3 }),
      task('b', 'Launch checklist draft', { status: 'done', updated: 9 }),
      task('c', 'Launch announcement email', { updated: 1 }),
      task('d', 'Launch deleted', { deletedAt: 5 }),
    ]
    expect(taskSuggestions(tasks, 'lau').map((t) => t.id)).toEqual(['c', 'a', 'b'])
    expect(taskSuggestions(tasks, '').map((t) => t.id)).toEqual(['a', 'c', 'b'])
  })

  it('reads task links', () => {
    expect(taskIdFromLink('stash://task/abc-1')).toBe('abc-1')
    expect(taskIdFromLink('stash://task/../x')).toBeNull()
    expect(taskIdFromLink('upnote2://note/abc')).toBeNull()
  })
})

describe('task mentions in Markdown', () => {
  it('round-trips a mention as a stash link', () => {
    const doc = parseMarkdown('Copy: [Write homepage copy](stash://task/t1) first.\n')
    const mention = doc.content?.[0].content?.find((node) => node.type === 'taskReference')
    expect(mention?.attrs).toMatchObject({ taskId: 't1', fallbackTitle: 'Write homepage copy' })
    expect(() => validateMarkdown(doc)).not.toThrow()
    expect(serializeMarkdown(doc)).toContain('[Write homepage copy](stash://task/t1)')
  })

  it('leaves other links alone', () => {
    const doc = parseMarkdown('[Site](https://example.com) and [Bad](stash://task/../x)\n')
    expect(JSON.stringify(doc)).not.toContain('taskReference')
  })

  it('finds mentions in native and linked notes', () => {
    const content = {
      type: 'doc',
      content: [
        {
          type: 'paragraph',
          content: [{ type: 'taskReference', attrs: { taskId: 't1', fallbackTitle: 'x' } }],
        },
      ],
    }
    expect(noteMentionsTask({ content, source: null }, 't1')).toBe(true)
    expect(noteMentionsTask({ content, source: null }, 't')).toBe(false)
    const source = {
      rootId: 'r',
      relativePath: 'a.md',
      fingerprint: 'f',
      markdown: '[x](stash://task/t1)',
    }
    expect(noteMentionsTask({ content, source }, 't1')).toBe(true)
    expect(noteMentionsTask({ content, source }, 't')).toBe(false)
  })
})

describe('task mention chip metadata', () => {
  it('renders timing, reminder, repeat, subtasks, priority, and tags matching task list rows', async () => {
    await projectStore.open()
    const start = Date.now() + 3_600_000
    const dueDate = new Date(start).toISOString().slice(0, 10)
    const item = task('meta-1', 'this is a test task that must be done', {
      dueDate,
      schedule: { kind: 'range', start, end: start + 1_800_000, timeZone: 'UTC' },
      reminders: [15],
      repeat: { unit: 'week', interval: 1, from: 'schedule' },
      checklist: [
        { id: 'c1', title: 'One', done: true },
        { id: 'c2', title: 'Two', done: false },
      ],
      priority: 3,
      tags: ['work', 'urgent', 'extra'],
    })
    await projectStore.save({ tasks: [item] })
    const editor = new Editor({
      extensions: writingExtensions,
      content: {
        type: 'doc',
        content: [
          {
            type: 'paragraph',
            content: [{ type: 'taskReference', attrs: { taskId: 'meta-1', fallbackTitle: 'Fallback' } }],
          },
        ],
      },
    })
    const chip = editor.view.dom.querySelector<HTMLElement>('.task-ref')!
    const meta = chip.querySelector<HTMLElement>('.task-ref-meta')!
    expect(meta.hidden).toBe(false)
    expect(meta.querySelector('.task-due')?.textContent).toContain('Work')
    expect(meta.querySelector('.task-reminder-mark')).toBeTruthy()
    expect(meta.querySelector('[aria-label^="Repeats:"]')).toBeTruthy()
    expect(meta.querySelector('.task-subtasks')?.textContent).toBe('1/2')
    expect(meta.querySelector('.priority-bars')?.getAttribute('data-priority')).toBe('3')
    const chips = [...meta.querySelectorAll('.task-tags .chip')].map((el) => el.textContent)
    expect(chips).toEqual(['#work', '#urgent', '+1'])
    editor.destroy()
  })

  it('hides metadata when a task has none, and shows status when deleted', async () => {
    await projectStore.open()
    const plain = task('plain-1', 'Plain task')
    const deleted = task('del-1', 'Old task', { deletedAt: 100 })
    await projectStore.save({ tasks: [plain, deleted] })
    const editor = new Editor({
      extensions: writingExtensions,
      content: {
        type: 'doc',
        content: [
          {
            type: 'paragraph',
            content: [
              { type: 'taskReference', attrs: { taskId: 'plain-1', fallbackTitle: 'Plain' } },
              { type: 'taskReference', attrs: { taskId: 'del-1', fallbackTitle: 'Old' } },
              { type: 'taskReference', attrs: { taskId: 'missing-1', fallbackTitle: 'Gone' } },
            ],
          },
        ],
      },
    })
    const refs = [...editor.view.dom.querySelectorAll<HTMLElement>('.task-ref')]
    expect(refs[0].querySelector<HTMLElement>('.task-ref-meta')!.hidden).toBe(true)
    expect(refs[1].dataset.status).toBe('missing')
    expect(refs[1].querySelector<HTMLElement>('.task-ref-meta')!.textContent).toBe('Deleted task')
    expect(refs[2].dataset.status).toBe('missing')
    expect(refs[2].querySelector<HTMLElement>('.task-ref-meta')!.textContent).toBe('Task not found')
    editor.destroy()
  })

  it('toggles doing status on shift-click and completes on normal click inside a note', async () => {
    await projectStore.open()
    const item = task('shift-1', 'Draft release notes', { status: 'todo' })
    await projectStore.save({ tasks: [item] })
    const editor = new Editor({
      extensions: writingExtensions,
      content: {
        type: 'doc',
        content: [
          {
            type: 'paragraph',
            content: [{ type: 'taskReference', attrs: { taskId: 'shift-1', fallbackTitle: 'Draft' } }],
          },
        ],
      },
    })
    editors.push(editor)
    const ref = editor.view.dom.querySelector<HTMLElement>('.task-ref')!
    const check = ref.querySelector<HTMLButtonElement>('.task-check')!
    const shiftClick = () =>
      check.dispatchEvent(new MouseEvent('click', { bubbles: true, shiftKey: true }))

    // todo -> shift-click -> doing
    shiftClick()
    expect(ref.dataset.status).toBe('doing')
    expect(check.getAttribute('aria-checked')).toBe('mixed')

    // doing -> shift-click -> todo
    shiftClick()
    expect(ref.dataset.status).toBe('todo')
    expect(check.getAttribute('aria-checked')).toBe('false')

    // doing -> normal click -> done
    shiftClick()
    check.click()
    expect(ref.dataset.status).toBe('done')
    expect(check.getAttribute('aria-checked')).toBe('true')

    // done -> shift-click -> doing
    shiftClick()
    expect(ref.dataset.status).toBe('doing')
    expect(check.getAttribute('aria-checked')).toBe('mixed')
  })
})
