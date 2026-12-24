// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import { defaultAppearance, type LibraryState } from '../storage/library'
import { library } from '../storage/useLibrary'
import SyncConnection from './SyncConnection'

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })

let host: HTMLDivElement | undefined
let root: ReturnType<typeof createRoot> | undefined

function state(url = '', configured = false): LibraryState {
  return {
    syncing: false,
    converting: false,
    conversionProgress: '',
    syncGeneration: 0,
    syncStatus: { url, configured, lastSuccess: null, pending: 0, warnings: [] },
    syncError: '',
    syncProgress: '',
    notes: [],
    notebooks: [],
    appearance: defaultAppearance,
    workspace: null,
    ready: true,
    startupError: '',
    noteErrors: {},
    loaded: new Set(),
    status: 'saved',
    error: '',
    path: '',
    quitting: false,
    quitFailed: false,
    preview: false,
    roots: [],
    conflicts: {},
  }
}

async function mount(value: LibraryState) {
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
  await act(async () => root!.render(<SyncConnection state={value} />))
  return host.querySelector<HTMLInputElement>('#sync-server-url')!
}

afterEach(async () => {
  vi.restoreAllMocks()
  if (root) await act(async () => root!.unmount())
  host?.remove()
  host = undefined
  root = undefined
})

it('starts a new self-hosted connection with an empty URL', async () => {
  const input = await mount(state())
  expect(input.value).toBe('')
  expect(input.placeholder).toBe('https://stash.example.com')
})

it('keeps an existing saved server URL', async () => {
  const input = await mount(state('https://notes.example.net', true))
  expect(input.value).toBe('https://notes.example.net')
})

async function type(id: string, value: string) {
  const input = host!.querySelector<HTMLInputElement>(id)!
  await act(async () => {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!.call(input, value)
    input.dispatchEvent(new Event('input', { bubbles: true }))
  })
}
const button = (text: string) =>
  [...host!.querySelectorAll('button')].find((item) => item.textContent === text)!

it('requires only a server URL and a masked API key, then clears the key', async () => {
  const configure = vi.spyOn(library, 'configureSync').mockResolvedValue()
  await mount(state())
  const key = host!.querySelector<HTMLInputElement>('#sync-api-key')!
  expect(host!.querySelectorAll('input')).toHaveLength(2)
  expect(key.type).toBe('password')
  expect(key.labels![0].textContent).toBe('API key')
  const connect = button('Connect')
  await type('#sync-api-key', ' abc ')
  expect(connect.disabled).toBe(true)
  await type('#sync-server-url', 'https://notes.example.net')
  await act(async () => connect.click())
  expect(configure).toHaveBeenCalledWith('https://notes.example.net', 'abc')
  expect(key.value).toBe('')
  expect(connect.disabled).toBe(true)
  expect(host!.querySelector('[role=status]')!.textContent).toContain('Connected')
})

it('shows a rejected key and allows correction without changing the saved URL', async () => {
  vi.spyOn(library, 'configureSync').mockRejectedValue('Invalid API key.')
  const url = await mount(state('https://notes.example.net', true))
  await type('#sync-api-key', '   ')
  expect(button('Connect').disabled).toBe(true)
  await type('#sync-api-key', 'wrong')
  await act(async () => button('Connect').click())
  expect(host!.querySelector('[role=alert]')!.textContent).toBe('Invalid API key.')
  expect(host!.querySelector<HTMLInputElement>('#sync-api-key')!.value).toBe('wrong')
  expect(url.value).toBe('https://notes.example.net')
})
