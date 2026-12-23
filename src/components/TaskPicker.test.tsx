// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeAll, expect, it, vi } from 'vitest'
import { Editor } from '@tiptap/core'
import { writingExtensions } from '../editor/extensions'
import { markdownExtensions, serializeMarkdown } from '../editor/markdown'
import { projectStore } from '../projects/store'
import { noteMentionsTask } from '../projects/mentions'
import { defaultAppearance } from '../storage/library'
import { today } from '../projects/model'
import { addDays } from '../projects/schedule'
import { platform } from '../platform'
import TaskPicker from './TaskPicker'

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
Element.prototype.scrollIntoView = vi.fn()
vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockReturnValue(null)
Range.prototype.getClientRects = () => [] as unknown as DOMRectList
Range.prototype.getBoundingClientRect = () => new DOMRect()

let root: ReturnType<typeof createRoot> | undefined
let host: HTMLDivElement
let editor: Editor

const picker = () => document.querySelector<HTMLElement>('.task-picker')
const taskInput = () => picker()?.querySelector<HTMLInputElement>('.new-task-input') ?? null
const mentions = (instance: Editor) => {
  const found: { taskId: string; fallbackTitle: string }[] = []
  instance.state.doc.descendants((node) => {
    if (node.type.name === 'taskReference') found.push(node.attrs as (typeof found)[number])
  })
  return found
}

async function mount(markdown = false, readOnly = false) {
  editor = new Editor({
    extensions: markdown ? markdownExtensions : writingExtensions,
    content: '<p></p>',
    editable: !readOnly,
  })
  host = document.createElement('div')
  document.body.append(host)
  host.append(editor.view.dom)
  root = createRoot(host.appendChild(document.createElement('div')))
  await act(async () => {
    root!.render(<TaskPicker editor={editor} readOnly={readOnly} appearance={defaultAppearance} />)
  })
  editor.view.focus()
}

async function typeInEditor(text: string) {
  await act(async () => {
    editor.commands.insertContent(text)
  })
}

async function editorKey(key: string) {
  await act(async () => {
    const event = new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true })
    editor.view.someProp('handleKeyDown', (handle) => handle(editor.view, event))
  })
}

async function setInputValue(input: HTMLInputElement, value: string) {
  const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!
  await act(async () => {
    setter.call(input, value)
    input.dispatchEvent(new Event('input', { bubbles: true }))
  })
}

beforeAll(() => projectStore.open())

afterEach(async () => {
  if (root) await act(async () => root!.unmount())
  platform.mobile = false
  root = undefined
  editor?.destroy()
  host?.remove()
})

it.each([false, true])(
  'creates an Inbox task with smart input via /task and inserts a mention (Markdown: %s)',
  async (markdown) => {
    await mount(markdown)
    await typeInEditor('Next: /task')
    const options = [...document.querySelectorAll<HTMLElement>('.slash-menu:not([hidden]) .slash-option')]
    expect(options.map((option) => option.getAttribute('aria-label'))).toEqual(['Task'])

    await editorKey('Enter')
    expect(picker()).not.toBeNull()
    expect(document.activeElement).toBe(taskInput())
    expect(document.querySelector('.slash-menu:not([hidden])')).toBeNull()

    await setInputValue(taskInput()!, 'Ship release tomorrow #work')
    await act(async () => {
      picker()!.querySelector<HTMLFormElement>('form.new-task')!.requestSubmit()
    })

    expect(picker()).toBeNull()
    const [mention] = mentions(editor)
    expect(mention).toBeDefined()
    expect(mention.fallbackTitle).toBe('Ship release')
    const created = projectStore.getSnapshot().tasks.find((t) => t.id === mention.taskId)!
    expect(created).toMatchObject({
      title: 'Ship release',
      projectId: null,
      status: 'todo',
      dueDate: addDays(today(), 1),
      tags: ['work'],
    })
    expect(editor.getText()).toBe('Next: Ship release ')
    expect(noteMentionsTask({ content: editor.getJSON() }, created.id)).toBe(true)
    if (markdown) {
      expect(serializeMarkdown(editor.getJSON())).toContain(`(stash://task/${created.id})`)
    }

    await act(async () => {
      editor.commands.undo()
    })
    expect(editor.getText()).toBe('Next: /task')
    expect(mentions(editor)).toEqual([])
  },
)

it('closes on Escape without creating a task or reopening the slash menu', async () => {
  await mount()
  const before = projectStore.getSnapshot().tasks.length
  await typeInEditor('/task')
  await editorKey('Enter')
  expect(picker()).not.toBeNull()

  await setInputValue(taskInput()!, 'Draft task')
  await act(async () => {
    taskInput()!.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true, cancelable: true }))
  })

  expect(picker()).toBeNull()
  expect(editor.getText()).toBe('/task')
  expect(projectStore.getSnapshot().tasks.length).toBe(before)
  expect(document.activeElement).toBe(editor.view.dom)
  expect(document.querySelector('.slash-menu:not([hidden])')).toBeNull()
})

it('keeps the task popover open while using the nested date options popover', async () => {
  await mount()
  await typeInEditor('/task')
  await editorKey('Enter')
  await setInputValue(taskInput()!, 'Pay invoice')

  const trigger = picker()!.querySelector<HTMLButtonElement>('.smart-task-date-trigger')!
  await act(async () => trigger.click())
  const optionsPopover = document.querySelector<HTMLElement>('.smart-date-popover')
  expect(optionsPopover).not.toBeNull()

  const todayButton = [...optionsPopover!.querySelectorAll<HTMLButtonElement>('button')].find(
    (btn) => btn.querySelector('.smart-date-preset-name')?.textContent === 'Today',
  )!
  await act(async () => todayButton.click())
  expect(picker()).not.toBeNull()

  await act(async () => {
    picker()!.querySelector<HTMLFormElement>('form.new-task')!.requestSubmit()
  })

  const [mention] = mentions(editor)
  expect(mention).toBeDefined()
  const created = projectStore.getSnapshot().tasks.find((t) => t.id === mention.taskId)!
  expect(created).toMatchObject({
    title: 'Pay invoice',
    projectId: null,
    dueDate: today(),
  })
})

it('opens the mobile task sheet from /task, picks a day and inserts one reference', async () => {
  platform.mobile = true
  await mount()
  await typeInEditor('Next: /task')
  await act(async () => {
    await editorKey('Enter')
    await import('../mobile/MobileTaskPicker')
  })
  expect(picker()).toBeNull()
  const sheet = document.querySelector<HTMLElement>('.mobile-sheet')!
  const input = sheet.querySelector<HTMLInputElement>('.new-task-input')!
  await setInputValue(input, 'Pay invoice')
  await act(async () => sheet.querySelector<HTMLButtonElement>('.is-date')!.click())
  const button = [...sheet.querySelectorAll<HTMLButtonElement>('.mobile-when-presets button')]
    .find((option) => option.textContent?.startsWith('Tomorrow'))!
  await act(async () => button.click())
  await act(async () => input.form!.requestSubmit())
  expect(document.querySelector('.mobile-sheet')).toBeNull()
  const references = mentions(editor)
  expect(references).toHaveLength(1)
  const task = projectStore.getSnapshot().tasks.find((t) => t.id === references[0].taskId)
  expect(task).toMatchObject({ title: 'Pay invoice', dueDate: addDays(today(), 1) })
  expect(editor.getText()).toBe('Next: Pay invoice ')
})

it('does not open in a read-only editor', async () => {
  await mount(false, true)
  await act(async () => {
    editor.view.dom.dispatchEvent(
      new CustomEvent('writing-task-picker', { detail: { range: { from: 1, to: 1 } } }),
    )
  })
  expect(picker()).toBeNull()
})
