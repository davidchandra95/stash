// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { describe, expect, it, vi } from 'vitest'
import App from './App'
import { accents, accentValue, normalizeAppearance } from './appearance'
import { library } from './storage/useLibrary'
import { defaultAppearance } from './storage/library'
import { clearSessions, getEditor } from './editor/session'
import { fontFamily } from './fonts'
import type { Appearance } from './model'

Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
Element.prototype.scrollIntoView = vi.fn()
Range.prototype.getClientRects = () => [] as unknown as DOMRectList
Range.prototype.getBoundingClientRect = () =>
  ({ left: 0, right: 0, top: 0, bottom: 0, width: 0, height: 0 }) as DOMRect

type Saved = Parameters<typeof normalizeAppearance>[0]
const saved = (value: Record<string, unknown>) => value as Saved

describe('normalizeAppearance', () => {
  it('loads smart task input preferences and replaces invalid values with defaults', () => {
    expect(
      normalizeAppearance({ smartTaskDates: false, keepTaskDateWords: true }, defaultAppearance),
    ).toMatchObject({ smartTaskDates: false, keepTaskDateWords: true })
    expect(
      normalizeAppearance(
        saved({ smartTaskDates: 'false', keepTaskDateWords: 1 }),
        defaultAppearance,
      ),
    ).toMatchObject({ smartTaskDates: true, keepTaskDateWords: false })
  })

  it('uses defaults when nothing was saved', () => {
    expect(normalizeAppearance(null, defaultAppearance)).toEqual(defaultAppearance)
    expect(normalizeAppearance(undefined, defaultAppearance)).toEqual(defaultAppearance)
    expect(normalizeAppearance({}, defaultAppearance)).toEqual(defaultAppearance)
  })

  it.each([
    [true, 'dark'],
    [false, 'light'],
  ] as const)('migrates legacy dark: %s to colorMode %s and drops retired keys', (dark, mode) => {
    const result = normalizeAppearance(
      saved({
        dark,
        theme: 'aster',
        appStyle: 'cards',
        uiFont: 'avenir',
        noteFont: 'palatino',
        size: 19,
      }),
      defaultAppearance,
    )
    expect(result).toEqual({
      ...defaultAppearance,
      colorMode: mode,
      layout: 'cards',
      noteFont: 'palatino',
      size: 19,
    })
    for (const key of ['dark', 'theme', 'appStyle', 'uiFont'])
      expect(result).not.toHaveProperty(key)
  })

  it('prefers a saved colorMode over a legacy dark flag', () => {
    expect(
      normalizeAppearance(saved({ colorMode: 'system', dark: true }), defaultAppearance).colorMode,
    ).toBe('system')
    expect(
      normalizeAppearance(saved({ colorMode: 'light', dark: true }), defaultAppearance).colorMode,
    ).toBe('light')
  })

  it.each([undefined, null, 'solarized', 1, 'true'])(
    'falls back to the default color mode for %s with no legacy flag',
    (colorMode) => {
      expect(normalizeAppearance(saved({ colorMode }), defaultAppearance).colorMode).toBe(
        defaultAppearance.colorMode,
      )
    },
  )

  it('keeps a saved sepia color mode', () => {
    expect(normalizeAppearance(saved({ colorMode: 'sepia' }), defaultAppearance).colorMode).toBe(
      'sepia',
    )
  })

  it('ignores a non-boolean legacy dark flag', () => {
    expect(normalizeAppearance(saved({ dark: 'yes' }), defaultAppearance).colorMode).toBe(
      defaultAppearance.colorMode,
    )
  })

  it.each([
    'system',
    'blue',
    'indigo',
    'purple',
    'pink',
    'red',
    'orange',
    'yellow',
    'green',
    'teal',
    'graphite',
    'custom',
  ])('keeps the valid accent %s', (accent) => {
    expect(normalizeAppearance(saved({ accent }), defaultAppearance).accent).toBe(accent)
  })

  it.each(['mint', '', null, 3, '#ff0000'])(
    'replaces the invalid accent %s with the default',
    (accent) => {
      const defaults: Appearance = { ...defaultAppearance, accent: 'green' }
      expect(normalizeAppearance(saved({ accent }), defaults).accent).toBe('green')
    },
  )

  it('keeps a hex custom accent, lowercased, and replaces anything else', () => {
    expect(
      normalizeAppearance(saved({ customAccent: '#FF8800' }), defaultAppearance).customAccent,
    ).toBe('#ff8800')
    for (const customAccent of ['red', '#fff', 'ff8800', null, 3])
      expect(normalizeAppearance(saved({ customAccent }), defaultAppearance).customAccent).toBe(
        defaultAppearance.customAccent,
      )
  })

  it.each(['compact', 'default', 'comfortable'])('keeps the density %s', (density) => {
    expect(normalizeAppearance(saved({ density }), defaultAppearance).density).toBe(density)
  })

  it('replaces an unknown density with the default', () => {
    expect(normalizeAppearance(saved({ density: 'tiny' }), defaultAppearance).density).toBe(
      'default',
    )
  })

  it.each(['small', 'default', 'large'])('keeps the interface text size %s', (uiTextSize) => {
    expect(normalizeAppearance(saved({ uiTextSize }), defaultAppearance).uiTextSize).toBe(
      uiTextSize,
    )
  })

  it('replaces an unknown interface text size with the default', () => {
    expect(
      normalizeAppearance(saved({ uiTextSize: 'huge' }), defaultAppearance).uiTextSize,
    ).toBe('default')
  })

  it('keeps valid tag colors under lowercase names and drops the rest', () => {
    expect(
      normalizeAppearance(
        saved({ tagColors: { Ideas: 'pink', work: 'slate', bad: 'red', '': 'blue' } }),
        defaultAppearance,
      ).tagColors,
    ).toEqual({ ideas: 'pink', work: 'slate' })
    expect(normalizeAppearance(saved({ tagColors: 'pink' }), defaultAppearance).tagColors).toEqual(
      {},
    )
  })

  it.each(['neutral', 'tinted', 'vivid'])('keeps the surface color %s', (surfaceColor) => {
    expect(normalizeAppearance(saved({ surfaceColor }), defaultAppearance).surfaceColor).toBe(
      surfaceColor,
    )
  })

  it.each(['loud', '', null])('replaces the invalid surface color %s', (surfaceColor) => {
    expect(normalizeAppearance(saved({ surfaceColor }), defaultAppearance).surfaceColor).toBe(
      defaultAppearance.surfaceColor,
    )
  })

  it('keeps boolean sidebar switches and defaults non-boolean ones', () => {
    expect(
      normalizeAppearance(
        saved({ translucentSidebar: false, sidebarCounts: false }),
        defaultAppearance,
      ),
    ).toMatchObject({ translucentSidebar: false, sidebarCounts: false })
    const defaults: Appearance = {
      ...defaultAppearance,
      translucentSidebar: false,
      sidebarCounts: false,
    }
    expect(
      normalizeAppearance(saved({ translucentSidebar: 'true', sidebarCounts: 1 }), defaults),
    ).toMatchObject({ translucentSidebar: false, sidebarCounts: false })
    expect(
      normalizeAppearance(saved({ translucentSidebar: null, sidebarCounts: undefined }), defaults),
    ).toMatchObject({ translucentSidebar: false, sidebarCounts: false })
  })

  it('keeps a saved layout and turns the v1 Modern cards style into the cards layout', () => {
    expect(normalizeAppearance({ layout: 'cards' }, defaultAppearance).layout).toBe('cards')
    expect(
      normalizeAppearance({ appStyle: 'cards' } as unknown as Saved, defaultAppearance).layout,
    ).toBe('cards')
    expect(
      normalizeAppearance({ appStyle: 'default' } as unknown as Saved, defaultAppearance).layout,
    ).toBe('standard')
    expect(
      normalizeAppearance({ layout: 'grid' } as unknown as Saved, defaultAppearance).layout,
    ).toBe('standard')
  })

  it('validates task and note default settings and falls back for invalid values', () => {
    expect(
      normalizeAppearance(
        saved({
          defaultNoteStatus: 'active',
          defaultNoteTag: '  journal ',
          defaultTaskDate: 'tomorrow',
          defaultTaskDateMode: 'range',
          mobileCheckboxSide: 'left',
          defaultTaskDuration: 30,
          defaultTaskTimedReminder: 15,
          defaultTaskAllDayReminder: null,
          defaultTaskPriority: 2,
          defaultTaskTag: ' focus ',
          defaultTaskProjectId: 'proj-1',
        }),
        defaultAppearance,
      ),
    ).toMatchObject({
      defaultNoteStatus: 'active',
      defaultNoteTag: 'journal',
      defaultTaskDate: 'tomorrow',
      defaultTaskDateMode: 'range',
      mobileCheckboxSide: 'left',
      defaultTaskDuration: 30,
      defaultTaskTimedReminder: 15,
      defaultTaskAllDayReminder: null,
      defaultTaskPriority: 2,
      defaultTaskTag: 'focus',
      defaultTaskProjectId: 'proj-1',
    })
    expect(
      normalizeAppearance(
        saved({
          defaultNoteStatus: 'unknown',
          defaultTaskDate: 'yesterday',
          defaultTaskDateMode: 'weekly',
          mobileCheckboxSide: 'top',
          defaultTaskDuration: 25,
          defaultTaskTimedReminder: 99,
          defaultTaskAllDayReminder: 15,
          defaultTaskPriority: 9,
        }),
        defaultAppearance,
      ),
    ).toMatchObject({
      defaultNoteStatus: '',
      defaultTaskDate: 'none',
      defaultTaskDateMode: 'date',
      mobileCheckboxSide: 'right',
      defaultTaskDuration: 60,
      defaultTaskTimedReminder: 0,
      defaultTaskAllDayReminder: 0,
      defaultTaskPriority: 0,
    })
  })

  it('does not mutate the saved object or the defaults', () => {
    const input = { dark: true, theme: 'aster', accent: 'pink' }
    const defaults = { ...defaultAppearance }
    normalizeAppearance(saved(input), defaults)
    expect(input).toEqual({ dark: true, theme: 'aster', accent: 'pink' })
    expect(defaults).toEqual(defaultAppearance)
  })
})

describe('accentValue', () => {
  it('uses the reported macOS accent for system, falling back to blue for the color mode', () => {
    expect(accentValue('system', false, '#ff2d55')).toEqual({ color: '#ff2d55' })
    expect(accentValue('system', true, '#ff2d55')).toEqual({ color: '#ff2d55' })
    expect(accentValue('system', false, null)).toEqual({ color: accents.blue.light })
    expect(accentValue('system', true, null)).toEqual({ color: accents.blue.dark })
  })

  it('picks the light or dark shade of a fixed accent and ignores the system color', () => {
    expect(accentValue('purple', false, '#ff2d55')).toEqual({ color: '#953d96', ink: undefined })
    expect(accentValue('purple', true, null)).toEqual({ color: '#a550a7', ink: undefined })
  })

  it('returns dark ink for yellow so filled controls stay legible', () => {
    expect(accentValue('yellow', false, null)).toEqual({ color: '#f5b323', ink: '#1d1d1f' })
    expect(accentValue('yellow', true, null)).toEqual({ color: '#ffc600', ink: '#1d1d1f' })
  })

  it('uses the custom color, with dark ink on light picks and a lift for dark picks in dark mode', () => {
    expect(accentValue('custom', false, null, 'native', '#7c5cff')).toEqual({
      color: '#7c5cff',
      ink: undefined,
    })
    expect(accentValue('custom', false, null, 'native', '#a8f0c6').ink).toBe('#1d1d1f')
    expect(accentValue('custom', false, null, 'native', '#1a237e').color).toBe('#1a237e')
    expect(accentValue('custom', true, null, 'native', '#1a237e').color).not.toBe('#1a237e')
  })
})

it('switches color mode and accent without replacing the editor, draft, selection, scroll or tabs', async () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  library.setAppearance(defaultAppearance)
  const html = document.documentElement
  try {
    await act(async () => root.render(<App />))
    const surface = host.querySelector<HTMLElement>('.window')!
    expect(surface).not.toBeNull()
    expect(surface.style.getPropertyValue('--heading-h1-font')).toBe(
      fontFamily(defaultAppearance.noteFont),
    )
    // Without matchMedia or a native accent, Auto resolves light with the blue fallback.
    expect(html.dataset.theme).toBe('light')
    expect(html.style.colorScheme).toBe('light')
    expect(html.style.getPropertyValue('--accent')).toBe(accents.blue.light)
    expect(html.style.getPropertyValue('--on-accent')).toBe('#ffffff')
    expect(html.style.getPropertyValue('--ui-font')).toBe('')

    await act(() =>
      library.setAppearance({
        ...defaultAppearance,
        headingStyles: {
          ...defaultAppearance.headingStyles,
          h2: { font: 'palatino', weight: 700, italic: true, color: '#216f9c' },
        },
      }),
    )
    expect(surface.style.getPropertyValue('--heading-h2-font')).toBe(fontFamily('palatino'))
    expect(surface.style.getPropertyValue('--heading-h2-weight')).toBe('700')
    expect(surface.style.getPropertyValue('--heading-h2-style')).toBe('italic')
    expect(surface.style.getPropertyValue('--heading-h2-color')).toBe('#216f9c')
    await act(() => library.setAppearance(defaultAppearance))

    expect(
      [...host.querySelectorAll<HTMLButtonElement>('button.side-row')]
        .find((button) => button.textContent?.startsWith('All notes'))
        ?.getAttribute('aria-current'),
    ).toBe('page')
    const title = host.querySelector<HTMLInputElement>('[aria-label="Note title"]')!.value
    const note = library.getSnapshot().notes.find((n) => n.title === title)!
    const editor = getEditor(note.id, note.content)
    await act(async () => {
      editor.commands.insertContent('Unsaved style-check text ')
      editor.commands.setTextSelection(4)
    })
    const content = editor.getJSON()
    const selection = editor.state.selection.toJSON()
    const editorDOM = host.querySelector('.tiptap')
    const scroll = host.querySelector('.note-scroll')!
    scroll.scrollTop = 121
    const tabs = host.querySelector('[role="tablist"]')!.textContent
    const unchanged = () => {
      expect(host.querySelector('.window')).toBe(surface)
      expect(host.querySelector('.tiptap')).toBe(editorDOM)
      expect(editor.getJSON()).toEqual(content)
      expect(editor.state.selection.toJSON()).toEqual(selection)
      expect(scroll.scrollTop).toBe(121)
      expect(host.querySelector('[role="tablist"]')!.textContent).toBe(tabs)
    }

    await act(async () => {
      host
        .querySelector<HTMLButtonElement>('button[aria-label="Account & workspace"]')!
        .dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, button: 0 }))
    })
    await act(async () => {
      ;[...document.querySelectorAll<HTMLElement>('[role="menuitem"]')]
        .find((item) => item.textContent?.startsWith('Settings'))!
        .click()
      await vi.dynamicImportSettled()
    })
    const dialog = document.querySelector<HTMLElement>('[role="dialog"]')!
    expect(dialog).not.toBeNull()
    expect(dialog.hasAttribute('data-theme')).toBe(false)
    const radio = (group: string, name: string) =>
      [
        ...document.querySelectorAll<HTMLButtonElement>(
          `[role="radiogroup"][aria-label="${group}"] [role="radio"]`,
        ),
      ].find((button) => (button.getAttribute('aria-label') ?? button.textContent) === name)!

    for (const [mode, theme] of [
      ['Dark', 'dark'],
      ['Light', 'light'],
      ['Dark', 'dark'],
    ] as const) {
      await act(() => radio('Appearance', mode).click())
      expect(radio('Appearance', mode).getAttribute('aria-checked')).toBe('true')
      expect(library.getSnapshot().appearance.colorMode).toBe(theme)
      expect(html.dataset.theme).toBe(theme)
      expect(html.style.colorScheme).toBe(theme)
      expect(html.style.getPropertyValue('--accent')).toBe(accents.blue[theme])
      expect(document.querySelector('[role="dialog"]')).toBe(dialog)
      unchanged()
    }

    await act(() => radio('Appearance', 'Sepia').click())
    expect(library.getSnapshot().appearance.colorMode).toBe('sepia')
    expect(html.dataset.theme).toBe('light')
    expect(html.dataset.tint).toBe('sepia')
    expect(html.style.colorScheme).toBe('light')
    unchanged()
    await act(() => radio('Appearance', 'Dark').click())
    expect(html.dataset.theme).toBe('dark')
    expect(html.dataset.tint).toBeUndefined()
    unchanged()

    for (const accent of ['purple', 'yellow', 'graphite'] as const) {
      await act(() => radio('Accent color', accents[accent].label).click())
      expect(library.getSnapshot().appearance.accent).toBe(accent)
      expect(html.style.getPropertyValue('--accent')).toBe(accents[accent].dark)
      expect(html.style.getPropertyValue('--on-accent')).toBe(accents[accent].ink ?? '#ffffff')
      expect(html.dataset.theme).toBe('dark')
      expect(document.querySelector('[role="dialog"]')).toBe(dialog)
      unchanged()
    }

    await act(() =>
      library.setAppearance({ ...library.getSnapshot().appearance, colorMode: 'light' }),
    )
    expect(html.dataset.theme).toBe('light')
    expect(html.style.getPropertyValue('--accent')).toBe(accents.graphite.light)
    await act(() => radio('Accent color', 'Multicolor (follow macOS)').click())
    expect(html.style.getPropertyValue('--accent')).toBe(accents.blue.light)
    expect(html.style.getPropertyValue('--on-accent')).toBe('#ffffff')
    unchanged()
  } finally {
    await act(() => root.unmount())
    host.remove()
    clearSessions()
    library.setAppearance(defaultAppearance)
  }
})
