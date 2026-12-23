import { expect, test, type Page } from '@playwright/test'

test.use({ viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true })

const tab = (page: Page, name: string) =>
  page.getByRole('navigation', { name: 'Main' }).getByRole('button', { name }).tap()

test('mobile task text and highlighted dates line up with the native input while typing', async ({
  page,
}) => {
  await page.goto('/?mobile=1')
  await tab(page, 'Tasks')
  await page.locator('.mobile-compose').tap()
  const title = page.locator('.new-task-input')
  await expect(title).toBeFocused()
  await title.fill('Book a train tomorrow')
  await expect(page.locator('.smart-task-match')).toHaveText('tomorrow')
  const field = page.locator('.smart-task-field')
  const metrics = () =>
    field.evaluate((field) =>
      ['.new-task-input', '.smart-task-mirror', '.smart-task-match'].map((selector) => {
        const element = field.querySelector(selector)!
        const rect = element.getBoundingClientRect()
        const style = getComputedStyle(element)
        return {
          center: rect.top + rect.height / 2,
          height: rect.height,
          fontSize: style.fontSize,
          lineHeight: style.lineHeight,
        }
      }),
    )
  for (const fontSize of [18, 36]) {
    await field.evaluate((el, size) => (el.style.fontSize = size + 'px'), fontSize)
    const [native, mirror, date] = await metrics()
    expect(native.fontSize).toBe(fontSize + 'px')
    expect(Math.round(native.height)).toBeGreaterThanOrEqual(
      Math.max(44, parseFloat(native.lineHeight)),
    )
    for (const layer of [mirror, date]) {
      expect(layer.height).toBeLessThanOrEqual(native.height)
      expect(layer.fontSize).toBe(native.fontSize)
      expect(layer.lineHeight).toBe(native.lineHeight)
      expect(Math.abs(layer.center - native.center)).toBeLessThanOrEqual(1)
    }
  }
  await field.evaluate((el) => el.style.removeProperty('font-size'))
  await page.locator('.add-task-chips .is-priority').tap()
  await page.getByRole('button', { name: 'High', exact: true }).tap()
  await expect(page.locator('.mobile-popup')).toHaveCount(0)
  await expect(title).toBeFocused()
  await title.press('End')
  await page.keyboard.insertText(' and arrange a ride to the airport after lunch')
  await expect.poll(() => title.evaluate((input) => input.scrollLeft)).toBeGreaterThan(0)
  await expect
    .poll(() =>
      page.locator('.smart-task-field').evaluate((field) => {
        const input = field.querySelector('input')!
        const mirror = field.querySelector('.smart-task-mirror')!
        return Math.abs(input.scrollLeft + new DOMMatrix(getComputedStyle(mirror).transform).m41)
      }),
    )
    .toBeLessThan(1)
})

test('mobile quick entry keeps the description and compact choices in place', async ({ page }) => {
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await page.goto('/?mobile=1')
  await tab(page, 'Tasks')
  await page.locator('.mobile-compose').tap()
  await page.setViewportSize({ width: 360, height: 480 })
  const sheet = page.locator('.mobile-sheet')
  const title = sheet.locator('.new-task-input')
  const description = sheet.getByRole('textbox', { name: 'Description' })
  await title.fill('Meet Alex')
  await sheet.getByRole('button', { name: 'Add tag to title' }).tap()
  await expect(title).toHaveValue('Meet Alex #')
  await expect(title).toBeFocused()
  await page.keyboard.insertText('travel')
  await expect(sheet.locator('.is-tag')).toHaveCSS('background-color', 'rgba(0, 0, 0, 0)')
  const height = () => sheet.evaluate((el) => el.getBoundingClientRect().height)
  const compact = await height()
  expect(compact).toBeLessThanOrEqual(120)
  const hint = () => description.evaluate((el) => getComputedStyle(el, '::placeholder').color)
  expect(await hint()).toBe('rgba(0, 0, 0, 0)')
  await description.tap()
  await expect(description).toBeFocused()
  expect(await hint()).not.toBe('rgba(0, 0, 0, 0)')
  expect(await height()).toBe(compact)
  await description.fill('Platform 8\nBring tickets')
  await sheet.locator('.is-priority').tap()
  const popup = page.getByRole('dialog', { name: 'Priority' })
  const options = popup.locator('.mobile-choice')
  await expect(options).toHaveCount(4)
  expect(await options.first().evaluate((el) => el.getBoundingClientRect().height)).toBe(36)
  await popup.getByRole('button', { name: 'High' }).tap()
  await expect(description).toHaveValue('Platform 8\nBring tickets')
  await sheet.locator('.add-task-submit').tap()
  await expect(sheet).toHaveCount(0)
  await expect(page.getByText(/Added “Meet Alex/)).toHaveCount(0)
  const row = page.locator('.mobile-task-label').filter({ hasText: 'Meet Alex' })
  await expect(row.locator('.mobile-row-description')).toHaveText('Platform 8 Bring tickets')
  await row.tap()
  await expect(page.locator('#mobile-task-description')).toHaveValue('Platform 8\nBring tickets')
})

test('mobile calendar leaves room for the first hour under the all-day row', async ({ page }) => {
  await page.goto('/?mobile=1')
  await tab(page, 'Calendar')
  const time = page.locator('.calendar-hours').getByText('08:00', { exact: true })
  await expect(time).toBeVisible()
  const gap = () =>
    page.locator('.calendar-all-day').evaluate((row) => {
      const label = [...document.querySelectorAll('.calendar-hours > span')].find(
        (el) => el.textContent === '08:00',
      )!
      return label.getBoundingClientRect().top - row.getBoundingClientRect().bottom
    })
  await expect.poll(gap).toBeGreaterThanOrEqual(0)
  await page.getByRole('button', { name: 'Next period' }).tap()
  await page.getByRole('button', { name: 'Go to today' }).tap()
  await expect.poll(gap).toBeGreaterThanOrEqual(0)
})

test('mobile calendar brings the chosen date into view in Week, Month and Year', async ({
  page,
}) => {
  await page.clock.setFixedTime(new Date('2026-12-22T12:00:00Z'))
  await page.addInitScript(() => localStorage.setItem('stash-calendar-date', '2026-12-27'))
  await page.goto('/?mobile=1')
  await tab(page, 'Calendar')
  const view = async (name: string) => {
    await page.locator('.calendar-view-trigger').tap()
    await page.getByRole('button', { name, exact: true }).tap()
    await expect(page.locator('.mobile-popup')).toHaveCount(0)
  }
  await view('Week')
  const headings = page.locator('.calendar-day-headings')
  await expect(headings.getByLabel('Show 2026-12-27')).toBeInViewport({ ratio: 0.99 })
  await expect(page.locator('.calendar-gutter')).toBeInViewport({ ratio: 0.99 })
  await page.setViewportSize({ width: 844, height: 390 })
  await expect(headings.getByLabel('Show 2026-12-21')).toBeInViewport({ ratio: 0.99 })
  await page.setViewportSize({ width: 390, height: 844 })
  await expect(headings.getByLabel('Show 2026-12-27')).toBeInViewport({ ratio: 0.99 })
  const today = page.getByRole('button', { name: 'Go to today' })
  await today.tap()
  await expect(headings.locator('.is-today')).toBeInViewport({ ratio: 0.99 })
  // Panning should not change the selected date. Today still needs to scroll back to it.
  await page.locator('.calendar-scroll').evaluate((el) => (el.scrollLeft = el.scrollWidth))
  await today.tap()
  await expect(headings.locator('.is-today')).toBeInViewport({ ratio: 0.99 })
  await view('Year')
  await expect(page.locator('.calendar-year-days .is-today')).toBeInViewport({ ratio: 0.99 })
  await page.setViewportSize({ width: 844, height: 390 })
  await expect(page.locator('.calendar-year-days .is-today')).toBeInViewport({ ratio: 0.99 })
  await view('Month')
  await expect(page.locator('.calendar-board-cell.is-today .calendar-board-day')).toBeInViewport({
    ratio: 0.99,
  })
})

test('mobile page, chip, sheet and calendar transitions follow reduced motion', async ({
  page,
}) => {
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  // Observe real animation starts so a busy test runner cannot miss a short press.
  await page.addInitScript(() => {
    const original = Element.prototype.animate
    Element.prototype.animate = function (frames, options) {
      const animation = original.call(this, frames, options)
      if (this.matches('.mobile-project-scroll, .detail-chip, .mobile-sheet, .calendar-scroll')) {
        const started = document.documentElement.dataset.started || ''
        document.documentElement.dataset.started = started + ' ' + this.getAttribute('class')
      }
      return animation
    }
  })
  await page.goto('/?mobile=1')
  const root = page.locator('html')
  await expect(root).toHaveAttribute('data-motion', 'on')
  const visit = async () => {
    await tab(page, 'Tasks')
    await page.locator('.mobile-compose').tap()
    await page.locator('.add-task-chips .is-priority').tap()
    await page.getByRole('button', { name: 'High', exact: true }).tap()
    await expect(page.locator('.mobile-popup')).toHaveCount(0)
    await page.getByRole('button', { name: 'Close Add task' }).tap()
    await expect(page.locator('.mobile-sheet')).toHaveCount(0)
    await tab(page, 'Calendar')
    await page.getByRole('button', { name: 'Next period' }).tap()
  }
  await visit()
  for (const control of [
    'mobile-project-scroll',
    'detail-chip',
    'mobile-sheet',
    'calendar-scroll',
  ]) {
    await expect(root).toHaveAttribute('data-started', new RegExp(control))
  }
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await expect(root).toHaveAttribute('data-motion', 'off')
  await root.evaluate((el) => el.removeAttribute('data-started'))
  await visit()
  await expect(root).not.toHaveAttribute('data-started')
  expect(
    await page
      .locator('.mobile-tabs')
      .evaluate((el) => getComputedStyle(el, '::before').transitionDuration),
  ).toBe('0s')
})

test('mobile Add task stays at the keyboard edge when Android finishes resizing', async ({
  page,
}) => {
  await page.goto('/?mobile=1')
  await tab(page, 'Tasks')
  const add = page.locator('.mobile-compose')
  await add.tap()
  const sheet = page.locator('.mobile-sheet')
  const title = sheet.locator('.new-task-input')
  await title.fill('Buy milk')
  const bottom = () => sheet.evaluate((el) => Math.round(el.getBoundingClientRect().bottom))
  await expect.poll(bottom).toBe(844)
  // Measure layout independently of the button's press animation.
  const addTop = () => add.evaluate((el) => (el as HTMLElement).offsetTop)
  const initialPosition = await addTop()
  // Android reports the keyboard destination before the WebView becomes shorter.
  await page.evaluate(() => {
    document.documentElement.style.setProperty('--mobile-keyboard-edge', '505px')
    window.visualViewport?.dispatchEvent(new Event('scroll'))
  })
  await expect.poll(bottom).toBe(505)
  await page.setViewportSize({ width: 390, height: 505 })
  await expect
    .poll(() =>
      page.evaluate(() =>
        document.documentElement.style.getPropertyValue('--mobile-keyboard-edge'),
      ),
    )
    .toBe('')
  expect(await bottom()).toBe(505)
  await expect(add).toBeVisible()
  expect(await addTop()).toBe(initialPosition)
  await expect(title).toBeFocused()
  await sheet.locator('.is-date').tap()
  await page.setViewportSize({ width: 390, height: 844 })
  await expect(sheet.locator('.mobile-when-calendar')).toBeInViewport({ ratio: 0.99 })
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await expect(page.locator('html')).toHaveAttribute('data-motion', 'off')
  await title.tap()
  await page.setViewportSize({ width: 390, height: 505 })
  await expect.poll(bottom).toBe(505)
  await expect(title).toBeInViewport({ ratio: 0.99 })
  await expect(title).toHaveValue('Buy milk')
  await expect(sheet).toHaveCSS('transition-duration', '0s')
})

test('mobile task forms stay usable above a tall landscape keyboard', async ({ page }) => {
  const landscape = { width: 915, height: 364 }
  const keyboard = { ...landscape, height: 127 }
  await page.setViewportSize(landscape)
  await page.goto('/?mobile=1')
  await tab(page, 'Tasks')
  await page.locator('.mobile-compose').tap()
  await page.setViewportSize(keyboard)
  await page.locator('.new-task-input').fill('Train tomorrow')
  for (const selector of [
    '.new-task-input',
    '.add-task-submit',
    '.add-task-chips .is-date',
    '.add-task-chips .is-priority',
    '.mobile-sheet-handle button',
  ]) {
    await expect(page.locator(selector)).toBeInViewport({ ratio: 0.99 })
  }
  await page.locator('.add-task-chips .is-priority').tap()
  const choices = page.locator('.mobile-draft-choices .mobile-choice')
  await expect(choices).toHaveCount(4)
  for (const choice of await choices.all()) await expect(choice).toBeInViewport({ ratio: 0.99 })
  await page.getByRole('button', { name: 'High', exact: true }).tap()
  await expect(page.locator('.mobile-popup')).toHaveCount(0)
  await expect(page.locator('.new-task-input')).toBeFocused()
  await page.setViewportSize(landscape)
  await page.keyboard.press('Escape')
  await tab(page, 'Calendar')
  await expect(page.locator('.calendar-all-day')).toBeInViewport()
  await page.getByRole('button', { name: /Add task on .* at 08:00/ }).tap()
  await page.setViewportSize(keyboard)
  const title = page.getByRole('textbox', { name: 'Calendar task title' })
  await title.fill('Meet at platform three')
  await expect(title).toBeInViewport({ ratio: 0.99 })
  const form = page.locator('.mobile-calendar-draft')
  await expect(form.getByRole('button', { name: 'Add task' })).toBeInViewport({ ratio: 0.99 })
  await expect(form.getByRole('button', { name: 'Cancel' })).toBeInViewport({ ratio: 0.99 })
})

test('mobile notebook search reveals matches when the keyboard is already open', async ({
  page,
}) => {
  await page.goto('/?mobile=1')
  await page.locator('.mobile-title-button').tap()
  await page.getByRole('button', { name: 'New notebook' }).tap()
  await page.setViewportSize({ width: 390, height: 520 })
  await page.getByRole('textbox', { name: 'Notebook name' }).fill('Travel')
  const search = page.getByRole('searchbox', { name: 'Search icons' })
  await search.tap()
  await search.fill('plane')
  await expect(search).toBeInViewport({ ratio: 0.99 })
  await expect(page.locator('.catalog-icon').first()).toBeInViewport({ ratio: 0.99 })
})

test('mobile month clips previews and keeps all of a busy day available below its week', async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 640 })
  await page.clock.setFixedTime(new Date('2026-11-03T12:00:00Z'))
  await page.addInitScript(() => {
    localStorage.setItem('stash-calendar-date', '2026-11-03')
    localStorage.setItem('stash-calendar-view-mobile', 'month')
  })
  await page.goto('/?mobile=1')
  await tab(page, 'Calendar')
  const weeks = page.locator('.mobile-month .calendar-board-week')
  const day = (date: string) => page.getByRole('button', { name: 'Show ' + date, exact: true })
  const openDate = (date: string) => day(date).tap({ position: { x: 17, y: 12 } })
  const list = page.locator('.mobile-month-list')
  const chosen = '2026-11-10'
  const title = 'Check the train timetable for the return trip from Kyoto station'
  await openDate(chosen)
  await expect(weeks).toHaveCount(1)
  await expect(day(chosen)).toHaveAttribute('aria-expanded', 'true')
  const input = page.locator('.new-task-input')
  for (let i = 1; i <= 8; i++) {
    await page.locator('.mobile-compose').tap()
    await input.fill(title + ' ' + i)
    await page.locator('.add-task-submit').tap()
    await expect(input).toHaveCount(0)
  }
  await expect(list.locator('strong').filter({ hasText: title })).toHaveCount(8)
  await page.getByRole('button', { name: 'Back to month' }).tap()
  await expect(list).toHaveCount(0)
  await expect(day(chosen).locator('small')).toHaveText(/\+\d+ more/)
  await expect(day(chosen).locator('small')).toBeInViewport({ ratio: 0.99 })
  const preview = weeks.locator('.calendar-item-open strong').filter({ hasText: title }).first()
  await expect(preview).toBeInViewport()
  expect(
    await preview.evaluate((element) => {
      const style = getComputedStyle(element)
      return [
        style.whiteSpace,
        style.textOverflow,
        style.overflow,
        element.scrollWidth > element.clientWidth,
      ]
    }),
  ).toEqual(['nowrap', 'clip', 'hidden', true])
  await preview.tap()
  await expect(list).toBeVisible()
  await expect(weeks).toHaveCount(1)
  const last = list.locator('.mobile-month-open').filter({ hasText: title }).last()
  await last.scrollIntoViewIfNeeded()
  await expect(last).toBeInViewport({ ratio: 0.99 })
  await expect(weeks).toBeInViewport({ ratio: 0.99 })
  await last.tap()
  await expect(page.locator('.mobile-task-page')).toBeVisible()
  await page.getByRole('button', { name: 'Back', exact: true }).tap()
  await expect(last).toBeInViewport({ ratio: 0.99 })
  await openDate('2026-11-11')
  await expect(list).not.toContainText(title)
  await expect(day('2026-11-11')).toHaveAttribute('aria-expanded', 'true')
  await openDate('2026-11-11')
  await expect(list).toHaveCount(0)
})

test('mobile choices float by the tapped control and dismiss without changing the draft', async ({
  page,
}) => {
  await page.goto('/?mobile=1')
  await tab(page, 'Calendar')
  const trigger = page.locator('.calendar-view-trigger')
  await trigger.tap()
  const menu = page.locator('.mobile-popup')
  await expect(menu).toHaveAccessibleName('Calendar view')
  await expect(menu).toBeInViewport({ ratio: 0.99 })
  const position = await menu.evaluate((el) => {
    const bounds = el.getBoundingClientRect()
    const trigger = document.querySelector('.calendar-view-trigger')!.getBoundingClientRect()
    return {
      near: Math.abs(bounds.top - trigger.bottom) < 10,
      underIcon: bounds.left < trigger.left && bounds.right > trigger.left,
      shadow: getComputedStyle(el).boxShadow !== 'none',
    }
  })
  expect(position).toEqual({ near: true, underIcon: true, shadow: true })
  await expect(menu.getByRole('button', { name: 'Day', exact: true })).toHaveAttribute(
    'aria-pressed',
    'true',
  )
  await page.touchscreen.tap(30, 490)
  await expect(menu).toHaveCount(0)
  await tab(page, 'Tasks')
  await page.locator('.mobile-compose').tap()
  const input = page.locator('.new-task-input')
  await input.fill('Order lunch')
  const priority = page.locator('.add-task-chips .is-priority')
  await priority.tap()
  await expect(menu).toHaveAccessibleName('Priority')
  await page.keyboard.press('Escape')
  await expect(menu).toHaveCount(0)
  await expect(input).toHaveValue('Order lunch')
  await expect(input).toBeFocused()
  await expect(priority).toHaveAccessibleName('Priority: None')
})

test('mobile defaults keep the selected value, arrow and menu within a small screen', async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 640 })
  await page.goto('/?mobile=1')
  await page.locator('.mobile-title-button').tap()
  await page.getByRole('button', { name: 'Settings', exact: true }).tap()
  await page.getByRole('button', { name: 'Defaults', exact: true }).tap()
  const buttons = page.locator('.mobile-select')
  await expect(buttons).toHaveCount(12)
  const menu = page.locator('.mobile-popup')
  for (const button of await buttons.all()) {
    const arrow = await button.evaluate((button) => {
      const icon = button.querySelector('svg')!.getBoundingClientRect()
      const label = button.querySelector('span')!.getBoundingClientRect()
      const field = button.getBoundingClientRect()
      return {
        inset: field.right - icon.right,
        center: Math.abs(icon.top + icon.height / 2 - field.top - field.height / 2),
        space: icon.left - label.right,
      }
    })
    expect(arrow.inset).toBeGreaterThanOrEqual(8)
    expect(arrow.space).toBeGreaterThanOrEqual(5)
    expect(arrow.center).toBeLessThan(1)
    await button.tap()
    await expect(menu).toBeInViewport({ ratio: 0.99 })
    await expect(menu.locator('[aria-pressed="true"]')).toBeInViewport({ ratio: 0.99 })
    await page.keyboard.press('Escape')
    await expect(menu).toHaveCount(0)
  }
  const priority = page.getByRole('button', { name: 'Default task priority' })
  await priority.tap()
  await menu.getByRole('button', { name: 'High', exact: true }).tap()
  await expect(menu).toHaveCount(0)
  await expect(priority).toHaveAccessibleDescription('High')
  await page.keyboard.press('Tab')
  await priority.focus()
  await priority.press('Enter')
  await expect(menu.getByRole('button', { name: 'High', exact: true })).toBeFocused()
  await page.keyboard.press('Escape')
  await expect(priority).toBeFocused()
})

test('mobile form menus close independently and keep the current draft', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 640 })
  await page.goto('/?mobile=1')
  const button = (name: string) => page.getByRole('button', { name, exact: true })
  const popup = page.locator('.mobile-popup')
  await tab(page, 'Tasks')
  await page.locator('.mobile-title-button').tap()
  await button('New project').tap()
  const project = page.locator('#project-name')
  await project.fill('Garden')
  await button('Status').tap()
  await expect(popup).toHaveAccessibleName('Status')
  await expect(popup).toBeInViewport({ ratio: 0.99 })
  await page.keyboard.press('Escape')
  await expect(popup).toHaveCount(0)
  await expect(project).toHaveValue('Garden')
  await button('Status').tap()
  await popup.getByRole('button', { name: 'On hold' }).tap()
  await expect(button('Status')).toHaveAccessibleDescription('On hold')
  await button('Notebook').tap()
  await expect(popup).toHaveAccessibleName('Notebook')
  await page.keyboard.press('Escape')
  await expect(popup).toHaveCount(0)
  await button('Cancel').tap()
  await tab(page, 'Habits')
  await button('New habit').tap()
  await button('Weekly').tap()
  await button('Times a week').tap()
  await popup.getByRole('button', { name: '5 times a week' }).tap()
  await expect(button('Times a week')).toHaveAccessibleDescription('5 times a week')
  await button('Cancel').tap()
  await tab(page, 'Calendar')
  await button('Calendar actions').tap()
  await button('View options').tap()
  await button('Last hour').tap()
  await expect(popup).toBeInViewport({ ratio: 0.99 })
  await expect(popup.getByRole('button', { name: '24:00' })).toBeInViewport({ ratio: 0.99 })
  await popup.getByRole('button', { name: '22:00' }).tap()
  await expect(button('Last hour')).toHaveAccessibleDescription('22:00')
  await button('Done').tap()
  await expect(page.locator('.calendar-options-dialog')).toHaveCount(0)
})

test('mobile note styles keep the editor selection and keyboard focus', async ({ page }) => {
  await page.goto('/?mobile=1')
  await page.getByRole('button', { name: 'New note', exact: true }).tap()
  const editor = page.locator('.tiptap').first()
  await editor.tap()
  await page.keyboard.type('Train route')
  const style = page.getByRole('button', { name: 'Text style' })
  await style.tap()
  const menu = page.locator('.mobile-popup')
  await expect(menu).toHaveAccessibleName('Text style')
  await expect(editor).toBeFocused()
  await menu.getByRole('button', { name: 'Heading 2' }).tap()
  await expect(menu).toHaveCount(0)
  await expect(editor).toBeFocused()
  await page.keyboard.type(' home')
  await expect(editor.locator('h2')).toHaveText('Train route home')
  await expect(style).toHaveAccessibleDescription('Heading 2')
})

test('mobile calendar time choices reveal the current time above a short form', async ({
  page,
}) => {
  await page.goto('/?mobile=1')
  await tab(page, 'Calendar')
  await page
    .getByRole('button', { name: /^Add all-day task on/ })
    .first()
    .tap()
  const title = page.getByRole('textbox', { name: 'Calendar task title' })
  await title.fill('Tea break')
  await page.getByRole('button', { name: 'Schedule', exact: true }).tap()
  const popup = page.locator('.mobile-popup')
  await popup.getByRole('button', { name: 'Start and end' }).tap()
  await expect(popup).toHaveCount(0)
  await page.setViewportSize({ width: 320, height: 465 })
  const start = page.getByRole('button', { name: 'Start time', exact: true })
  await start.tap()
  await expect(popup).toBeInViewport({ ratio: 0.99 })
  await expect(popup.getByRole('button', { pressed: true })).toBeInViewport({ ratio: 0.99 })
  await popup.getByRole('button', { name: '9:15 AM', exact: true }).tap()
  await expect(start).toHaveAccessibleDescription('9:15 AM')
  await expect(title).toHaveValue('Tea break')
})

test('mobile month uses Today’s row layout and follows the saved checkbox side', async ({
  page,
}) => {
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await page.clock.setFixedTime(new Date('2026-11-03T12:00:00'))
  await page.addInitScript(() => {
    localStorage.setItem('stash-calendar-date', '2026-11-03')
    localStorage.setItem('stash-calendar-view-mobile', 'month')
  })
  await page.goto('/?mobile=1')
  const button = (name: string) => page.getByRole('button', { name, exact: true })
  const title = 'Pack the camera'
  const row = page.locator('.mobile-task-row').filter({ hasText: title })
  const placement = () =>
    row.evaluate((row) => {
      const checkbox = row.querySelector('.task-check')!
      const check = checkbox.getBoundingClientRect()
      const text = row.querySelector('.mobile-row-title')!.getBoundingClientRect()
      const bounds = row.getBoundingClientRect()
      return {
        side: check.left > text.left ? 'Right' : 'Left',
        x: Math.round(check.left),
        title: Math.round(text.left),
        size: check.width,
        height: bounds.height,
        centered: Math.abs(check.top + check.height / 2 - (bounds.top + bounds.height / 2)) < 1,
        tappable: checkbox.contains(document.elementFromPoint(check.left + 11, check.top + 11)),
      }
    })
  await tab(page, 'Tasks')
  await page.locator('.mobile-compose').tap()
  await page.locator('.new-task-input').fill(title)
  await page.locator('.add-task-submit').tap()
  await expect(page.locator('.mobile-add-task')).toHaveCount(0)
  for (const side of ['Right', 'Left', 'Right']) {
    if (
      (await page.locator('.mobile-app').getAttribute('data-checkbox-side')) !== side.toLowerCase()
    ) {
      await page.locator('.mobile-title-button').tap()
      await button('Settings').tap()
      await button('Appearance').tap()
      await button('Checkbox side').tap()
      await page.locator('.mobile-popup').getByRole('button', { name: side }).tap()
      await button('Back').tap()
      await button('Back').tap()
    }
    await row.scrollIntoViewIfNeeded()
    const today = await placement()
    expect(today).toMatchObject({ side, size: 18, centered: true, tappable: true })
    await tab(page, 'Calendar')
    if (!(await page.locator('.mobile-month-list').count())) {
      await button('Show 2026-11-03').tap({ position: { x: 17, y: 12 } })
    }
    await expect(page.locator('.mobile-header .mobile-compose')).toBeVisible()
    await row.scrollIntoViewIfNeeded()
    expect(await placement()).toEqual(today)
    await tab(page, 'Tasks')
  }
})

test('mobile task fields align, open from their labels and keep the next status action separate', async ({
  page,
}) => {
  await page.goto('/?mobile=1')
  await tab(page, 'Tasks')
  await page.locator('.mobile-compose').tap()
  await page.locator('.new-task-input').fill('Pick up laundry')
  await page.locator('.add-task-submit').tap()
  await expect(page.locator('.mobile-add-task')).toHaveCount(0)
  await page.locator('.mobile-task-label').filter({ hasText: 'Pick up laundry' }).tap()

  const fields = page.locator('.mobile-task-fields')
  const labels = fields.locator('label')
  await expect(labels).toHaveText(['Status', 'Priority', 'Date', 'Repeat', 'Reminders', 'Tags'])
  const columns = await labels.evaluateAll((labels) =>
    labels.map((label) => {
      const control = (label as HTMLLabelElement).control!
      return Math.round(control.getBoundingClientRect().left)
    }),
  )
  expect(new Set(columns).size).toBe(1)
  const next = fields.getByRole('button', { name: 'Next status: Doing' })
  const arrow = await next.evaluate((button) => {
    const bounds = button.getBoundingClientRect()
    const svg = button.querySelector('svg')!
    const icon = svg.getBoundingClientRect()
    const hit = document.elementFromPoint(bounds.left + 42, bounds.top + bounds.height / 2)
    return {
      centered: Math.abs(icon.left + icon.width / 2 - bounds.left - bounds.width / 2) < 1,
      // Measure layout widths before the screen transition scales the page.
      ratio: parseFloat(getComputedStyle(svg).width) / parseFloat(getComputedStyle(button).width),
      extendedTarget: button.contains(hit),
    }
  })
  expect(arrow.centered).toBe(true)
  expect(arrow.ratio).toBeGreaterThanOrEqual(0.5)
  expect(arrow.extendedTarget).toBe(true)
  await next.tap()
  await expect(fields.getByRole('button', { name: 'Status: Doing' })).toBeVisible()
  const editors = ['Status', 'Priority', 'Date & time', 'Repeat', 'Reminders', 'Edit tags']
  for (const [index, name] of editors.entries()) {
    await labels.nth(index).tap()
    const picker = page.locator(
      index < 2 || name === 'Edit tags' ? '.mobile-popup' : '.mobile-sheet',
    )
    await expect(picker).toHaveAccessibleName(name)
    await page.keyboard.press('Escape')
    await expect(picker).toHaveCount(0)
  }
  // The value column is a touch target, not a text box. Inspect it before release
  // and with its menu open, including the persistent expanded state on Tags.
  for (const value of await fields.locator('.mobile-task-value').all()) {
    const bounds = (await value.boundingBox())!
    await page.mouse.move(bounds.x + 10, bounds.y + bounds.height / 2)
    await page.mouse.down()
    await expect(value).toHaveCSS('background-color', 'rgba(0, 0, 0, 0)')
    await page.mouse.up()
    const editor = page.locator('.mobile-popup, .mobile-sheet')
    await expect(editor).toBeVisible()
    await expect(value).toHaveCSS('background-color', 'rgba(0, 0, 0, 0)')
    await page.keyboard.press('Escape')
    await expect(editor).toHaveCount(0)
  }
})

test('mobile tag editing keeps the draft and suggestions above a landscape keyboard', async ({
  page,
}) => {
  await page.emulateMedia({ reducedMotion: 'reduce' })
  await page.goto('/?mobile=1')
  await tab(page, 'Tasks')
  await page.locator('.mobile-compose').tap()
  await page.locator('.new-task-input').fill('Check release #bug #mobile')
  await page.locator('.add-task-submit').tap()
  await expect(page.locator('.mobile-add-task')).toHaveCount(0)
  await page.locator('.mobile-task-label').filter({ hasText: 'Check release' }).tap()
  const field = page.locator('.mobile-task-tags')
  await field.tap()
  const popup = page.getByRole('dialog', { name: 'Edit tags' })
  const input = popup.getByRole('textbox')
  await expect(input).toBeFocused()
  await expect(popup).toHaveAttribute('data-side', 'top')
  await expect(input).toBeInViewport()
  const start = await input.boundingBox()
  for (const height of [760, 640, 505]) {
    await page.setViewportSize({ width: 390, height })
    await expect(popup).toHaveAttribute('data-side', 'top')
    await expect
      .poll(async () => Math.abs((await input.boundingBox())!.y - start!.y))
      .toBeLessThan(2)
  }
  await input.fill('new one')
  const create = popup.getByRole('button', { name: 'Create new-one' })
  await expect(create).toBeVisible()
  await expect.poll(async () => Math.abs((await input.boundingBox())!.y - start!.y)).toBeLessThan(2)
  await page.setViewportSize({ width: 915, height: 127 })
  for (const item of [popup, input, create, popup.getByLabel('Done editing tags')]) {
    await expect(item).toBeInViewport({ ratio: 0.99 })
  }
  await expect(input).toHaveValue('new one')
  await create.tap()
  await expect(input).toBeFocused()
  await input.fill('a'.repeat(50))
  await expect(popup.getByRole('button', { name: /^Create / })).toBeInViewport({ ratio: 0.99 })
  expect(
    await popup.locator('.mobile-tag-options').evaluate((el) => el.scrollWidth - el.clientWidth),
  ).toBe(0)
  await page.setViewportSize({ width: 390, height: 844 })
  await page.keyboard.press('Escape')
  await expect(field.locator('.chip')).toHaveText(['bug', 'mobile', 'new-one'])
})
