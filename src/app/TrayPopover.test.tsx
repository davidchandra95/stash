// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it } from 'vitest'
import { AppTooltipProvider } from '../components/AppTooltip'
import TrayPopover from './TrayPopover'

let host: HTMLDivElement
let root: Root

beforeEach(() => {
  host = document.createElement('div')
  document.body.appendChild(host)
  root = createRoot(host)
})

afterEach(() => {
  act(() => root.unmount())
  host.remove()
})

async function renderPopover() {
  await act(async () => {
    root.render(
      <AppTooltipProvider>
        <TrayPopover />
      </AppTooltipProvider>,
    )
  })
  // Allow preview stores (`projectStore.open()`, `habitStore.open()`) to resolve.
  await act(async () => {
    await Promise.resolve()
  })
}

describe('TrayPopover', () => {
  it('renders Today view with quick-add task and switches to Notes view', async () => {
    await renderPopover()
    expect(host.querySelector('.tray-title')?.textContent).toBe('Today')
    const taskInput = host.querySelector<HTMLInputElement>('.tray-quick-input')
    expect(taskInput?.placeholder).toContain('Add task')

    const notesTab = Array.from(host.querySelectorAll<HTMLButtonElement>('[role="tab"]')).find(
      (btn) => btn.textContent?.includes('Notes'),
    )
    expect(notesTab).toBeTruthy()
    await act(async () => {
      notesTab!.click()
    })
    expect(host.querySelector('.tray-title')?.textContent).toBe('Notes')
    const noteInput = host.querySelector<HTMLInputElement>('.tray-quick-input')
    expect(noteInput?.placeholder).toBe('Quick note…')
  })

  it('adds a task from the Today quick-add input', async () => {
    await renderPopover()
    const input = host.querySelector<HTMLInputElement>('.tray-quick-input')!
    const form = host.querySelector<HTMLFormElement>('.tray-quick-form')!
    await act(async () => {
      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!
      setter.call(input, 'Buy coffee beans')
      input.dispatchEvent(new Event('input', { bubbles: true }))
    })
    await act(async () => {
      form.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true }))
    })
    expect(host.textContent).toContain('Buy coffee beans')
  })
})
