# Android redesign: build plan

Design reference: [mobile-v3-tabs.html](mobile-v3-tabs.html). Written 22 Dec 2026.

Each stage leaves a working app and can be tried on a phone before the next one starts. Work stays in
`src/mobile/*` unless a stage says otherwise. Nothing is committed unless asked.

## Rules for every stage

- Same data, same store actions as desktop. No storage or sync changes.
- Colors come from the existing tokens, so every theme, accent and dark mode keeps working.
- Reuse the shared logic (`repeat.ts`, `reminders.ts`, `schedule.ts`, `smartInput.ts`, `actions.ts`).
  The prototype's own date and repeat code is throwaway.
- Android Back always closes the top sheet first, and a sheet's inner page before the sheet.
- Checks: type check, mobile tests, then `?mobile=1` at 360×780, 390×844, 844×390 and a short
  844×260, in light and dark. Then a debug build on the emulator.

## Stage 1: fixes, sizes and rows

Fix the three bugs found in the current app:

1. New-task row clips its placeholder in Today and Next 7 Days. `.smart-task-date-inline-wrap` is only
   styled in `src/styles/sidebar.css`, which mobile doesn't load. Move the rule to `projects.css`.
2. Habit card text is misplaced: `.mobile-habit-meta` needs `grid-column: 2`.
3. "Could not update system appearance" on every launch: `MobileApp.tsx` sends a `color-mix()` value and
   the Android plugin reads only hex and rgb. Resolve it to plain RGB before sending.

Then the new sizes in `mobile.css`:

| | Now | New |
| --- | --- | --- |
| Body text | 16 | 15 (text fields stay 16) |
| Top bar | 48 | 44 |
| Task rows | 56 | 44, or 50 with tags |
| Checkbox | 22 | 18 |
| Sheet rows | 48 | 40–42 |
| Buttons on the task page | 44 | 28 |
| Picker controls | 44 | 36 |

- Task rows: tags on a second line, date on the right, priority as the checkbox border color.
- Project page: one-line details, thin progress line, details in a sheet.
- Reorder by holding a row, replacing the grip (moved here from stage 4: the grip and ⋮ left no room
  for the date). Holding and letting go opens the actions, with Move up and Move down.
- `DESIGN.md`: replace the 48px target rule with the new one (44px rows; about 38px for compact task
  buttons and 36px for picker controls).

## Stage 2: task page and pickers (built, uncommitted)

- `TaskFields` in `MobileProjects.tsx` becomes: title, status button with arrow and ✓, priority, date,
  repeat, reminders, tags, subtasks, notes. Project moves to the page header, where tapping it opens the
  existing Project sheet. "Mentioned in" and the Created and Edited line stay.
- New `src/mobile/WhenSheet.tsx`: date, time, repeat and reminders in one sheet. Saves through
  `applyTaskScheduleChange`, `updateTaskDate` and `updateTask`.
- Small shared change: export the quick picks and status order that are private to `SmartDatePicker.tsx`
  and `TaskDetail.tsx`, so desktop and Android can't drift apart. No desktop behavior change.

Details the prototype skips:

- **Overnight ranges.** Desktop accepts an end time past midnight, so the end wheel must too.
- **Separate deadline.** Android can hold a work time and a different due date today. Desktop's picker
  merges them. Android will follow desktop, but a task that already has both shows its deadline as its own
  button, and it is replaced only when the date is changed, never on opening.
- **Multi-day schedules and other time zones** show as they are and stay untouched until edited.
- **Notifications off:** keep the Turn on and Open Settings prompts in the reminders view.
- **Screen readers:** the time wheels need a labelled alternative; use the shared `TimeSelect`.

## Stage 3: tabs and Add (built, uncommitted)

- Bottom tabs: Notes, Tasks, Calendar, Habits. Hidden in a note, a task, a PDF and while the keyboard
  is open.
- `navigation.ts`: each tab keeps its own stack, so switching tabs doesn't lose your place. Tapping the
  current tab returns to its first page. Back from a tab's first page goes to Notes, then leaves the app.
- The drawer goes away. Everything in it moves to the sheet under the page title: smart lists, Summary,
  projects, filters, task tags, notebooks, note status, tags, PDFs, Recent reminders, Sync, Settings and
  Trash. Activity opens from Habits.
- Checkboxes now default to the right edge, so lists need bottom space for the last row to scroll
  clear of the + button.
- Round + button. On Tasks and Calendar it opens the Add task sheet, using the shared smart input
  instead of the row at the top of each list. On Notes it starts a note, on Habits it opens New habit.
- Reminder taps, note links and PDF citations must still open the right page in the right tab.
- About 30 lines in the mobile tests go through the drawer and need rewriting for this.

## Stage 4: remaining main screens (built, uncommitted)

- Habits: seven-day grid, today highlighted, any of the seven days tickable. Uses the shared check-in and
  streak code.
- Notes list: smaller rows.
- Writing: formatting bar only while typing.
- Calendar: title opens the view list; keep the existing hold, drag and resize gestures.

## Stage 5: the rest, then a full pass (built, uncommitted)

- Screens not drawn yet take the same sizes and rows: Settings pages, tag and filter pages, note status,
  Trash, PDF reader, drawings, multi-day calendar and timeline. A short prototype first for any that
  needs a real layout decision.
- Landscape and tablets: bottom tabs shrink or hide on short screens so a writing line stays visible.
- Rewrite the Android section of `DESIGN.md`; correct the auto-sync note in `documents/ANDROID.md`.
- Full test suite, production build, and a complete run on the emulator and a real phone.

## Not included

- Search across notes and tasks together. The prototype shows it, but it is a new feature, not a restyle.
- Any desktop change beyond the shared exports in stage 2 and moving one CSS rule in stage 1.

## Main risks

- **Navigation (stage 3)** touches the most code: Back, links, reminders and tests.
- **Uncommitted work.** The checkout has many unfinished editor and settings changes. `src/mobile` and
  `src/projects` are clean, so stages 1–3 avoid them; stage 4's writing work is the likeliest overlap.
- **Small buttons.** 28px buttons with about 38px of tap space need a real thumb test at the end of
  stage 2, before the size spreads further.
