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

it('signs in with a username and password, then forgets the password', async () => {
  const signIn = vi.spyOn(library, 'signInSync').mockResolvedValue()
  await mount(state('https://notes.example.net'))
  expect(button('Sign in').disabled).toBe(true)
  await type('#sync-username', 'owner')
  await type('#sync-password', 'correct horse')
  await act(async () => button('Sign in').click())
  expect(signIn).toHaveBeenCalledWith('https://notes.example.net', 'owner', 'correct horse')
  expect(host!.querySelector<HTMLInputElement>('#sync-password')!.value).toBe('')
  expect(host!.querySelector('[role=status]')!.textContent).toContain('Connected')
})

it('shows why signing in failed and keeps what was typed', async () => {
  vi.spyOn(library, 'signInSync').mockRejectedValue('Wrong username or password.')
  await mount(state('https://notes.example.net'))
  await type('#sync-username', 'owner')
  await type('#sync-password', 'wrong')
  await act(async () => button('Sign in').click())
  expect(host!.querySelector('[role=alert]')!.textContent).toBe('Wrong username or password.')
  expect(host!.querySelector<HTMLInputElement>('#sync-password')!.value).toBe('wrong')
})

it('still accepts a device token', async () => {
  const configure = vi.spyOn(library, 'configureSync').mockResolvedValue()
  await mount(state('https://notes.example.net'))
  await act(async () => button('Use a device token').click())
  await type('#sync-device-token', 'abc')
  await act(async () => button('Save connection').click())
  expect(configure).toHaveBeenCalledWith('https://notes.example.net', 'abc')
})
