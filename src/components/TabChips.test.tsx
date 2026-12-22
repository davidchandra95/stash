// @vitest-environment jsdom
import { act, useState } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, expect, it } from 'vitest'
import TabChips from './TabChips'

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })

let root: Root | undefined
let host: HTMLDivElement | undefined

afterEach(async () => {
  if (root) await act(async () => root!.unmount())
  host?.remove()
  root = undefined
  host = undefined
})

function DemoTabs() {
  const [active, setActive] = useState<'one' | 'two' | 'three'>('one')
  return (
    <TabChips role="tablist" aria-label="Demo tabs" activeKey={active}>
      <button type="button" role="tab" aria-selected={active === 'one'} onClick={() => setActive('one')}>
        One
      </button>
      <button type="button" role="tab" aria-selected={active === 'two'} onClick={() => setActive('two')}>
        Two
      </button>
      <button
        type="button"
        role="tab"
        aria-selected={active === 'three'}
        onClick={() => setActive('three')}
      >
        Three
      </button>
    </TabChips>
  )
}

it('renders floating chip-tabs with a sliding indicator and updates selection on click', async () => {
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
  await act(async () => root!.render(<DemoTabs />))

  const tablist = host.querySelector<HTMLElement>('[role="tablist"]')!
  expect(tablist.classList.contains('tab-chips')).toBe(true)
  expect(tablist.querySelector('[data-chip-indicator="true"]')).not.toBeNull()

  const tabs = [...tablist.querySelectorAll<HTMLButtonElement>('[role="tab"]')]
  expect(tabs.map((tab) => tab.getAttribute('aria-selected'))).toEqual(['true', 'false', 'false'])

  await act(async () => tabs[1].click())
  expect(tabs.map((tab) => tab.getAttribute('aria-selected'))).toEqual(['false', 'true', 'false'])

  await act(async () => tabs[2].click())
  expect(tabs.map((tab) => tab.getAttribute('aria-selected'))).toEqual(['false', 'false', 'true'])
})
