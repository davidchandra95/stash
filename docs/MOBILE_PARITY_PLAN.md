# Mobile parity plan: Projects, Tasks, Calendar, Habits

Goal: close the desktop-only gaps in the Android app (`src/mobile/*`) without forking logic. Shared
models, stores and actions stay shared; only touch UI is new. Read [DESIGN.md](../DESIGN.md#android)
first: 48px targets, bottom sheets, `?mobile=1` checks at 390×844 and 844×390.

Status: **plan only, no code changed.** Findings below come from reading the code, not from running
the app on a device.

## What the audit found (corrections to the list)

| Item | Real state |
| --- | --- |
| Custom task filters | Truly missing on mobile. Data layer is shared and already complete. |
| Projects overview | Mobile `ProjectList` **already has** List + Timeline and a collapsible "Other projects · N". Missing: sort, "Active and planned / All" toggle, drawer "Other projects", overdue indicator. |
| Reordering / board drag | Missing. DESIGN.md currently says board moves use the Status sheet *because drag fights scrolling*. This plan changes that rule (see Phase 4). |
| Task / habit details | Footer timestamps, legacy `dueTime` row and a themed date picker are missing. The resizable inspector is desktop-only by nature. |
| Calendar | Mobile is gated by `mobile` in `TaskCalendar.tsx` in ~15 places (views, drag, draft, header, keys). |
| Reminders | Already at parity (Android `AlarmManager` + snooze). No work; verify only. The macOS `.app` limitation is not a mobile concern. |

## Shared facts that shape the work

- Filters live in `Appearance.taskFilters` (`src/projects/filters.ts`), saved via
  `state.setAppearance`, which mobile already calls. `normalizeTaskFilters`, `matchesFilter`,
  `filterGroups`, `openFilterCount`, `describeFilter`, `newTaskDefaults` are reusable as is.
- Desktop reorder is `reorderTask(task, before, after)` + `sortBetween` (`projects/actions.ts`).
  Mobile can call the same actions; only the gesture is new.
- `MobileApp.tsx` is 1878 lines and has **uncommitted edits** (as do `mobile.css`, `NewTask.tsx`,
  `ResizableTaskDetail.tsx`, `schedule.ts`, `reminderService.ts`). New UI goes in new files
  (`MobileFilters.tsx`, `MobileCalendar*.tsx`, `useTouchReorder.ts`) and `MobileApp.tsx` gets only
  small wiring edits, to avoid clobbering in-flight work.

## Phase 1: Custom task filters (highest value, lowest risk) — done 2026-11-29, uncommitted

Implemented as planned. Shared `saveTaskFilter` / `deleteTaskFilter` live in
`src/projects/filterActions.ts` (desktop uses them too) and `copyFilter` in `filters.ts`; mobile UI
is in `MobileFilters.tsx` plus wiring in `MobileApp.tsx` / `MobileProjects.tsx`. Checked in the
browser preview at 390×844 (dark), not on a device. New and duplicate are disabled at `maxFilters`.

1. **Routing.** Extend `TaskDateView` in `mobile/navigation.ts` to `TaskListView | \`filter:${string}\``.
   `taskViewMeta` has no filter entry, so resolve filter title/description/empty text via
   `filterOf` + `describeFilter` in a small mobile helper.
2. **List page.** `TaskDateList` gets a filter branch using `filterGroups`, and a `NewTaskForm`
   seeded with `newTaskDefaults(filter)` (hidden when `status === 'done'`, as on desktop).
3. **Create / edit.** Reuse `FilterDialog` unchanged: mobile already shows `ProjectDialog` the same
   way, and dialogs stay centred above the keyboard per DESIGN.md. Add a mobile CSS pass so the
   chip rows wrap and every chip is a 44px target.
4. **Drawer.** A "Filters" section after Task tags with a `+` action, a row per filter (`ListFilter`
   icon, `openFilterCount` when counts are on), and the empty hint.
5. **Edit / duplicate / delete.** App-bar actions button on a filter page opens a bottom sheet:
   Edit, Duplicate (new id, "Name copy", same cap `maxFilters`), Delete. Delete reuses the desktop
   `deleteFilter` flow (undo `.notice`, fall back to Today if the open page is deleted). Move
   `saveFilter` / `deleteFilter` out of `useAppController.ts` into a shared helper so both shells
   use one implementation.
6. Tests: `filters.test.ts` for duplicate; `mobile.test.tsx` for drawer row, page, create via
   dialog, delete + undo, deleted-filter fallback.

## Phase 2: Projects overview and drawer

1. Drawer: collapsible "Other projects · N" under the open projects (same `isOpenProject` split as
   `Sidebar.tsx`), using the existing `projectRow`.
2. Overdue indicator (no Activity Rail on a phone): a count badge on the **Today** drawer row and a
   dot on the app-bar menu button when overdue tasks exist, using `todayGroups(...)` like
   `ActivityRail.tsx`. Dot, not number, on the menu button so it stays 48px clean.
3. `ProjectList`: add an "Active and planned / All" toggle (reuses the `LayoutSwitch` pattern) and a
   **Sort** button opening a sheet with the six desktop keys (name, status, dates, progress, health,
   open tasks) and ascending/descending, via the existing `sortSummaries`. Keep cards rather than a
   table: a 6-column table does not fit 390px. Timeline respects the same filter and sort.
4. Tests: toggle hides/shows non-open projects; sort order; badge appears only when overdue > 0.

## Phase 3: Task and habit details — done 2026-11-29, uncommitted

Implemented as planned: shared `when()` in `projects/stamp.ts`, `mobile-detail-footer` on the task
and habit pages, legacy due-time row, and `DateFields` now uses an inline `DateCalendar` (also
used by project Start/End). Checked in the browser preview at 390×844 and 844×390 (dark) only.

1. Footer on `TaskPage`: `Created … · Edited …` (same `when()` formatter as `TaskDetail.tsx`).
   `MobileHabitPage`: `Started …` + `Archived`. Extract the shared formatter if it is not exported.
2. Legacy `dueTime` row shown only when the field is set (mirror `TaskDetail.tsx` lines ~227–235).
3. Replace native `<input type="date">` in `DateFields` with a bottom sheet holding the shared
   `DateCalendar` plus Clear and Today, so dates match theme, first-day-of-week and desktop
   behaviour. Keep the row showing the formatted date.
4. Explicit non-goal: the resizable side inspector. Phones keep full-screen pages; record this in
   DESIGN.md as intentional.

## Phase 4: Reordering and board drag

Needs a decision because it reverses a written rule. Recommended order, each shippable alone:

- **4a Accessible fallback (done 2026-11-29, uncommitted; sheet only opened from project list/board,
  so smart lists omit it):** "Move up / Move down" in the task actions sheet, calling
  `reorderTask` within the task's group. Also good for TalkBack.
- **4b List reorder (done 2026-11-29, uncommitted; deviations: logic lives in
  `mobile/useTouchReorder.ts` and desktop `ProjectPane` was left untouched rather than refactored,
  and neighbours don't slide, an accent drop line marks the gap instead; keyboard Up/Down on the
  grip added; checked in the preview with a real mouse drag, not on a touch device):** a 48px drag handle at the row's trailing edge (`touch-action: none` on the
  handle only, so scrolling elsewhere is unaffected). Pointer-based, 6px threshold, edge
  auto-scroll, `motion.reorder` for neighbours. Extract the pointer logic now inlined in
  `ProjectPane.tsx` into `useTouchReorder` shared by both shells rather than copying it.
- **4c Board cross-column drag (done 2026-11-29, uncommitted; logic in `mobile/useBoardDrag.ts`,
  `BoardColumns` in `MobileProjects.tsx`; checked in the preview with synthetic touch and mouse
  pointer events including edge auto-scroll, not on a touch device, where Android's own long-press
  handling is the main risk):** long-press (~350ms) on a card lifts it; drag over snap-scrolling
  columns with horizontal auto-scroll at the edges; drop sets status via the same code path as
  `TaskBoard.tsx`. Status sheet stays as the fallback.
- Update the Android Projects bullet in DESIGN.md (board bullet currently forbids drag).

## Phase 5: Calendar (largest; staged)

**5.1–5.3 and 5.6 done 2026-11-29, uncommitted** (view sheet in `mobile/CalendarViewSheet.tsx`,
own storage keys `stash-calendar-view-mobile` / `-span-mobile`, Week/Multi-Day scroll sideways at
88px columns, Year 2×6 in portrait, draft is a `MobileSheet`, Android Back closes any open
screen-owned sheet, hardware-keyboard shortcuts enabled). Checked in the preview at 390×844 and
844×390 only. Month cells at 56px wide show tiny task chips, worth a look on a device. **5.4 and 5.5 done 2026-11-29, uncommitted:** a 350ms hold (8px drift
cancels it, so swipes scroll) starts create-by-drag on slots and all-day cells and move-by-drag on
blocks; a hold released in place arms the block, whose round resize grips start at once. Logic
is in `TaskCalendar.tsx` (`afterHold`, `beginMove`, `gesture` extended). Checked in the preview
with synthetic touch pointer events (create, move, resize, sideways edge scroll, all at 390×844),
not on a device; the preview's rAF ran at about 2 fps, so edge-scroll speed is unmeasured. Not
done: dragging a block onto another month cell with auto-scroll of the month, and vertical page
scroll during a Month drag. The draft's Day / Last day fields are still
native date inputs (the Phase 3 `DateFields` calendar is not used by `ScheduleFields`).

Constraints to keep: past unfinished blocks dim, red only for missed due dates; Google-style
compact cards; the TickTick-style single view menu. Calendar already shares `TaskCalendar`, so the
work is un-gating `mobile` branches one at a time.

1. **Views.** Replace the Day/3-days `<select>` with the desktop view menu. Phone-appropriate set:
   Day, 3 Days, Week (min column width + horizontal scroll), Month, Year (4×3 may need 3×4 at
   390px), Agenda, Multi-Day (2–14). Persist mobile view in its own storage key.
2. **Header drilldown.** Enable day-header and month-cell taps to open that day (`showDay`);
   remove `disabled={mobile || …}` and the matching Month/Year handlers.
3. **Draft.** Open `CalendarDraft` as a bottom sheet (`MobileSheet`) instead of a modal dialog;
   keep its fields and autosave behaviour.
4. **Touch create.** Long-press an empty slot, then drag to size a range/span. Reuse
   `beginCreate` (already pointer-based) with a long-press gate so vertical scroll still works.
5. **Touch reschedule + resize.** Desktop moves blocks with HTML5 `dragstart`, which does not fire
   from touch. Add a pointer-driven path (long-press to pick up, ghost from existing `Ghost`
   logic, same `DropPlan`) and top/bottom resize handles on the selected block.
6. **Keyboard shortcuts.** Enable the existing handler when a hardware keyboard is present
   (`pointer: fine` or first keydown); no touch UI needed.
7. Tests: `calendarLayout` tests for any new pure helpers; `mobile.test.tsx` for view switching,
   drilldown and draft sheet. Drag gestures need a manual pass on a device or emulator.

## Phase 6: Reminders (verify only)

Confirm snooze actions and boot restore on an Android build; no code expected.

## Order, size, verification

Suggested order: 1 → 3 → 2 → 4a → 5.1–5.3 → 4b/4c → 5.4–5.6. Rough size: P1 small–medium,
P2 small, P3 small, P4 medium, P5 large (touch drag is the risk).

Per phase: `npm test` (focused files first), `npm run build`, then `?mobile=1` at 390×844 and
844×390, light and dark, plus the short-viewport keyboard case. Report browser-preview checks and
native Android checks separately. Update DESIGN.md as each phase lands.

## Open decisions (defaults assumed)

1. Reverse the DESIGN.md "no drag on board" rule? Default: yes, with long-press and handle.
2. Overview table on phone? Default: no, keep cards + sort sheet.
3. Week/Multi-Week on a phone: horizontal scroll with fixed min column width. Default: yes.
4. Filters device-only (as desktop) vs. synced. Default: unchanged, same as desktop.

## Not verified yet

Month/Year/Agenda CSS at 390px, whether `MobileApp` persists the project list layout across
navigation, and Android touch behaviour of `beginCreate`. Each phase starts by checking these.
