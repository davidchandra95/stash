# Native macOS app: implementation plan

Status: approach approved 23 December 2026. Nothing here is implemented. Work happens on the `feat/native-macos` branch.

## Goal

Replace the macOS Tauri/React app with a native one, to improve performance and feel:

- **Interface:** SwiftUI and AppKit.
- **Editor:** TextKit 2 on `NSTextView`.
- **Storage, search and sync:** the existing Rust code, moved into a shared crate.
- **Android:** stays on Tauri, React and TipTap, using the same Rust crate.

The Tauri Mac app stays the daily app until the native app passes the cutover gate. Out of scope: iOS, Windows, live collaboration, new features, and any change to the note format or sync protocol.

## What the code looks like today

| Area | Finding | Effect on the plan |
|---|---|---|
| Rust storage | Inside `src-tauri/src/storage`, only [bridge.rs](../src-tauri/src/storage/bridge.rs) uses Tauri. Outside storage, the core needs `credentials.rs`, whose trait is portable but whose Android version uses Tauri. | Extraction is mostly moving files. |
| Library access | `Store::open` takes an exclusive `library.lock`. | Both apps cannot open one library at once. |
| Schema | `user_version` 23. Newer versions are refused. | The native app must not raise it before cutover. |
| Save contract | `SaveNote` carries content, plain text, tags, expected revision and operation ID. The client derives the text and tags. | Swift must derive them identically, or search, tags and sync drift. |
| Autosave | [saveQueue.ts](../src/storage/saveQueue.ts): 750 ms idle, 2 s maximum, a failed job is retried with the same operation ID. | Port these rules exactly. |
| Document | Ordinary notes have 22 node types and 11 marks. Linked Markdown notes use a second schema with 18 node types and 6 marks. | This is the main compatibility contract. |
| Markdown | The web editor uses [markdown.ts](../src/editor/markdown.ts). The native app reads blocks in [Rust](../crates/stash-core/src/linked_markdown.rs) and keeps original source in [Swift](../macos/Sources/StashStorage/MarkdownSource.swift). | The shared file service manages writes and conflicts. |
| Projects | About 15,200 non-test lines, larger than the editor's 9,400. | The editor is the riskiest part. Projects is the largest. |

The native prototype supports only headings, paragraphs, bullets, breaks, rules and a few marks. It has no JSON export, saving, tables or images, so its speed does not prove that a complete native editor is as fast.

## Architecture

```text
crates/stash-core     Store, sync, search, linked files, PDF records, shared rules
crates/stash-ffi      Small C interface for Swift, exchanging JSON
src-tauri             Android app, and the current Mac app until cutover
macos/
  StashDocument       Pure Swift: document tree, schema, transactions, undo
  StashEditor         AppKit: TextKit 2 projection, input, commands
  StashModel          Pure Swift: what the app shows, lists, dates, smart input
  StashStorage        Loads and saves the model through stash-ffi
  Stash               App: windows, lists, settings, projects
fixtures/             Shared JSON test cases for TypeScript, Rust and Swift
```

### Decisions

1. **The document tree is the source of truth, not the text storage.** An attributed string cannot represent merged cells or nested sections reliably. Edits become transactions on the tree, and changed blocks are projected into TextKit. Undo stores inverse transactions.
2. **Keep the stored JSON format.** Unknown nodes, marks and attributes are preserved. A note with content the editor cannot edit opens read-only with an explanation.
3. **Use `NSTextView` with TextKit 2.** It provides input methods, spellcheck, dictation, accessibility and the system caret. Fail tests if it falls back to TextKit 1.
4. **Lists, quotes, headings and sections stay in one text flow**, drawn with custom layout fragments. Folding hides paragraphs from layout and never removes them from the document.
5. **Tables are embedded views with an editor per cell.** Selection crossing a table selects the whole table. This differs from today's behavior and needs your approval in Phase 2.
6. **AppKit for the hot paths:** window, sidebar, note list, tabs, editor and calendar grid. SwiftUI for settings, dialogs, inspectors and simple pages.
7. **A small C interface between Rust and Swift, exchanging JSON.** Calls run off the main thread. This was the fallback for UniFFI. Every record already has one tested JSON form, the one React uses. UniFFI would add a second set of record types to keep in step, and about 25 packages to the lock file that Android shares.
8. **Put ported business rules in Rust where practical** (repeats, schedules, filters, smart input), checked against the TypeScript behavior with shared fixtures. Android can adopt them later.
9. **No web views. Features that depend on web-only libraries are dropped**, starting with Excalidraw editing and Mermaid rendering. Their content is never deleted; see [Dropped features](#dropped-features).
10. **Use PDFKit instead of pdf.js.** Saved reading positions need a compatibility check.

## Dropped features

| Feature | In the native app | Existing content |
|---|---|---|
| Excalidraw drawings | No creating or editing. The stored preview image is shown, and the block can be moved, copied or deleted. | Scene data is saved back unchanged. A missing preview shows a placeholder. |
| Mermaid diagrams | Shown as a normal code block, with no rendered diagram. | The source stays editable and still renders on Android. |

Android only views drawings, so after cutover nothing can edit them. Export any drawing you still need to change before then. Add other web-only features to this table when Phase 0 or later work finds them.

## Protecting your notes

These rules apply from the first build:

- Development uses the ID `local.upnote2.native` and its own data folder. It never opens the live library.
- Use the SQLite backup API on a read-only connection for a consistent snapshot, including changes in the write-ahead log.
- **A copied library must never sync.** It contains the original device ID, so signing in again would replace the live app's token. Each copy resets all `sync_state` fields, gets a new device ID, and empties the other sync tables (dirty, versions, outbox and inbox). Sync stays disabled in that build.
- For later daily testing, the native app starts with a **fresh** library and signs in to sync as a separate device. This is allowed only after the Phase 3 round-trip gate and a server backup.
- Real notes used in tests stay outside the repository. Reports contain only counts and hashes.

## Phases

Each phase ends at a gate. Phases 1 and 2 do not depend on each other and can run in parallel.

### Phase 0: Baseline

- Finish and commit the current sync sign-in work. It changes `bridge.rs` and `sync.rs`, which Phase 1 moves.
- Rerun the [native editor benchmark](MACOS_EDITOR_BENCHMARK_2026-11-03.md) on current code. The last run predates the 8-9 November typing fixes.
- Also record launch time, note switching, list scrolling, idle memory and CPU, so improvements outside the editor can be measured.
- Count the node types, marks and nesting patterns in a copy of the real library to set priorities.
- Mark every current Mac feature as **keep**, **later** or **drop**. Dropping unused features is the cheapest way to shrink the project.

**Gate:** baseline recorded, feature list approved, and the remaining gap still worth the work.

### Phase 1: Shared Rust core

- Add a Cargo workspace and move storage and its tests into `stash-core` without changing behavior. The workspace root stays `src-tauri/Cargo.toml`, so the lock file, the target folder and the documented commands stay where they are.
- Split `Service` from the Tauri commands. Every `Service` call blocks. The host picks the thread and announces the change itself, so no listener or task-runner trait was needed.
- Keep `credentials.rs`'s trait in the core. The Android implementation stays in `src-tauri`.
- Add `stash-ffi` and build it as an XCFramework.
- Write a small Swift command-line test that opens a scratch library, loads, saves, triggers a revision conflict and searches.

**Gate:** all existing Rust and frontend tests pass, the Tauri Mac and Android builds still work, and the Swift test passes.

**Result, 23 December 2026:** the Rust and frontend tests, the Tauri Mac build and the Swift tests pass. Android was only compiled with `cargo check`, not built or started. The native app loads and saves notes, notebooks, projects, tasks, habits and check-ins in its own library.

Run `macos/test-library-copy.sh` to check private snapshots of the previous and native libraries. The rehearsal covers cached linked Markdown, managed PDFs and a database restore. See [native Mac readiness](NATIVE_MACOS_READINESS.md) for findings and remaining checks.

### Phase 2: Risk spike (go or no-go)

Build disposable code that answers the hardest questions first:

| Question | Pass condition |
|---|---|
| Can the tree and TextKit stay in step? | Randomized edits, undo and redo always leave both matching |
| Do input methods work? | Japanese or Chinese composition, accents, emoji, dictation and autocorrect each commit correctly and undo sensibly |
| Do nested mixed lists work? | Enter, Tab, Backspace and paste match the shared fixtures |
| Does folding work? | Hidden text cannot be deleted or copied without being revealed or clearly included |
| Are tables usable? | A table with merged cells, a list and an image can be edited, resized, undone and saved |
| Does scrolling stay stable? | The 149,481-character note has no jumps or blank areas |
| Is it still fast? | Meets the performance targets below with model updates and saving on |

**Gate:** every row passes. If tables or scrolling fail, stop and choose between a simpler table design, a custom TextKit 2 view, and staying on TipTap. Do not continue on the assumption that it can be fixed later.

### Phase 3: Document model and core editor

- `StashDocument`: typed nodes, schema checks, transactions, position mapping, undo, and plain-text, tag and task derivation.
- Generate fixtures from the current TipTap schema and commands: input document, selection, command, expected document.
- Editor basics: paragraphs, headings, all marks, links, mixed lists, checkboxes, quotes, code blocks, rules and images.
- Typing behavior: Markdown shortcuts, hashtags, smart punctuation, and copy and paste as rich text, Markdown and plain text.
- Find in note, outline, and the spacing, font and theme settings. Done, with replace; find also looks in tables and closed sections.
- Unsupported nodes appear as protected placeholders.

**Gate:** every note in the library copy loads and saves with identical JSON when unedited, apart from key order. Derived text, tags and task flags match TypeScript. Every TipTap fixture passes or has an approved difference.

### Phase 4: Usable notes app

- Window with the top bar of the approved prototype (`documents/stash-2/index.html`, no sidebar): Home, Notes with the notebook strip, note tabs and list, Tasks, quick add, search, menus and shortcuts. Built on made-up content; lists are SwiftUI and need measuring against a real library.
- Permanent delete is not built: `tag_body_migrations` refers to notes without a cascade and the shared sync code does not clear it, so a deletion synced to the current apps would probably fail there and block their sync. Fix and release that first.
- Create, rename, move, pin, Quick Access, trash, restore, search and command palette.
- Port the save queue, revision conflicts, visible save errors, save-before-quit, crash recovery and window restoration.
- Appearance settings, reading the existing preferences format. Done, with writing, defaults, notifications and calendar. Only what the native app has is shown; everything else in the stored settings is left as it was.
- Sync sign-in, manual sync, status and conflict copies. Done, also syncing by itself every 5 minutes. Tested only against a local server (`macos/test-sync.sh`).

**Gate:** forced quits, full-disk errors, revision conflicts and offline sync lose no acknowledged edit. You can then use the app daily for ordinary notes as a separate sync device.

### Phase 5: Complete the editor

- Tables: merge, split, resize, headers, colors, cell navigation and TSV paste.
- Collapsible sections, heading folds and heading numbers.
- Note and task references, slash menu, block handles and drag, and floating toolbar.
- Image resizing and code highlighting.
- Read-only drawing blocks, using the preview image already stored in the note.
- Version history, backlinks, export and separate note windows. Done; two notes can be open side by side, and a note can move to its own window and back. Notes link with `[[`. Export writes Markdown or HTML for one note, and Markdown folders for a notebook or everything.

**Gate:** no ordinary note in the library opens read-only, and the editor sections of [DESIGN.md](../DESIGN.md) pass review.

### Phase 6: Projects, calendar and habits

See the [native planning review](NATIVE_PLANNING_REVIEW.md) for current coverage and remaining differences.

- Move repeat, schedule, filter, reminder and smart-input rules into Rust with shared fixtures.
- Task lists, details, checklists, board, timeline and filters.
- Week calendar with drag, resize, all-day items, time zones and daylight-saving cases.
- Habits, activity, reminders and the menu bar companion. Reminders are done in Swift ([TASK_REMINDERS.md](TASK_REMINDERS.md)), and the menu bar icon opens a panel with today's tasks, habits and latest notes.

**Gate:** shared rule fixtures match TypeScript, and both apps read and write the same task records.

### Phase 7: Linked folders, PDF and dictation

- Linked Markdown folders open in the main window. The reader retains the byte order mark, original block text and line endings. Unrecognized syntax and frontmatter appear as editable source blocks. Only edited blocks go through the Markdown writer. Unsupported rich formatting can be undone or saved in a separate Stash note.
- Link a directory from Notes. Stash refreshes at startup and on request. The folder menu creates subfolders, reveals or relocates the directory, and converts the whole root to regular notes after confirmation. The shared service handles file names, moves, Trash, local images, reference updates and conflicts. Keep Both saves an independent note before reloading the file. Linked files stay outside Stash sync.
- Coverage includes temporary folders, mixed source formatting, external edits and recovery after restart, pasted images in existing files, relative links, conversion and a hidden native window. New files can contain inline image data on their first save. There is no continuous file watcher.
- PDF viewing, reading positions and companion notes are implemented with PDFKit and the shared Rust service. See [the native reader](PDF_VIEWER.md#native-macos-reader).
- Offline dictation and AI task parsing, reusing the existing Rust code where possible.

**Gate:** opening and closing linked files leaves them byte-identical. Editing one block leaves other source blocks unchanged.

### Phase 8: Cutover

[Priority 7 results and open checks](NATIVE_MACOS_READINESS.md) cover the keyboard, editor speed and migration rehearsal. The two libraries have different content. Keep them separate until the differences are resolved.

- Accessibility, keyboard, light and dark mode, window size and multi-display review.
- Developer signing and Keychain access. The new app may prompt for, or be unable to read, the old app's sync token, so support signing in again.
- Back up the library, then open it in place with schema 23 unchanged. Rehearse on a copy first.
- Keep the last Tauri Mac build. Rollback stays possible until the native app first raises the schema version.
- After a stable period, remove Mac-only code from `src` and `src-tauri`. Android keeps its shared React code.

**Gate:** every **keep** feature works, performance targets pass, rollback was rehearsed, and you approve the switch.

## Performance targets

These are proposed. Confirm them after Phase 0. The reference figures come from the 5 November benchmark, measured at 1800 x 1129 points and 10 keys per second.

| Measure | Target | Reference |
|---|---|---|
| Typing response, 17,185 characters | Median at most 17 ms | Prototype 11 ms, Stash 29 ms |
| Typing response, 149,481 characters | Median at most 20 ms | Prototype 14 ms, Stash 38 ms |
| Typing CPU, 17,185 characters | At most 8% | Prototype about 5%, Stash about 14% |
| Typing CPU, 149,481 characters | At most 10% | Prototype about 7%, Stash about 30% |
| Launch, note switch, list scroll | At least as good as Tauri, with a target set in Phase 0 | Not measured |

Secondary views such as counts, outline and note rows update after typing pauses, as they do today.

## Testing

- **Shared fixtures:** the TypeScript implementation generates the expected results, and Rust and Swift must match them.
- **Randomized tests:** generate valid documents and edit sequences, then check the schema, undo and the TextKit projection after each step.
- **Round-trip test:** run every note in a private library copy after each document change.
- **Failure tests:** kill the app during saves, migrations, file operations and sync.
- **UI tests:** XCUITest for main workflows, and manual checks for input methods, VoiceOver and feel.
- **Benchmark:** extend the existing harness and run it at every gate, not only at the end.

## Main risks

| Risk | Response |
|---|---|
| Notes are silently damaged | Round-trip gate, preserved unknown content, isolated libraries |
| Tables or nested blocks do not suit TextKit | Tested in Phase 2, before the app is built |
| Two editors drift apart | Shared fixtures. Any format change must land on Mac and Android together |
| Feature parity never ends | Phase 0 keep/later/drop list. Freeze new features in the Tauri Mac app |
| AI-written code looks right but fails in use | Small changes, one gate at a time, and daily use from Phase 4 |

Existing editor problems should not be copied into fixtures as correct behavior. The [December review](../docs/editor-behavior-review-2026-12-08.md) reports hidden text being deleted or copied with folded sections. Check those against current code and decide the intended behavior first.

## Decisions needed

1. **Minimum macOS version.** The package now requires macOS 27: the editor places tables over the text with a layout callback that AppKit only supports from that version. Supporting macOS 26 would need a second way to do it.
2. **Table selection.** Accept whole-table selection when a selection crosses a table? Recommended: yes.
3. **Feature list.** Excalidraw editing and Mermaid rendering are dropped. Which other Mac features can be dropped or delayed?
4. **Feature freeze.** Stop adding features to the Tauri Mac app, except fixes? Recommended: yes, from Phase 3.

## First tasks

1. Commit the current sync work.
2. Rerun the benchmark and record the baseline.
3. Produce the library's node and mark counts from a safe copy.
4. Fill in the keep/later/drop list.
5. Start the Rust extraction and the editor spike as separate branches.
