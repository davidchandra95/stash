// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import App from './App'
import { library } from './storage/useLibrary'

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
Element.prototype.scrollIntoView = vi.fn()
Range.prototype.getClientRects = () => [] as unknown as DOMRectList
Range.prototype.getBoundingClientRect = () =>
  ({ left: 0, right: 0, top: 0, bottom: 0, width: 0, height: 0 }) as DOMRect

let host: HTMLDivElement | undefined
let root: ReturnType<typeof createRoot> | undefined

async function mount(configured: boolean, syncError = '') {
  vi.spyOn(library, 'getSnapshot').mockReturnValue({
    ...library.getSnapshot(),
    preview: false,
    syncStatus: {
      url: 'https://example.test',
      configured,
      lastSuccess: null,
      pending: 0,
      warnings: [],
    },
    syncError,
  })
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
  await act(async () => root!.render(<App />))
}

const accountButton = () =>
  host!.querySelector<HTMLButtonElement>('button[aria-label="Account & workspace"]')!
const settingsTitle = () => document.querySelector('[role="dialog"] .settings-title')?.textContent

async function openAccountMenu() {
  await act(async () => {
    accountButton().dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, button: 0 }))
  })
}

function menuItem(startsWith: string) {
  return [...document.querySelectorAll<HTMLElement>('[role="menuitem"]')].find((item) =>
    item.textContent?.startsWith(startsWith),
  )!
}

afterEach(async () => {
  if (root) await act(async () => root!.unmount())
  host?.remove()
  host = undefined
  root = undefined
  vi.restoreAllMocks()
})

it('opens Sync settings from the account menu when no connection exists', async () => {
  await mount(false)
  const sync = vi.spyOn(library, 'sync').mockResolvedValue()
  await openAccountMenu()
  expect(document.querySelector('.account-menu-status')?.textContent).toBe('Sync is off')
  await act(async () => {
    menuItem('Sync').click()
    await vi.dynamicImportSettled()
  })
  const dialog = document.querySelector('[role="dialog"]')!
  expect(dialog).not.toBeNull()
  expect(settingsTitle()).toBe('Sync')
  expect(dialog.querySelector('#sync-server-url')).not.toBeNull()
  expect(sync).not.toHaveBeenCalled()
})

it('shows a sync failure in the workspace notice and retries from there and the account menu', async () => {
  await mount(true, 'Network unavailable')
  const sync = vi.spyOn(library, 'sync').mockResolvedValue()
  const alert = host!.querySelector<HTMLElement>('.notices .notice[role="alert"]')!
  expect(alert.textContent).toContain('Couldn’t sync')
  expect(alert.textContent).toContain('Network unavailable')
  const retry = [...alert.querySelectorAll<HTMLButtonElement>('button')].find(
    (button) => button.textContent === 'Retry sync',
  )!
  await act(async () => retry.click())
  expect(sync).toHaveBeenCalledTimes(1)
  await openAccountMenu()
  expect(document.querySelector('.account-menu-status')?.textContent).toBe('Couldn’t sync')
  await act(async () => menuItem('Sync').click())
  expect(sync).toHaveBeenCalledTimes(2)
  expect(document.querySelector('[role="dialog"]')).toBeNull()
})

it('opens Trash and Settings on Appearance from the account menu', async () => {
  await mount(true)
  await act(async () =>
    host!
      .querySelector('button[aria-label="Sort and view options"]')!
      .dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, button: 0 })),
  )
  await act(async () =>
    [...document.querySelectorAll<HTMLElement>('[role="menuitem"]')]
      .find((item) => item.textContent === 'Hide notes list')!
      .click(),
  )
  expect(host!.querySelector('#note-list')?.hasAttribute('inert')).toBe(true)
  await openAccountMenu()
  await act(async () => menuItem('Trash').click())
  expect(host!.querySelector('.list-title')?.textContent).toContain('Trash')
  expect(host!.querySelector('#note-list')?.hasAttribute('inert')).toBe(false)

  await openAccountMenu()
  await act(async () => {
    menuItem('Settings').click()
    await vi.dynamicImportSettled()
  })
  expect(document.querySelector('[role="dialog"]')).not.toBeNull()
  expect(settingsTitle()).toBe('Appearance')
})
