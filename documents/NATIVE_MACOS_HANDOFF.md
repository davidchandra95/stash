# Stash for Mac handoff

24 December 2026 | Native preview on `main`

**Start with typing CPU in the full Mac app.** Large notes open faster and take less time to redraw. Key handling in the large note barely changed. Measure a visible window before choosing the next optimization.

## What is already in main

- `3a47ea3` adds a resizable calendar beside tasks and project boards, shared time zone and visible hours settings, drag and drop between panes, card ordering and **Won't do**. A work period and a deadline can differ. Keep both when moving a task.
- `8272055` speeds up note loading and saving, reuses unchanged blocks around folded headings, and caches rendered pictures. The header and info pane share counts. Moving the caret no longer restarts autosave.
- Earlier work includes separate note windows, the menu bar panel, notebook trees and search, saved filters, linked Markdown folders, PDF reading and on-device editor dictation. Keep **Doing**, the separate advance and complete actions, and the current task panel.

Use the existing Stash app and shared Rust code for behavior. Use the [prototype](stash-2/index.html) for appearance. Read [DESIGN.md](../DESIGN.md) before UI changes. Keep drawing previews read-only and Mermaid as editable code.

## 1. Measure and reduce typing CPU

These are medians of five release runs per build on an M5 Pro running macOS 27.2.1. Both tests used hidden windows and generated notes with images and tables. The targets are proposed for a visible app at 1800 × 1129 points and ten keys per second.

| Measure | 17,185 characters | 149,481 characters |
|---|---:|---:|
| Full app test process CPU with autosave, before → after | 12.94% → 12.22% | 22.62% → 16.51% |
| Proposed visible app CPU target | ≤ 8% | ≤ 10% |
| Editor alone, CPU with forced redraw | 7.46% | 9.76% |
| Open from disk, before → after | 75.47 → 67.30 ms | 196.92 → 149.43 ms |
| Key handling and layout, before → after | 5.20 → 4.92 ms | 4.19 → 4.26 ms |
| Text edit and full redraw, before → after | 3.40 → 2.41 ms | 5.35 → 3.63 ms |
| Proposed median time from key to visible character | ≤ 17 ms | ≤ 20 ms |

- [ ] Repeat the release tests below. Then measure the delay until the character appears on screen in a visible window. Use the same hardware, note sizes and typing rate. Record the median, 95th percentile and process CPU for each size. Hidden-window timings cannot confirm the visible targets.
- [ ] Profile `storedEditorSpeed` in Instruments with Time Profiler. Compare continuous typing, pauses and idle time. Compare the same text with and without pictures and tables. Separate time spent on UI updates, layout, encoding and writing to disk before changing code. The two existing benchmarks use different drawing methods, so their CPU difference cannot be attributed to autosave alone.
- [ ] Recheck saved content after reopening. Keep the 750 ms idle save and two-second maximum wait during continuous typing. Confirm undo, redo, folded sections, list exits, the caret after Return, image resizing and table edits still work. Check scrolling for jumps and blank areas.

Start in [SpeedTests.swift](../macos/Tests/StashEditorTests/SpeedTests.swift). Follow edits through [OpenNote](../macos/Sources/Stash/OpenNote.swift), [BlockTextView](../macos/Sources/StashEditor/BlockTextView.swift), [Storage](../macos/Sources/StashStorage/Storage.swift) and [SaveQueue](../macos/Sources/StashStorage/SaveQueue.swift).

## 2. Check the app on a real Mac

- [ ] Try a long note in light and dark mode, at narrow and wide sizes. Check input methods, VoiceOver, shortcut recording and dispatch, and moving a note between windows with unsaved typing and undo history.
- [ ] Open a long, nested notebook menu near the edge of a second display. Check long project and tag names in saved filters and labels in narrow Settings windows. Test Contents with deeply nested PDF bookmarks.
- [ ] In the menu bar panel, choose a date, save a task, create a quick note and open a pinned or recent note. Check the right-click menu, Settings switch and reopening the main window from the Dock.
- [ ] Drag tasks between the calendar and board across midnight and a daylight saving change. Verify deadlines, time zones, reminders, repeating tasks, cancelled cards, ordering and Undo after a move. Reopen the library and verify saved values.
- [ ] Confirm whether Home should use the editor's dictation feature. Leave this as a product decision. The current package requires macOS 27. Confirm the minimum supported version and whole-table selection when a text selection crosses a table before release.

## 3. Protect the separate libraries before switching apps

**The Git merge does not authorize a library switch.** Keep the Tauri app and the native preview installed separately. Their folders under `~/Library/Application Support/` are `local.upnote2.prototype` and `local.upnote2.native`. Never overwrite either with the other.

- [ ] Leave automatic sync off as David requested. Use ad hoc signing locally and leave the Developer ID distribution certificate unused. Test credential denial against the isolated server. Background sync must pause without prompting. Only a manual sync may request access. Verify real Keychain behavior separately with David before enabling automatic sync.
- [ ] Repeat the private-copy rehearsal before migration. The earlier snapshots had 117 regular notes each. One shared note differed and the native edit was waiting to sync. The older app alone had eight linked notes, one extra notebook and a managed PDF with a companion note. Preferences and history differed. Inventory current copies and reconcile these differences with David.
- [ ] Check linked files on disk, images, permissions, PDF files, search spacing and reference labels. The rehearsal used cached Markdown. It found spacing differences in 32 notes and two other differences involving links. Keep every original file and both versions of any conflicting edit.
- [ ] Back up both databases, linked folders and managed PDFs. Verify restores in isolation, including opening a restored library with the previous app. Check offline saves, disk errors, revision conflicts and recovery after an interrupted save. Obtain approval before any live switch.

## Run the checks

From the repository root on a Mac with Xcode and Rust installed, build the native app first. This also builds the shared Rust library. The sample launch uses fictional notes held in memory. Use a disposable library for persistence checks.

```sh
STASH_CODESIGN_IDENTITY=- ./macos/build-app.sh
codesign --verify --strict macos/build/Stash.app
open -n macos/build/Stash.app --args -sample
(cd macos && swift test --no-parallel)
(cd macos && STASH_SPEED=1 swift test -c release --no-parallel --filter 'typingSpeed|storedEditorSpeed|proseTypingSpeed|handlesThousandsOfNotes')
```

Run `./macos/test-sync.sh` for local sync and sign-in checks. It uses Go, Docker, a local PostgreSQL image and test credentials. The separate `./macos/test-library-copy.sh` reads the two installed libraries to make private temporary copies. Run it only when checking migration.

At handoff, 274 native tests passed and 42 opt-in tests were skipped in the normal run. Separate checks passed for 10 local sync and sign-in tests, recovery of 200 generated notes, and six screenshot tests covering 22 editor views. The web client passed 1,441 tests and its production build.

For supporting details see [measured results and rehearsal](NATIVE_MACOS_READINESS.md), [calendar and board rules](NATIVE_PLANNING_REVIEW.md) and [UI review](NATIVE_UI_REVIEW.md).
