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

Large notes opened faster and full redraws took less time. For the large rich note, key handling and layout in the full window changed by less than 0.1 ms at both the median and the 95th percentile. CPU in that test still exceeds the proposed 8% and 10% targets. Both windows were hidden. Confirm CPU, scrolling and the delay until a character appears in a visible window before signing off on those targets.

A separate release check with 3,000 added notes measured list layout at 20 ms, switching notes at 27 ms and search at 10 ms. These are single observations.

## Library rehearsal

Run `macos/test-library-copy.sh` with the libraries in their normal locations. It uses SQLite backup from read-only connections. Test copies have new device IDs, empty sync queues, no live file-operation journal, private copies of managed PDFs and temporary files reconstructed from cached Markdown. A pending file operation stops the test. The script checks schema 23, integrity and foreign keys, opens both copies through the native storage layer, saves and rereads notes, verifies linked bytes and restores each test database. The comparison ignores local revision counters and operation IDs.

The last rehearsal found the following differences.

- Both snapshots opened all 117 regular notes. After decoding, saving preserved the same document in all 117. Reading filled in default fields in 93. Derived search text differed in spacing in 32 notes and in two notes containing links. The test counts those two separately and does not verify their rendered link labels. Checklists and tags matched.
- The previous app alone had eight linked notes, one extra notebook and one managed PDF with a companion note. The cached Markdown stayed byte-identical. The copied PDF matched its fingerprint.
- One shared note differed. The native copy had the newer edit marked for sync. The older plain text appeared in the native version history. Preferences and history also differ, with 62 history rows in the previous app and six in the native app.
- All ten task records including one deleted task, both projects, both habits and eight check-ins matched after excluding local metadata.
- Both database restores passed the integrity checks and matched the original isolated table contents.

The rehearsal checks cached Markdown. It cannot confirm newer edits on the original disks, linked image files or permissions. Restoring a sanitized test database checks SQLite recovery. A full rollback also needs a verified backup of real files, credentials and the previous app opening its library.

## Verification

- On 24 December, the normal Swift run passed 274 tests and skipped 42 opt-in tests. Separate runs covered timing, sync, crash recovery and editor screenshots. The library rehearsal above records an earlier check.
- Six screenshot tests captured 22 views of the editor in the old and new builds. Eighteen were pixel-identical. Changes in the other four were confined to the fading scrollbars and toolbar controls. The text, tables and pictures stayed in place.
- All ten isolated sync and sign-in tests passed with generated data, a local server and test credentials. The real account and Keychain were left alone.
- A separate process saved 200 generated notes and immediately terminated itself. The recovery test reopened all 200.
- The release app uses a local ad hoc signature. The distribution certificate was left unused.
- Scrollbar tests cover the note list, slash menu, editor, transcript, both axes, overlay tracking and overflow transitions. Permanent scrollbars use a 4 pt thumb and a 10 pt track.
- The unchanged web client passed 1,441 tests and its production build in a temporary export of the checked-in web code.

## Before switching

1. Preserve both data folders and the previous app. Resolve pending edits, linked folders, managed PDFs, preferences and history explicitly. Never overwrite one library with the other.
2. Verify live typing and scrolling, keyboard recording and dispatch, VoiceOver, input methods, light and dark mode, window sizes and multiple displays. Confirm the local signing and Keychain behavior before enabling automatic sync.
3. Back up the databases, linked folders and PDF files. Verify restore with the previous app on isolated data. Get approval before changing the active library.
