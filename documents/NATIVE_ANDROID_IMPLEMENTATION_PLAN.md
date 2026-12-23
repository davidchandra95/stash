# Native Android app: implementation plan

Status: decisions below approved 23 December 2026. Phase 1 is finished. Phase 2 chose `EditText`; its speed and voice checks on a phone are still open. Phase 3 passed its gate on an emulator. Phase 4 has started without them. Work happens on the `feat/native-android` branch.

Companion to the [native macOS plan](NATIVE_MACOS_IMPLEMENTATION_PLAN.md). That plan kept Android on Tauri and React. This one replaces that decision.

## Goal

Replace the Tauri/React Android app with a native one that has the Stash 2.0 look:

- **Interface:** Kotlin and Jetpack Compose.
- **Editor:** a native text view driven by our own document model. No web view.
- **Storage, search and sync:** the shared Rust crate `stash-core`.
- **Server and note format:** unchanged.

The current Android app stays the daily app until the native one passes the cutover gate. Out of scope: iOS, tablet split panes, Play Store release, linked folders, and new features.

## What exists today

| Area | Finding | Effect on the plan |
|---|---|---|
| Mobile interface | About 8,100 lines of TypeScript in `src/mobile`, plus shared screens, over 4,000 lines of CSS | All replaced. The behavior in [DESIGN.md](../DESIGN.md#android) is the specification for touch. |
| Shared storage | `crates/stash-core` and `crates/stash-ffi` are committed and merged into this branch | Real storage can be connected in Phase 3 |
| Storage interface | `stash-ffi` has one call that takes a name and JSON, and returns JSON. It replaced the UniFFI idea in the macOS plan. | Android needs only a thin JNI layer over the same call |
| Missing calls | `stash-ffi` has no sync, PDF, version, notebook deletion or task mention calls yet | Both native apps need them. Add each once, in `stash-ffi`. |
| Native code we can keep | `stash-platform` already has Kotlin for reminders, snooze, encrypted sync tokens, the PDF picker and TLS setup | Port it. Remove the Tauri wrapper. |
| Document rules | Written in Swift for the Mac: 4,968 lines, with no Apple interface code | Port to Kotlin and check against the same fixtures |
| Task and calendar rules | Written in Swift for the Mac: 1,744 lines | Same. Saved filters and reminders exist only in TypeScript and are ported from there. |
| App data | Library, tokens and settings sit in the private folder of `local.upnote2.prototype` | Decides how cutover works. See [Phase 7](#phase-7-cutover). |
| Performance | Android typing and switching speed have never been measured | Phase 0 has to create the baseline |

## Architecture

```text
crates/stash-core     Store, sync, search (shared, owned by the macOS branch for now)
crates/stash-ffi      The JSON call (shared)
crates/stash-jni      New: JNI entry points, Android token storage, TLS setup
android/
  document            Pure Kotlin: document tree, schema, steps, undo
  model               Pure Kotlin: tasks, repeats, calendar layout, smart input
  storage             Kotlin: opens the library, save queue, conflicts
  editor              Text view, input, tables, images
  app                 Compose: screens, navigation, reminders, settings
fixtures/             Shared JSON test cases (from the macOS branch)
```

This mirrors the four Swift targets, so a rule can be found in the same place in both apps.

### Decisions

1. **Compose for every screen, with one exception to be tested: the editor.** See decision 3.
2. **The document tree is the source of truth, as on the Mac.** The text view shows a projection of it. Folded sections are left out of the projection, so hidden text cannot be deleted by accident.
3. **Choose the editor's text view by testing two candidates in Phase 2:**
   - `EditText` with custom spans, hosted in Compose. Mature with keyboards, and spans can draw backgrounds and list markers. This is the expected winner.
   - Compose `BasicTextField`. Since the August 2026 release it can apply and read inline styles. Newer, and unproven here with large notes.
4. **Tables are separate views placed over space reserved in the text,** with sideways scrolling and one editor per cell. The Mac uses the same idea.
5. **Port the rules to Kotlin and do not share Swift.** Swift has had an official Android SDK since 6.3, but it adds a second runtime and a Java bridge whose readiness we could not confirm. Shared fixtures catch differences at a lower cost.
6. **JNI over the existing JSON call.** No UniFFI, and no extra library in the app. Calls run off the main thread.
7. **Separate app during development:** ID `local.upnote2.native`, its own data, installed beside the current app.
8. **Minimum Android 14 (API 34),** up from API 24. Supporting only recent phones removes most compatibility code. Target API 37.
9. **System behavior comes from Android:** edge to edge, predictive Back, system text size, TalkBack, and dynamic keyboard insets.

## Design

The approved [Stash 2.0 prototype](stash-2/index.html) is a Mac design. It shrinks to phone width, but its top bar, hover actions, right-click menus and side panels do not suit touch. **The [phone prototype](stash-2/phone.html) comes before any interface code.** Approved 23 December 2026.

Keep from Stash 2.0: colored wave covers, notebook badges, the sans-serif type, near-black primary buttons, the "What's on your mind?" field, and quick add that never leaves the current page.

Keep from the current Android app, which was redesigned recently:

- Quick add above the keyboard, with highlighted words and one toolbar
- Popups beside the tapped control, and bottom sheets only for forms
- Date and time sheet with quick picks and time wheels
- Month view with the task list beneath it
- Checkboxes on the right by default, with the setting to move them
- Each tab keeping its own history, and the current Back order
- Holding a row for actions or dragging

Layout for the phone prototype:

| Prototype area | On the phone |
|---|---|
| Six top tabs | Five bottom tabs: Home, Notes, Tasks, Calendar, Habits. Projects sits inside Tasks, as today. |
| Notebook strip and covers | Same strip, two columns of covers, or the compact list |
| Note tabs and side-by-side notes | Dropped. Back and recent notes replace them. |
| Formatting dock | Bar above the keyboard, shown only while writing |
| Right-hand task panel | Full task page |
| Hover actions | Hold for actions, or swipe |
| Settings, sync and reminders in the top bar | Behind one button on Home |

The prototype needs light and dark versions, large system text, and a landscape check.

## Features that change

| Feature | Current Android app | Native app |
|---|---|---|
| Drawings | Can be created and edited | Preview only. Scene data is saved back unchanged. |
| Mermaid | Rendered | Shown as a code block |
| Dictation, spoken tasks, export, version history | Not available | Not required for cutover. Version history is cheap once the storage call exists. |

**Accepted consequence:** the macOS plan says Android only views drawings and still renders Mermaid. The first is wrong today, and neither holds after this work. Once both native apps replace the current ones, **no Stash app can edit a drawing or render a Mermaid diagram.**

## Protecting your notes

- Development never opens the current app's library.
- The native app starts with an empty library. It may sync as its own device only after the Phase 3 round-trip gate and a server backup.
- A copied library must never sync. The macOS plan lists what each copy has to reset.
- The native app does not raise the database version before cutover.
- Unknown nodes, marks and attributes are preserved. A note the editor cannot handle opens read-only with an explanation.
- Real notes stay out of the repository, screenshots and reports.

## Phases

Phases 1 and 2 are independent of each other. Neither needs the shared storage.

### Phase 0: Baseline and phone design

- Measure the current app on a physical phone in a release build: cold start, opening a note, list scrolling, typing at 1,000, 17,000 and 150,000 characters, and memory. An emulator cannot give these numbers.
- Build the phone prototype and agree on it.
- Mark every current Android feature keep, later or drop.

**Gate:** baseline recorded, phone design and feature list approved.

### Phase 1: Project and rules

- Create the Gradle project with the four modules, and an app that starts on an emulator.
- Port the document rules, then the task and calendar rules.
- Read the shared fixtures. Add fixtures for repeats, filters and reminders, generated from the TypeScript code.

**So far:** the project in `android/` has all four modules. `model` has the rules for tasks, projects, habits, the calendar and the library, `document` has the full rules for editing a note, and `app` has the five tabs with empty pages and runs on an Android 15 emulator. `editor` is empty.

`document` gives the same result as the current editor for all 449 recorded notes (4,024 edits), on the Mac and on Android 15. A private run with new seeds covered 86,302 more edits. Three differ, and the two that were also replayed in Swift differ there in the same way:

- Web addresses do not become links while typing (two cases). Neither native app has this yet.
- Deleting a column that holds a nested table can leave the caret in the cell before instead of the cell after (one case).

`model` gives the same result as the current app for every recorded case of smart input, calendar layout, repeats, filters and reminders, on the Mac and on Android 15. Private runs with new seeds covered 222,000 more cases on the Mac, a third of them on Android too, without a difference. The library, task form and habit rules have no recordings. They pass the Mac app's tests, rewritten in Kotlin.

Left for Phase 3, because they depend on how things are stored:

- Reading saved filters from the settings.
- Turning stored schedules and reminder fields into reminders.
- Tasks longer than 24 hours. As on the Mac, a task here has one day, a start and an end, so it lasts 24 hours at most.

**Gate:** Kotlin gives the same result as TypeScript for every fixture.

### Phase 2: Editor test (go or no-go)

Disposable code, run with both text view candidates on a physical phone:

| Question | Pass condition |
|---|---|
| Do keyboards work? | Gboard and Samsung Keyboard: autocorrect, swipe typing, suggestions, emoji, voice, and Japanese or Chinese composition commit once and undo sensibly |
| Do the tree and the text stay in step? | Randomized edits, undo and redo always match |
| Is selection usable? | Handles, magnifier, and copy across headings, lists and quotes |
| Do nested lists work? | Enter, Backspace, indent and paste match the fixtures |
| Are tables usable by touch? | Edit, scroll sideways, add a row, undo, save |
| Does it stay fast? | No dropped-frame bursts while typing in the 17,000-character note, and the 150,000-character note stays usable |
| Does TalkBack work? | Headings, checkboxes and table cells are announced |

**So far (23 December 2026):** both candidates run in `android/editor-test`, a throwaway app with its own ID. Everything below was tested on an Android 15 emulator. The phone has not been tested, so the gate is still open. **`EditText` is ahead and nothing rules it out yet.**

| Question | `EditText` | Compose `BasicTextField` |
|---|---|---|
| Keyboards | Gboard: suggestions, swipe typing, autocorrect, emoji, shortcuts, held Backspace and undo work. Undo after autocorrect brings back the typed word. Japanese and Chinese input was only simulated. | Same for suggestions, swipe typing, autocorrect, held Backspace and undo |
| Tree and text in step | 448 of 449 recorded notes match (4,022 edits, 2,649 through the keyboard connection). The other one types in a table inside a table cell, which this app leaves out. In the last random runs, 8,400 edits in 70 notes had no difference. | 4,000 random edits, no difference in the text. Selection and recordings not checked. |
| Selection | Handles, magnifier, and copy and paste across text, a table and a list | Not tested |
| Nested lists | Match the recordings | Work by hand |
| Tables | Editing cells, new lines, sideways scrolling, adding a row or column, removing a row, and undoing it all work by touch. | The text cannot reserve room for one |
| Speed at 1,000, 17,000 and 150,000 characters (middle frame while typing) | 17, 22 and 35 ms | 17, 20 and 118 ms |
| TalkBack | Headings, checkboxes with their state and table cells are in the accessibility tree. TalkBack itself not tried. | One text field, without headings or checkboxes |

Emulator times only compare the two. They do not say whether a phone drops frames. Compose also shows an empty line after every paragraph, because each styled paragraph keeps its line ending.

What the real editor has to do, found here:

- Let the keyboard change the text first, repeat the edit on the note, then put back only what differs. Ordinary typing puts nothing back, so composing is never interrupted.
- Do not ask the keyboard to restart after a correction. It loses quick key presses and stops a held Backspace.
- Hide style moves from Android's layout and text view (`NoteText`). Otherwise every key measures and draws the rest of the note again: 28 ms instead of 4 ms per key at 17,000 characters.
- Freeze the undo time while a word is composed, so undo takes back whole words.
- Draw highlights ourselves. Android's background color also fills the space between paragraphs.

Testing with TalkBack and with Japanese or Chinese keyboards is dropped from this phase (your decision, 23 December 2026). Neither has been tried, so problems there could show up later.

Still to do: speed and voice on a phone. The connected phone was a Pixel, so Samsung Keyboard needs another device or has to leave the gate.

**Gate:** one candidate passes every row, except the checks dropped above. If neither does, stop and choose between splitting long notes into several text views and keeping the current web editor inside the native app. The second is the safe fallback, but it breaks the "no web view" rule, so it is your decision.

### Phase 3: Shared storage and saving

- Add `stash-jni`. Build it for ARM64, plus x86-64 for emulators.
- Port token encryption and TLS setup from `stash-platform`, keeping the same key names and file format.
- Port the save queue: failed saves keep their operation ID and block later ones. Mobile saves are scheduled at once, and flushed on navigation and when the app is paused.
- Show save errors and revision conflicts.

**Gate:** every note in a private library copy loads and saves with the same JSON when unedited, apart from key order. Killing the app during a save loses no acknowledged edit.

**Result (23 December 2026): gate passed on an Android 15 emulator and on the Mac. Nothing was tried on a phone.** The Kotlin tests run the real Rust storage on the Mac through the same JNI layer.

| Check | Result |
|---|---|
| Private library copy (`android/test-library-copy.sh`, on the Mac) | All 117 notes opened, none written. Words, checklists and tags match in all of them, except 2 texts with note or task links. 2 projects, 9 tasks and 2 habits unchanged. The 8 notes in linked folders are left alone. |
| Killed while saving | 12 times on the Mac, and 8 times on the emulator per run (`android/test-device.sh`). No confirmed save was lost. |
| Failed saves and conflicts | A refused save shows "Not saved" and works after "Try again". "Keep mine" and "Keep both" were used in the app; "Keep the other" is only covered by the tests. |
| Tokens | Encrypted, only read back for their own device. Same names and format as the current app, but a token written by that app was not tried. |
| Secure connections | 3 good certificates accepted; expired, self-signed and wrong-host ones refused. |
| Smaller release build | Opens the library and resolves a conflict. Building it offline needs `-x :app:produceReleaseComposeMapping -x :app:mergeReleaseComposeMapping` until `compose-group-mapping` 2.4.0 has been downloaded. |

Good to know:

- An unedited note is never written. Once a note is edited, 94 of the 117 also get attributes with default values that newer versions of the format added (such as `numbered` on headings).
- Android refused every tested server with a Let's Encrypt certificate, because it may not fetch their list of withdrawn certificates over plain HTTP. `network_security.xml` allows that for `lencr.org` only. Other authorities that offer the list only over HTTP would need the same. The current app also turns plain HTTP off in release builds, so it may have the same problem; that was not checked.

Left for Phase 4: saving when leaving a note (there is no note page yet; saving on pause is in place but was not tested with typing), and sync itself. If saving the copy fails after "Keep both", the choice is shown again after the retry, and choosing "Keep both" again makes a second copy.

### Phase 4: Usable notes app

- Home, Notes, notebooks, search, note page, trash, Quick Access and status.
- Editor basics: headings, marks, links (also while typing an address), mixed lists, checkboxes, quotes, code and images.
- Appearance settings, sync sign-in, manual and automatic sync, conflict copies.

**Gate:** you can use it daily for ordinary notes, as a separate sync device.

**So far (23 December 2026):** started without the phone test (your decision). Speed and voice on a phone are still untested, so a problem there could still change the editor. Everything below was tried on the Android 15 emulator with made-up notes.

Done:

- Home, Notes (covers or list, sorting, filters by pin, open to-dos, status and tag), notebooks inside notebooks, search, Quick Access, status, Trash with Undo and Restore.
- The note page: title, text, tables, checkboxes, and a bar for headings, lists, quotes, bold, italic, underline, strikethrough, highlight, undo and redo. The editor now lives in `android/editor`; `editor-test` uses the same code.
- Typing is saved at once, and again when leaving the note or the app. Text typed right before the app was killed was still there. Reading a note never saves it. An empty new note is not kept.
- A conflict in an open note keeps both versions and then shows the other one.
- Light and dark, turning the phone, and the smaller release build.
- Not tried yet: large system text, tablets, and the tag filter in the app.
- After the move the editor still matches 448 of 449 recorded notes, and 6,000 random edits in 40 notes had no difference.

Left:

- Sync: sign-in, manual and automatic. `stash-ffi` already has the calls; the Android side and its screens are missing.
- Images (shown as a name for now), adding and opening links, a table menu, find in a note, duplicate, copy link and permanent deletion.
- Appearance settings. The app follows the system for now.
- Animations between pages. After Android ends the app in the background, it opens on Home instead of the last note.

### Phase 5: Tasks, projects, calendar and habits

- Quick add with smart input, task page, date and time sheet, lists, board, timeline and filters.
- Calendar views with touch create, move and resize.
- Habits and activity.
- Reminders, snooze and restoring them after a restart, ported from `Reminders.kt`.

**Gate:** both apps read and write the same records. Reminders fire with the app closed and after a reboot.

### Phase 6: Complete the editor

- Table editing, collapsible sections, heading folds and numbers.
- Note and task references, slash menu, and paste from other apps.
- PDF reading with companion notes. Jetpack's PDF viewer was still in beta in August 2026, so choose between it and the platform renderer here.

**Gate:** no ordinary note opens read-only, and every **keep** feature works.

### Phase 7: Cutover

Android keeps each app's files private, so `local.upnote2.native` cannot read the current app's library. The native app has to be installed **as an update** to it:

- Build with the ID `local.upnote2.prototype`, a version code above 1000, and the **same signing key**. Today that is this Mac's debug key. Back it up now: without it, the only route is uninstalling, which deletes the local library.
- Open the library where it already is, with the database version unchanged. The saved sync token stays readable because the package, key name and file format match.
- Rehearse on an emulator: install the current app, add made-up notes, then update it.
- Before the real switch, sync, and copy the library off the phone.
- Keep the last Tauri build for rollback.

**Gate:** update and rollback both rehearsed without losing a note, accessibility reviewed, and you approve.

After a stable period, remove the mobile code from `src` and `src-tauri`. Coordinate this with the Mac cutover, since both old apps share the code.

## Working alongside the macOS branch

- On 23 December 2026 `feat/native-android` was moved forward to `a2253b8` on `feat/native-macos`. It has the shared crates, the Swift code to port, the fixtures, and the sync sign-in from `main`.
- Only one branch at a time changes `crates/stash-core` and `crates/stash-ffi`. For now that is the macOS branch.
- A change to the note format must reach the Mac and Android together.

## Main risks

| Risk | Response |
|---|---|
| Android keyboards behave differently from each other | Tested first, on a real phone, with two keyboards |
| Three versions of the same rules drift apart | Shared fixtures. TypeScript goes away after both cutovers. |
| Two branches change the shared Rust code | One owner at a time |
| The signing key is lost | Back it up before Phase 7, preferably now |
| Android's developer verification blocks installs | Enforcement started in September 2026 in four countries, including Indonesia. Google says installing by ADB needs no verification, but recheck before cutover. |
| Work on two native apps stalls both | Phases 0 to 2 are independent. Later phases reuse decisions already proven on the Mac. |

## Decisions made

Approved 23 December 2026:

1. **Phone tabs:** Home, Notes, Tasks, Calendar and Habits, with Projects inside Tasks.
2. **Drawings and Mermaid:** no app edits or renders them after both cutovers.
3. **Minimum version:** Android 14.
4. **Feature freeze:** only fixes in the current Android app from Phase 3 on.

## First tasks

1. Finish the editor test on a physical phone, and measure the current app there.

## Sources

Checked 23 December 2026:

- [Compose rich text styling, August 2026](https://developer.android.com/blog/posts/what-s-new-in-the-jetpack-compose-august-26-release) and [Compose Foundation releases](https://developer.android.com/jetpack/androidx/releases/compose-foundation)
- [Jetpack PDF releases](https://developer.android.com/jetpack/androidx/releases/pdf)
- [Swift 6.3 and its Android SDK](https://swift.org/blog/swift-6.3-released/)
- [Android Gradle plugin 9.6](https://developer.android.com/build/releases/agp-9-6-0-release-notes)
- [Android developer verification FAQ](https://developer.android.com/developer-verification/guides/faq)
