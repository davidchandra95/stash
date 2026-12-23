// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { icons } from 'lucide-react'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import NotebookIconPicker from './NotebookIconPicker'
import { lucideIconNames } from '../lucideIconNames'
import { isNotebookIcon, NotebookIconGlyph } from '../notebookIcons'
import { loadLucideCatalog } from '../lucideCatalog'
import { platform } from '../platform'

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
let host: HTMLDivElement
let root: Root

beforeEach(() => {
  // jsdom has no layout; the virtual grid needs a measurable scroll box.
  vi.spyOn(HTMLElement.prototype, 'offsetHeight', 'get').mockReturnValue(150)
  vi.spyOn(HTMLElement.prototype, 'offsetWidth', 'get').mockReturnValue(340)
  vi.spyOn(Element.prototype, 'getBoundingClientRect').mockReturnValue({
    top: 0,
    bottom: 150,
    left: 0,
    right: 340,
    width: 340,
    height: 150,
    x: 0,
    y: 0,
    toJSON() {},
  })
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
})
afterEach(async () => {
  await act(async () => root.unmount())
  host.remove()
  platform.mobile = false
  vi.restoreAllMocks()
})

const catalogButtons = () => [...document.querySelectorAll<HTMLButtonElement>('.catalog-icon')]
async function type(value: string) {
  const input = document.querySelector<HTMLInputElement>('[aria-label="Search icons"]')!
  await act(async () => {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!.call(input, value)
    input.dispatchEvent(new Event('input', { bubbles: true }))
  })
}
async function mount(value: string, onChange = vi.fn()) {
  await act(async () => {
    root.render(<NotebookIconPicker value={value} color="#6282ad" onChange={onChange} />)
  })
  await act(async () => loadLucideCatalog())
  return onChange
}

it('lists exactly the icons lucide-react ships, so upgrades cannot drift', () => {
  const names = lucideIconNames.map(([name]) => name)
  expect(new Set(names).size).toBe(names.length)
  expect(names.length).toBe(Object.keys(icons).length)
  const pascal = (name: string) =>
    name
      .split('-')
      .map((part) => part[0].toUpperCase() + part.slice(1))
      .join('')
  expect(names.filter((name) => !(pascal(name) in icons))).toEqual([])
  expect(names.every(isNotebookIcon)).toBe(true)
})

it('shows the whole catalog, searches names and aliases, and saves the Lucide name', async () => {
  const onChange = await mount('notebook')
  expect(document.querySelectorAll('button.notebook-icon')).toHaveLength(24)
  expect(catalogButtons().length).toBeGreaterThan(20)
  expect(document.querySelector('.catalog-status')?.textContent).toBe(
    `${lucideIconNames.length.toLocaleString()} icons`,
  )

  await type('home')
  expect(catalogButtons().map((button) => button.getAttribute('aria-label'))).toContain('House')
  await act(async () =>
    catalogButtons()
      .find((button) => button.getAttribute('aria-label') === 'House')!
      .click(),
  )
  expect(onChange).toHaveBeenCalledWith('house')

  await type('arrow up 0')
  expect(catalogButtons().map((button) => button.getAttribute('aria-label'))).toContain(
    'Arrow up 0 1',
  )
  await type('zzzzzz')
  expect(catalogButtons()).toHaveLength(0)
  expect(document.querySelector('.catalog-status')?.textContent).toBe('No icons match “zzzzzz”')
})

it('marks the current icon in the catalog, including an original id', async () => {
  await mount('home')
  await type('house')
  const house = catalogButtons().find((button) => button.getAttribute('aria-label') === 'House')!
  expect(house.getAttribute('aria-pressed')).toBe('true')
  expect(
    document.querySelector('button.notebook-icon[aria-label="Home"]')?.getAttribute('aria-pressed'),
  ).toBe('true')
})

it.each([
  { mobile: false, columns: 11, height: 30 },
  { mobile: true, columns: 6, height: 44 },
])('keeps virtual rows in sync with the icon grid (mobile: $mobile)', async ({ mobile, columns, height }) => {
  platform.mobile = mobile
  await mount('notebook')
  const [first, second] = [...document.querySelectorAll<HTMLElement>('.catalog-row')]
  expect(first.children).toHaveLength(columns)
  expect(first.style.height).toBe(height + 'px')
  expect(second.style.transform).toBe('translateY(' + height + 'px)')
  expect(second.firstElementChild?.getAttribute('aria-label')?.toLowerCase()).toBe(
    lucideIconNames[columns][0].replace(/-/g, ' '),
  )
})

it('draws a catalog icon once the catalog loads and falls back for unknown names', async () => {
  await act(async () =>
    root.render(
      <>
        <NotebookIconGlyph icon="alarm-clock" />
        <NotebookIconGlyph icon="no-such-lucide-icon" />
        <NotebookIconGlyph icon="notebook" />
      </>,
    ),
  )
  await act(async () => loadLucideCatalog())
  const [alarm, unknown, notebook] = [...document.querySelectorAll('svg')]
  expect(alarm.getAttribute('class')).toContain('lucide-alarm-clock')
  expect(unknown.outerHTML).toEqual(notebook.outerHTML)
})
