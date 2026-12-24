# Stash for Mac handoff

24 December 2026 | Native preview on `main`

**Next review the five pending library changes and test on a second display.** The working tree reduces typing CPU and fixes a delayed idle save. The [visible-window measurements](NATIVE_MACOS_READINESS.md#visible-window-follow-up) used the built-in display at 1512 × 948 points. On battery the later large-note check measured 12.47% CPU at the median against a proposed 10%. Repeat on battery and mains power at 1800 × 1129 before signing off.

## What is already in main

- `3a47ea3` adds a resizable calendar beside tasks and project boards, shared time zone and visible hours settings, drag and drop between panes, card ordering and **Won't do**. A work period and a deadline can differ. Keep both when moving a task.
- `8272055` speeds up note loading and saving, reuses unchanged blocks around folded headings, and caches rendered pictures. The header and info pane share counts. Moving the caret no longer restarts autosave.
- Earlier work includes separate note windows, the menu bar panel, notebook trees and search, saved filters, linked Markdown folders, PDF reading and on-device editor dictation. Keep **Doing**, the separate advance and complete actions, and the current task panel.

Use the existing Stash app and shared Rust code for behavior. Use the [prototype](stash-2/index.html) for appearance. Read [DESIGN.md](../DESIGN.md) before UI changes. Keep drawing previews read-only and Mermaid as editable code.

## 1. Measure and reduce typing CPU

The original measurements below are medians of five release runs per build on an M5 Pro running macOS 27.2.1. Both tests used hidden windows and generated notes with images and tables. The targets are proposed for a visible app at 1800 × 1129 points and ten keys per second.

| Measure | 17,185 characters | 149,481 characters |
|---|---:|---:|
| Full app test process CPU with autosave, before → after | 12.94% → 12.22% | 22.62% → 16.51% |
| Proposed visible app CPU target | ≤ 8% | ≤ 10% |
| Editor alone, CPU with forced redraw | 7.46% | 9.76% |
| Open from disk, before → after | 75.47 → 67.30 ms | 196.92 → 149.43 ms |
| Key handling and layout, before → after | 5.20 → 4.92 ms | 4.19 → 4.26 ms |
| Text edit and full redraw, before → after | 3.40 → 2.41 ms | 5.35 → 3.63 ms |
| Proposed median time from key to visible character | ≤ 17 ms | ≤ 20 ms |

- [x] Repeated the release tests and measured visible typing, the first two seconds after typing and the next two idle seconds. The frame test uses a separate run so capturing the test window does not inflate the CPU numbers.
- [x] Profiled the full window with Instruments Time Profiler with and without pictures and tables. The formatting toolbar now fades in its own view. Refreshing the note preview no longer postpones the idle save.
- [x] Checked saved text after reloading from disk. The save queue still uses 750 ms idle and a two-second maximum wait. The new regression test checks the title and body on disk one second after the last edit, before any manual save.
- [x] Scrolled a 149,481-character note forward and back at 900 × 650 and 1280 × 800 in light and dark mode. The test checks table position, a resized image, a folded heading and unchanged text.
- [ ] Repeat on a display that fits the full target size. Check sustained trackpad scrolling and physical keyboard input alongside the synthetic tests.

Start in [SpeedTests.swift](../macos/Tests/StashEditorTests/SpeedTests.swift). Follow edits through [OpenNote](../macos/Sources/Stash/OpenNote.swift), [BlockTextView](../macos/Sources/StashEditor/BlockTextView.swift), [Storage](../macos/Sources/StashStorage/Storage.swift) and [SaveQueue](../macos/Sources/StashStorage/SaveQueue.swift).

## 2. Check the app on a real Mac

- [x] Tested recording a shortcut and rejecting a duplicate in narrow Settings. Checked long project and tag names in saved filters. The PDF sidebar now caps indentation and retains the destination through 32 bookmark levels.
- [x] Tested menu bar task capture with a date chosen by keyboard, quick note capture, opening a pinned and a recent note, Settings and hiding the icon. Return now confirms the date before submitting the task.
- [x] Exercised calendar and board drops, recurring and cancelled tasks, manual order and Undo. A separate storage test reopens overnight work spanning both New York clock changes with an independent deadline, a weekly repeat and two reminders.
- [ ] Check VoiceOver, physical input methods, shortcut dispatch and moving an unsaved note between windows with Undo. Synthetic composition and window transfer have automated coverage.
- [ ] Try a nested notebook menu at the edge of a second display. Check a physical right-click on the menu bar icon, the Settings switch and reopening from the Dock. Repeat the overnight moves by hand across the calendar and board.
- [ ] Confirm whether Home should use the editor's dictation feature. Leave this as a product decision. The current package requires macOS 27. Confirm the minimum supported version and whole-table selection when a text selection crosses a table before release.

## 3. Protect the separate libraries before switching apps

**The Git merge does not authorize a library switch.** Keep the Tauri app and the native preview installed separately. Their folders under `~/Library/Application Support/` are `local.upnote2.prototype` and `local.upnote2.native`. Never overwrite either with the other.

- [x] Tested denied credential access against the isolated server. Background sync paused without prompting and only manual sync could request access. Used local ad hoc signing.
- [ ] Keep automatic sync off and leave the Developer ID distribution certificate unused. Verify real Keychain behavior separately with David before enabling automatic sync.
- [x] Repeated the [private-copy rehearsal](NATIVE_MACOS_READINESS.md#library-rehearsal) on 24 December. Both copies opened all 117 regular notes and passed database restore checks.
- [ ] Review the five pending native changes with David using the private `Review.html` in the backup folder. One note body, two note statuses, one pin and one task’s schedule and deadline link differ. The previous app alone had eight linked notes, an extra notebook and a managed PDF with a companion note. Preferences and history also differ. Refresh the comparison before migration.
- [x] Compared the eight Markdown files on disk with the cache and checked access, the managed PDF and 12 embedded images per library. Fixed the two reference label differences and checked all 32 spacing differences. See the [rehearsal](NATIVE_MACOS_READINESS.md#library-rehearsal) for search spacing.
- [x] Backed up both databases, the linked folder and the managed PDF outside the repository. Checked restored copies, including a separate Tauri build opening the previous app’s data. Tested offline saves, a disk write failure and retry, conflicts and interrupted writes.
- [ ] Refresh backups and verify any new files before migration. Obtain approval before any live switch.

## Run the checks

From the repository root on a Mac with Xcode and Rust installed, build the native app first. This also builds the shared Rust library. The sample launch uses fictional notes held in memory. Use a disposable library for persistence checks.

```sh
STASH_CODESIGN_IDENTITY=- ./macos/build-app.sh
codesign --verify --strict macos/build/Stash.app
open -n macos/build/Stash.app --args -sample
(cd macos && swift test --no-parallel)
(cd macos && STASH_SPEED=1 swift test -c release --no-parallel --filter 'typingSpeed|storedEditorSpeed|proseTypingSpeed|handlesThousandsOfNotes')
```

For visible measurements, keep the test window uncovered. The window fits the available screen up to the target size. The `frames` run checks only the test process’s own window and saves no images.

```sh
cd macos
for mode in rich text frames; do
  STASH_SPEED=1 STASH_VISIBLE_SPEED=$mode swift test -c release --no-parallel --filter storedEditorSpeed
done
STASH_VISIBLE_SPEED=rich swift test --no-parallel --filter toolbarFadesAndRemainsClickableWhileTyping
STASH_SPEED=1 swift test -c release --no-parallel --filter scrollingLongNote
# Briefly installs the sample app’s status item and opens a Settings window.
STASH_TEST_PANEL=1 swift test --no-parallel --filter 'capturesFromTheMenuBar|recordsShortcutInNarrowSettings'
```

From the repository root, run `./macos/test-sync.sh` for local sync and sign-in checks. It uses Go, Docker, a local PostgreSQL image and test credentials. The separate `./macos/test-library-copy.sh` reads the two installed libraries to make private temporary copies. Run it only when checking migration.

On 24 December the native suite passed 278 tests and skipped 46 opt-in tests. Separate tests covered release benchmarks, the toolbar and menu bar, shortcut recording, ten local sync and sign-in checks, 200 recovered notes and screenshot comparisons. The web build and all 1,441 web tests passed on the latest run. The palette test failed on an earlier run. See [verification](NATIVE_MACOS_READINESS.md#verification).

For supporting details see [measured results and rehearsal](NATIVE_MACOS_READINESS.md), [calendar and board rules](NATIVE_PLANNING_REVIEW.md) and [UI review](NATIVE_UI_REVIEW.md).
