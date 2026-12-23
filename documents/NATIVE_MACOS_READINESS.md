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

Ordinary edits reuse unchanged blocks in the text view. The editor rebuilds the layout model when a change affects structure, folding or multiple blocks. Random edit tests compare the result to a fresh layout model, including positions inside lists and tables.

Run from `macos/` with `STASH_SPEED=1 swift test -c release --no-parallel --filter 'typingSpeed|handlesThousandsOfNotes'`. The old benchmark rounded note sizes to whole copies of a sample and produced much larger documents than its labels suggested. The test now checks exact UTF-16 counts and keeps both original samples for comparison.

| Characters | Before, median | After, median | After, 95th percentile |
|---|---|---|---|
| 17,185 | No earlier sample | 3.54 ms | 6.79 ms |
| 149,481 | No earlier sample | 5.25 ms | 7.94 ms |
| 27,232 | 4.63 ms | 2.40 ms | 5.67 ms |
| 217,856 | 7.43 ms | 3.43 ms | 6.61 ms |

Process CPU for the first two rows reached 15.29% and 19.09% in the release suite. Both exceed the proposed 8% and 10% targets. An isolated repeat measured 12.49% and 18.20%, still above target. The edit and text update alone took a median 0.62 ms and 1.07 ms. Check drawing and layout separately in a visible app before drawing conclusions about battery use.

The editor benchmark uses a 1080 by 820 point offscreen window and forces a full visible bitmap redraw for each key. Each latency sample includes 300 edits with a newline every 30 keys. The CPU test types ten characters a second for 5.4 seconds and includes work between keystrokes. This measures the test process. The original targets use a visible 1800 by 1129 point window. Repeat the visible test on the same hardware before signing off on response time or CPU.

A separate release test with 3,000 extra notes measured list layout at 23 ms, switching notes at 25 ms and search at 11 ms. These are single observations. Compare real launch and scrolling with the previous app before switching.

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

- The normal Swift run passed 212 tests. 34 opt-in tests were skipped in that run. The extra runs covered timing, private library copies, crash recovery and selected interface snapshots.
- All ten isolated sync and sign-in tests passed with generated data, a local server and test credentials. The real account and Keychain were left alone.
- A separate process saved 200 generated notes and immediately terminated itself. The recovery test reopened all 200.
- The release app was signed locally without a distribution certificate. It passed signature verification and launched with sample data. The binary includes the custom scroller and the shortcut commands.
- Scrollbar tests cover the note list, slash menu, editor, transcript, both axes, overlay tracking and overflow transitions. Permanent scrollbars use a 4 pt thumb and a 10 pt track.
- The unchanged web client passed 1,441 tests and its production build in a temporary export of the checked-in web code.

## Before switching

1. Preserve both data folders and the previous app. Resolve pending edits, linked folders, managed PDFs, preferences and history explicitly. Never overwrite one library with the other.
2. Verify live typing and scrolling, keyboard recording and dispatch, VoiceOver, input methods, light and dark mode, window sizes and multiple displays. Confirm the local signing and Keychain behavior before enabling automatic sync.
3. Back up the databases, linked folders and PDF files. Verify restore with the previous app on isolated data. Get approval before changing the active library.
