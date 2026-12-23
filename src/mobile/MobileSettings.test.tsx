// @vitest-environment jsdom
import * as tauriCore from '@tauri-apps/api/core'
import { act, useState, type ReactNode } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import MobileSettings from './MobileSettings'
import type { SettingsCategory } from './navigation'
import type { Appearance } from '../model'
import { useMotionPreference } from '../motion'
import { defaultAppearance } from '../storage/library'
import { library } from '../storage/useLibrary'

vi.mock('@tauri-apps/api/core', async (importOriginal) => ({
  ...(await importOriginal<typeof tauriCore>()),
  isTauri: vi.fn(() => false),
  invoke: vi.fn(async () => undefined),
}))

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
let host: HTMLDivElement
let root: ReturnType<typeof createRoot>
let current: Appearance
let onCategory: ReturnType<typeof vi.fn<(category: SettingsCategory) => void>>
let onSync: ReturnType<typeof vi.fn<() => void>>
let media: {
  matches: boolean
  addEventListener: (event: string, cb: () => void) => void
  removeEventListener: () => void
}
let notifyMedia: () => void

function Harness({
  initial = defaultAppearance,
  category,
  syncSettings,
}: {
  initial?: Appearance
  category?: SettingsCategory
  syncSettings?: ReactNode
}) {
  const [value, setValue] = useState(initial)
  current = value
  useMotionPreference(value.animationsEnabled)
  return (
    <MobileSettings
      value={value}
      onChange={setValue}
      syncSettings={syncSettings}
      onSync={onSync}
      category={category}
      onCategory={onCategory}
    />
  )
}
const render = (props: Parameters<typeof Harness>[0] = {}) =>
  act(() => root.render(<Harness {...props} />))

beforeEach(() => {
  // Every query shares this object, so keep every listener (reduce motion, color scheme).
  const listeners = new Set<() => void>()
  media = {
    matches: false,
    addEventListener: (_event, callback) => {
      listeners.add(callback)
    },
    removeEventListener: () => {},
  }
  notifyMedia = () => listeners.forEach((listener) => listener())
  vi.stubGlobal('matchMedia', () => media)
  onCategory = vi.fn<(category: SettingsCategory) => void>()
  onSync = vi.fn<() => void>()
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
})
afterEach(async () => {
  await act(() => root.unmount())
  host.remove()
  vi.unstubAllGlobals()
  vi.mocked(tauriCore.isTauri).mockReturnValue(false)
  vi.mocked(tauriCore.invoke).mockReset()
})

const control = <T extends HTMLElement = HTMLInputElement>(label: string) =>
  host.querySelector<T>(`[aria-label="${label}"]`)
const categoryButtons = () => [
  ...host.querySelectorAll<HTMLButtonElement>('nav[aria-label="Settings categories"] button'),
]
async function chooseSetting(label: string, choice: string) {
  const button = control<HTMLButtonElement>(label)!
  await act(async () => button.click())
  const menu = document.querySelector<HTMLElement>('.mobile-popup')!
  expect(menu.getAttribute('aria-label')).toBe(label)
  expect(menu.querySelector('[aria-pressed="true"]')?.textContent).toBe(button.textContent)
  const option = [...menu.querySelectorAll('button')].find((item) => item.textContent === choice)
  expect(option, choice).toBeTruthy()
  await act(async () => option!.click())
  expect(document.querySelector('.mobile-popup')).toBeNull()
  expect(button.textContent).toBe(choice)
}
async function setValue(
  element: HTMLInputElement | HTMLSelectElement,
  value: string,
  event: string,
) {
  await act(() => {
    const proto =
      element instanceof HTMLSelectElement
        ? HTMLSelectElement.prototype
        : HTMLInputElement.prototype
    Object.getOwnPropertyDescriptor(proto, 'value')!.set!.call(element, value)
    element.dispatchEvent(new Event(event, { bubbles: true }))
  })
}

it('lists the desktop categories that apply on mobile and opens one through navigation', async () => {
  await render()
  expect(categoryButtons().map((button) => button.textContent)).toEqual([
    'Appearance',
    'Typography',
    'Editor',
    'Defaults',
    'Notifications',
  ])
  await act(() => categoryButtons()[2].click())
  expect(onCategory).toHaveBeenCalledWith('editor')
  await act(() => root.unmount())
  root = createRoot(host)
  await render({ syncSettings: <p>Sync form</p> })
  expect(categoryButtons().map((button) => button.textContent)).toContain('Sync')
})

it('changes color mode and accent like desktop without touching other preferences', async () => {
  await render({ category: 'appearance' })
  const modes = [
    ...host.querySelectorAll<HTMLButtonElement>(
      '[role="radiogroup"][aria-label="Appearance"] button',
    ),
  ]
  expect(modes.map((mode) => [mode.textContent, mode.getAttribute('aria-checked')])).toEqual([
    ['Light', 'false'],
    ['Sepia', 'false'],
    ['Dark', 'false'],
    ['Auto', 'true'],
  ])
  await act(() => modes[2].click())
  expect(current).toEqual({ ...defaultAppearance, colorMode: 'dark' })
  // Android has no system accent, so the automatic choice shows as Blue.
  expect(control('Multicolor (follow macOS)')).toBeNull()
  expect(control('Blue')!.getAttribute('aria-checked')).toBe('true')
  await act(() => control('Orange')!.click())
  expect(current).toEqual({ ...defaultAppearance, colorMode: 'dark', accent: 'orange' })
  expect(control('Blue')!.getAttribute('aria-checked')).toBe('false')
  expect(control('Translucent sidebar')).toBeNull()
})

it('keeps the animations switch and explains a Reduce Motion override', async () => {
  await render({ category: 'appearance' })
  const toggle = control<HTMLButtonElement>('Animations')!
  expect(toggle.getAttribute('role')).toBe('switch')
  expect(toggle.getAttribute('aria-checked')).toBe('true')
  expect(host.textContent).not.toContain('Off while this device reduces motion')
  await act(() => {
    media.matches = true
    notifyMedia()
  })
  expect(host.textContent).toContain('Off while this device reduces motion')
  await act(() => toggle.click())
  expect(current).toEqual({ ...defaultAppearance, animationsEnabled: false })
})

it('switches the saved note list view and the navigation counts', async () => {
  await act(async () => library.setNoteListMode('compact'))
  await render({ category: 'appearance' })
  await chooseSetting('Note list', 'Preview')
  expect(library.getSnapshot().workspace?.noteListMode).toBe('preview')
  await act(() => control('Show note counts in navigation')!.click())
  expect(current).toEqual({ ...defaultAppearance, sidebarCounts: false })
})

it('puts task checkboxes on the right until Checkbox side is changed', async () => {
  await render({ category: 'appearance' })
  expect(control('Checkbox side')?.textContent).toBe('Right')
  await chooseSetting('Checkbox side', 'Left')
  expect(current).toEqual({ ...defaultAppearance, mobileCheckboxSide: 'left' })
})

it('sets task defaults from compact menus and distinguishes an on-time reminder from none', async () => {
  await render({ category: 'defaults' })
  await chooseSetting('Default task date', 'Tomorrow')
  await chooseSetting('Default task priority', 'High')
  await chooseSetting('Default reminders for timed tasks', 'None')
  expect(current.defaultTaskTimedReminder).toBeNull()
  await chooseSetting('Default reminders for timed tasks', 'On time')
  expect(current.defaultTaskTimedReminder).toBe(0)
  await chooseSetting('Default reminders for all-day tasks', '1 day before')
  await chooseSetting('Default task duration', '30 min')
  await chooseSetting('Default note status', 'On Hold')
  expect(current).toEqual({
    ...defaultAppearance,
    defaultTaskDate: 'tomorrow',
    defaultTaskPriority: 3,
    defaultTaskTimedReminder: 0,
    defaultTaskAllDayReminder: 1440,
    defaultTaskDuration: 30,
    defaultNoteStatus: 'onHold',
  })
})

it('updates list item spacing on mobile without changing other writing preferences', async () => {
  const initial = { ...defaultAppearance, lineSpacing: 1.8, paragraphSpacing: 12 }
  await render({ initial, category: 'editor' })
  // Desktop-only editor controls are hidden on mobile.
  for (const label of [
    'Writing width',
    'Always show formatting toolbar',
    'Cursor style',
    'Cursor blinking',
    'Smooth caret animation',
    'Extra space below the note',
  ])
    expect(control(label)).toBeNull()
  expect(control('Space at the bottom of the editor')).not.toBeNull()
  const spacing = control('List item spacing')!
  expect(spacing.value).toBe('0')
  expect(spacing.min).toBe('-8')
  await setValue(spacing, '-4', 'change')
  expect(current).toEqual({ ...initial, listItemSpacing: -4 })
  expect(spacing.getAttribute('aria-valuetext')).toBe('-4 px')
  expect(host.textContent).toContain('-4 px')
})

it('uses system font families and keeps a font chosen elsewhere selectable', async () => {
  await render({ category: 'typography' })
  expect(control('Note font')?.textContent).toBe('System sans')
  await chooseSetting('Note font', 'System serif')
  expect(current).toEqual({ ...defaultAppearance, noteFont: 'georgia' })
  // A desktop preset stays selected until the user chooses a replacement.
  expect(control('Code font')?.textContent).toBe('SF Mono')
  await chooseSetting('Code font', 'System monospace')
  expect(current.codeFont).toBe('menlo')
  expect(vi.mocked(tauriCore.invoke)).not.toHaveBeenCalled()
})

it('loads installed fonts in the native app and reports a failure', async () => {
  vi.mocked(tauriCore.isTauri).mockReturnValue(true)
  vi.mocked(tauriCore.invoke).mockResolvedValueOnce(['Inter', 'Atkinson', 'Inter'])
  await render({ category: 'typography' })
  expect(vi.mocked(tauriCore.invoke)).toHaveBeenCalledWith('installed_fonts')
  await act(async () => control<HTMLButtonElement>('Note font')!.click())
  const menu = document.querySelector('.mobile-popup')!
  expect(menu.querySelector('.mobile-select-group')?.textContent).toBe('Installed')
  const buttons = [...menu.querySelectorAll('button')]
  expect(buttons.map((button) => button.textContent).slice(3)).toEqual(['Atkinson', 'Inter'])
  await act(async () => buttons[3].click())
  expect(current.noteFont).toBe('font:Atkinson')
  await act(() => root.unmount())
  root = createRoot(host)
  vi.spyOn(console, 'error').mockImplementation(() => {})
  vi.mocked(tauriCore.invoke).mockRejectedValueOnce(Error('denied'))
  await render({ category: 'typography' })
  expect(host.querySelector('[role="alert"]')?.textContent).toBe(
    'Couldn’t load this device’s fonts. Reopen Settings to try again.',
  )
})

it('searches by setting name and shows the matching controls inline', async () => {
  await render()
  await setValue(control('Search settings')!, 'list item', 'input')
  expect(categoryButtons()).toHaveLength(0)
  expect([...host.querySelectorAll('.settings-section-title')].map((h) => h.textContent)).toEqual([
    'Editor',
  ])
  expect(host.textContent).not.toContain('list-spacing')
  const spacing = control('List item spacing')!
  await setValue(spacing, '6', 'change')
  expect(current).toEqual({ ...defaultAppearance, listItemSpacing: 6 })
  await setValue(control('Search settings')!, 'accent', 'input')
  expect(host.textContent).not.toContain('color-mode')
  expect(control('Accent color')).not.toBeNull()
  await act(() => control<HTMLButtonElement>('Clear settings search')!.click())
  expect(categoryButtons()).toHaveLength(5)
  await setValue(control('Search settings')!, 'nothing-matches', 'input')
  expect(host.querySelector('[role="status"]')?.textContent).toBe(
    'No results for “nothing-matches”',
  )
})

it('shows sync status with Sync now beside the connection form', async () => {
  await render({ category: 'sync', syncSettings: <p>Sync form</p> })
  expect(host.textContent).toContain('Not connected')
  expect(host.textContent).toContain('Sync form')
  const syncNow = [...host.querySelectorAll('button')].find((b) => b.textContent === 'Sync now')!
  expect(syncNow.disabled).toBe(true)
  expect(onSync).not.toHaveBeenCalled()
})
