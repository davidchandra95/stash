# Native Mac readiness

Priority 7 covers typing speed, keyboard access and a rehearsal with both libraries. Keep the two data folders separate. No library switch is approved.

## Keyboard access

Settings > Shortcuts lets you record, clear and restore shortcuts. The recorder checks for duplicate assignments and protects standard commands such as Copy and Undo. Changes use the existing appearance preferences. Unknown commands from another client are kept.

| Action | Default |
|---|---|
| Search everything | ⌘K |
| Search note bodies outside Trash | ⇧⌘F |
| Previous or next note in link history | ⌘[ or ⌘] |
| Next or previous open tab, including PDFs | ⌃Tab or ⌃⇧Tab |
| Focus title or editor | ⌥⌘T or ⌥⌘E |
| Pin or unpin | ⌥⌘P |
| Insert or edit link | ⌥⌘K |
| Normal paragraph or heading 1 through 6 | ⌥⌘0 through ⌥⌘6 |
| Bullets, numbered list or checklist | ⌘7, ⌘8 or ⌘9 |

Search and link keys keep the existing Mac defaults. Duplicate, copy note link, strikethrough and inline code start without a shortcut. System shortcuts and some app actions remain fixed. Forward navigation follows note links within a tab.

## Editor performance

Typing reuses unchanged blocks, even with folded headings. Edits that change structure or visibility rebuild the layout. The editor positions visible and focused tables and reuses rendered pictures at their current size. The rendered image cache has a 32 MiB cost limit and a limit of 32 entries. The note header and info pane share word and character counts. Moving the caret no longer restarts a pending save.

Run these checks from `macos/` with the release build.

```sh
STASH_SPEED=1 swift test -c release --no-parallel --filter 'typingSpeed|storedEditorSpeed|proseTypingSpeed|handlesThousandsOfNotes'
```

On 24 December 2026, the original and updated release builds ran the same tests on an M5 Pro with macOS 27.2.1. Five pairs of runs alternated which build went first. The tables show the median result across five runs per build. Character counts are UTF-16 units. The rich notes repeat the bundled sample, including tables and images. The 149,481-character sample has 4,026 blocks.

The tables show **before → after** for each measurement.

| Rich note | 17,185 characters | 149,481 characters |
|---|---:|---:|
| Open from disk through first layout | 75.47 ms → 67.30 ms | 196.92 ms → 149.43 ms |
| Key handling and layout in the app | 5.20 ms → 4.92 ms | 4.19 ms → 4.26 ms |
| Key handling and layout in the app, 95th percentile | 9.21 ms → 8.19 ms | 7.82 ms → 7.87 ms |
| App test process CPU with autosave | 12.94% → 12.22% | 22.62% → 16.51% |
| Text edit with full editor redraw | 3.40 ms → 2.41 ms | 5.35 ms → 3.63 ms |
| Table edit with full editor redraw | 2.59 ms → 1.52 ms | 3.01 ms → 1.73 ms |
| Editor test process CPU with full redraw | 11.03% → 7.46% | 12.32% → 9.76% |

| Prose, time per edit | All sections open | One section folded |
|---|---:|---:|
| 2,200 paragraphs of 70 characters | 1.02 ms → 0.95 ms | 1.61 ms → 0.95 ms |
| 11 paragraphs of 14,000 characters | 4.43 ms → 3.61 ms | 4.27 ms → 3.60 ms |

- **Opening and typing from disk** use a temporary library and the full 1800 by 1129 point window. Opening includes reading the saved note and the first layout. During 54 keystrokes at ten per second, each timed key includes event handling and layout. CPU covers the whole interval, including autosaves. The test checks an automatic save before requesting a final save and comparing the stored document to the editor.
- **Prose** uses 154,000 characters of body text split across 2,200 short paragraphs or 11 long ones, plus two headings. Each case measures 100 edits in the middle of the note with the first section open or folded.
- **Drawing** uses a 1080 by 820 point editor. Each sample includes 300 edits with a newline every 30 keys and forces the visible area into a bitmap. It also runs the older 27,232 and 217,856 character cases and tests typing inside a table.

Large notes opened faster and full redraws took less time. For the large rich note, key handling and layout in the full window changed by less than 0.1 ms at both the median and the 95th percentile. CPU in that test exceeded the proposed 8% and 10% targets. Both windows were hidden. The visible tests below use normal drawing and a smaller window.

A separate release check with 3,000 added notes measured list layout at 20 ms, switching notes at 27 ms and search at 10 ms. These are single observations.

### Visible window follow-up

On 24 December 2026 the same M5 Pro ran five pairs of release builds, alternating the order. The built-in screen fit **1512 × 948 points**. The table shows medians across runs before and after the toolbar and autosave changes. Repeat at 1800 × 1129 points before accepting the proposed targets. Some runs overlapped other local builds or tests.

| Rich note | 17,185 characters | 149,481 characters |
|---|---:|---:|
| CPU during typing | 9.95% → 4.55% | 15.14% → 8.32% |
| CPU during the first two seconds after typing | 19.75% → 4.56% | 23.09% → 7.41% |
| CPU during the next two seconds | 2.45% → 2.28% | 2.57% → 2.27% |
| Key to visible character, median | 12.89 ms → 12.33 ms | 13.90 ms → 14.65 ms |
| Key to visible character, 95th percentile | 21.33 ms → 20.88 ms | 23.69 ms → 22.71 ms |

The main improvement was lower CPU use. Time Profiler showed repeated SwiftUI layout and display work during the 300 ms toolbar fade, both when typing began and when the toolbar returned. This also happened when pictures were removed and tables were flattened into paragraphs with the same text. The toolbar now has its own AppKit view. Its opacity changes without animating the rest of the window. The save queue still waits for 750 ms of inactivity or at most two seconds of continuous changes. The preview update at 600 ms used to restart the idle timer, delaying a short edit’s save to about 1.35 seconds.

- The test uses the full window with a temporary library. It sends 54 synthetic key events to the editor at ten per second. CPU covers the test process, including background saves. The visible run lets AppKit schedule layout and drawing.
- A separate run uses ScreenCaptureKit on this process’s test window only. It measures from entry to key handling to the first window-server timestamp with new dark pixels inside the typed character’s bounds. The test fails if any key is missed. This excludes keyboard hardware and physical panel delay. No frames are saved.
- In one comparison with pictures and tables removed, typing CPU was 12.05% → 4.17% and 12.65% → 5.22% for the small and large notes respectively. These are single runs. During rich-note saves the trace separated Swift JSON encoding from Rust processing and SQLite writes. No serialization or disk format changed.
- The new disk check reproduced stale title and body data one second after an edit and passed after the fix. The speed tests also compare the reloaded document with the edited one. The visible toolbar test checks fading, the always-visible preference, Undo and editor focus.

The later battery-powered check alternated three runs of the current build with two runs of the earlier toolbar build on the same screen. Current typing CPU was 5.50% and 12.47% at the median. On the larger note the current build ranged from 10.52% to 13.22% and the earlier build ranged from 9.45% to 19.99%. Both exceeded 10% in at least one run. This comparison does not isolate a regression. Keep the large-note CPU check open and repeat under controlled power conditions at the target size. A separate display run observed all 54 characters in each case, with medians of 12.06 ms and 12.21 ms.

See the [handoff](NATIVE_MACOS_HANDOFF.md#run-the-checks) for commands.

## Native window checks

- The sample menu bar panel exposed a date picker bug. AppKit reported the parent task field as the first responder while the calendar was open. Return submitted the task for today. The picker now handles keys in its own window. The test moves to tomorrow, confirms the date, checks that no task was submitted early, then saves the task. It also captures a quick note and opens recent and pinned notes. The menu test invokes Settings and Hide Menu Bar Icon directly.
- At 760 × 560, the shortcut recorder rejected a duplicate and accepted an unused shortcut. The long filter labels kept the project and tag controls inside the form. The deep PDF test uses a 32-level outline, a sibling and a page destination. The list shows the children of expanded sections and caps the depth offset at 64 points.
- The scrolling test visits tables in both directions at narrow and wide window sizes in both appearances. It checks the table against the visible area again after layout settles. The new calendar test verifies a 23:30 to 03:30 shift lasting three hours in March and five hours in November in New York, with a separate due date, weekly repeat and reminders 15 and 60 minutes before work starts.

## Library rehearsal

Run `macos/test-library-copy.sh` with the libraries in their normal locations. It uses SQLite backup from read-only connections. Test copies have new device IDs, empty sync queues, no live file-operation journal, private copies of managed PDFs and temporary files reconstructed from cached Markdown. A pending file operation stops the test. The script checks schema 23, integrity and foreign keys, opens both copies through the native storage layer, saves and rereads notes, verifies linked bytes and restores each test database. The comparison ignores local revision counters and operation IDs.

The 24 December 2026 rehearsal used fresh copies of both libraries.

- Both snapshots opened all 117 regular notes. After decoding, saving preserved the same document in all 117. Reading filled in default fields in 93. Of 32 whitespace differences, 29 disappeared when spaces and line breaks were reduced to single spaces. In each of the other three, the older index joined two words across a hard line break. The new preview preserves the word boundary. All non-whitespace characters matched. Two further differences came from stale fallback labels. The copies now resolve all 17 references, including a renamed note and a deleted task. A deleted task keeps its last label in the note and stays deleted. Loaded notes and new saves use the visible labels without replacing the fallback titles in the document. Unopened notes still use their stored search text until loaded. Checklists and tags matched.
- The previous app alone had eight linked notes, one extra notebook and one managed PDF with a companion note. The cached Markdown stayed byte-identical. The copied PDF matched its fingerprint.
- Four shared notes differed. All four native edits were newer and marked for sync. A read-only comparison of the fields found one changed body, two status changes and one pin change. The other three notes had identical text. Keep both copies of every differing note. Preferences and history also differ, with 62 history rows in the previous app and six in the native app.
- One of the ten shared task records differed in its schedule and whether the deadline is linked to it (`schedule` and `due_linked`). The native change was newer and waiting to sync. Both projects, both habits and eight check-ins matched.
- Both database restores passed the integrity checks and matched the original isolated table contents.

### Local backup and restore

The routine script reconstructs linked files from cached Markdown. For this rehearsal, an additional read-only comparison checked all eight original Markdown files on disk. All eight matched byte for byte and were readable and writable by the current user. The linked folder contained no other files. The managed PDF matched its size and fingerprint and opened with PDFKit. ImageIO decoded all 12 embedded images in each copy.

Both SQLite databases, linked files and managed PDFs were backed up under `~/Library/Application Support/Stash Backups/` in a private, timestamped folder. This is a local backup on the same Mac. It includes checksums and a private `Review.html` showing the five pending changes. No Keychain credentials were copied. Fresh restores matched every database table and file checksum.

A separate local build of the Tauri app at `e3566a1` used a different bundle identifier, a fixed temporary library path and a private web view. Its process was denied outbound connections and access to both live library directories. The test copy had a new device ID, cleared sync queues and redirected folder paths. It opened 125 notes, reached frontend readiness and passed the follow-up database integrity check. The installed app was left alone.

## Verification

- On 24 December, the follow-up Swift run passed 278 tests and skipped 46 opt-in tests. Separate runs covered timing, scrolling, the visible toolbar, the menu bar, shortcut recording, sync, recovery and screenshots.
- During the earlier toolbar comparison, six screenshot tests captured 27 views per build. Twenty-three were byte-identical. Four differed around the fading controls or scrollbars. The wide and narrow toolbar screenshots matched.
- All ten isolated sync and sign-in tests passed with generated data, a local server and test credentials. The real account and Keychain were left alone.
- All 17 linked-file Rust tests passed, including permission failures, external conflicts and recovery at interrupted save stages. A separate process used a temporary file-size limit to force a disk I/O error in the release storage library. The previous note survived. Removing the limit and retrying the same operation restored all 1,700,000 characters after reopening, with a clean integrity check.
- A separate process saved 200 generated notes and immediately terminated itself. The recovery test reopened all 200.
- The release app passed strict signature verification with a local ad hoc signature. Launching with `-sample` opened the main window. The distribution certificate was left unused.
- Scrollbar tests cover the note list, slash menu, editor, transcript, both axes, overlay tracking and overflow transitions. Permanent scrollbars use a 4 pt thumb and a 10 pt track.
- The web production build passed. With nested worktrees excluded, all 1,441 web tests passed on the latest run without web changes. On an earlier run the note navigation test tried to use the search field before the command palette loaded. This also failed on an unchanged export and passed when the exported test awaited the dynamic import.

## Before switching

1. Preserve both data folders and the previous app. Resolve pending edits, linked folders, managed PDFs, preferences and history explicitly. Never overwrite one library with the other.
2. Verify physical keyboard dispatch, scrolling, VoiceOver, input methods and multiple displays. Confirm the local signing and Keychain behavior before enabling automatic sync.
3. Refresh the backups and repeat the isolated restore if either library has changed. Get approval before changing the active library.
