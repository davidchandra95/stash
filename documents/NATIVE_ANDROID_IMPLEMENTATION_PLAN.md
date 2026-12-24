# Native Android app: implementation plan

**Status on 24 December 2026.** The native Android preview was merged into `main` at `b2bd874`. The [API key connection](#api-key-sync---24-december-2026) follows the updated shared server and storage code. Phase 1 is complete. Phase 2 selected `EditText`. Phase 3 passed its emulator checks, and the Phase 4 and 5 screens and reminder delivery have been tested there. [Direct task assignment to notebooks](#tasks-in-notebooks---24-december-2026) is available in the Android preview.

Phase 6 includes tables, sections, heading folds, numbering, references, slash commands, formatted paste and PDF reading. The first review against the phone prototype, the [second UI pass](#phone-ui-migration---24-december-2026), [six interaction fixes](#phone-interactions---24-december-2026) and [keyboard and bottom tab checks](#keyboard-and-bottom-tabs---24-december-2026) are complete on the Android 15 emulator. The [TalkBack navigation and Android 14 PDF checks](#talkback-and-android-14-pdfs---24-december-2026) passed on isolated emulators. The editor still needs speed, keyboard and voice checks on a physical phone.

Companion to the [native macOS plan](NATIVE_MACOS_IMPLEMENTATION_PLAN.md). That plan kept Android on Tauri and React. This one replaces that decision.

## Goal

Replace the Tauri/React Android app with a native one that has the Stash 2.0 look:

- **Interface:** Kotlin and Jetpack Compose.
- **Editor:** a native text view driven by our own document model. No web view.
- **Storage, search and sync:** the shared Rust crate `stash-core`.
- **Notes** keep their existing format. The server accepts the optional task notebook field and checks that a task has at most one destination.

The current Android app stays the daily app until the native one passes the cutover gate. Out of scope: iOS, tablet split panes, Play Store release, linked folders, and new features.

## What exists today

| Area | Finding | Effect on the plan |
|---|---|---|
| Mobile interface | About 8,100 lines of TypeScript in `src/mobile`, plus shared screens, over 4,000 lines of CSS | All replaced. The behavior in [DESIGN.md](../DESIGN.md#android) is the specification for touch. |
| Shared storage | `crates/stash-core` and `crates/stash-ffi` are committed and merged into this branch | Real storage can be connected in Phase 3 |
| Storage interface | `stash-ffi` has one call that takes a name and JSON, and returns JSON. It replaced the UniFFI idea in the macOS plan. | Android needs only a thin JNI layer over the same call |
| Shared calls | `stash-ffi` provides task mentions, backlinks, PDF listing, import, reading position and companion notes. | Android uses the same Rust library and record formats as the other apps. |
| Native code we can keep | `stash-platform` already has Kotlin for reminders, snooze, encrypted sync tokens, the PDF picker and TLS setup | Port it. Remove the Tauri wrapper. |
| Document rules | Written in Swift for the Mac: 4,968 lines, with no Apple interface code | Port to Kotlin and check against the same fixtures |
| Task and calendar rules | Written in Swift for the Mac: 1,744 lines | Same. Saved filters and reminders exist only in TypeScript and are ported from there. |
| App data | Library, tokens and settings sit in the private folder of `local.upnote2.prototype` | Decides how cutover works. See [Phase 7](#phase-7-cutover). |
| Performance | Android typing and switching speed have never been measured | Phase 0 has to create the baseline |

## Architecture

```text
crates/stash-core     Store, sync, search (shared, owned by the macOS branch for now)
crates/stash-ffi      The JSON call (shared)
crates/stash-jni      New: JNI entry points, Android API key storage, TLS setup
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

- Web addresses did not become links while typing (two cases). Android added this in Phase 4.
- Deleting a column that holds a nested table can leave the caret in the cell before instead of the cell after (one case).

`model` gives the same result as the current app for every recorded case of smart input, calendar layout, repeats, filters and reminders, on the Mac and on Android 15. Private runs with new seeds covered 222,000 more cases on the Mac, a third of them on Android too, without a difference. The library, task form and habit rules have no recordings. They pass the Mac app's tests, rewritten in Kotlin.

Storage follow-up

- Phase 5 now reads reminder times and offsets from stored schedules and deadlines.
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
| Tree and text in step | Phase 2 matched 448 of 449 notes. Phase 6 added editing inside an existing nested table and matched all 449 (4,024 edits, 2,650 through the keyboard connection). In the last random runs, 8,400 edits in 70 notes had no difference. | 4,000 random edits, no difference in the text. Selection and recordings not checked. |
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

Testing with TalkBack and with Japanese or Chinese keyboards is dropped from this phase (your decision, 23 December 2026). Neither was tried in Phase 2. Phase 6 later checked TalkBack navigation in selected flows.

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
- Sync now and automatic sync every 5 minutes while the app is open. The API key form below replaces the original password and device token choices. It waits until nothing was changed for 30 seconds. The merge rules are those of the macOS app.
- `android/test-sync.sh` syncs made-up libraries through a local server that it starts and removes (8 tests in this phase, 11 after the API key update). They cover typing during a sync, both sides changing a note, an unreachable server, a revoked token, duplication and permanent deletion across devices. They fail when the merge is taken out.
- The first checks on that local server covered the former password login, manual and automatic sync, a synced change and a deletion of the open note, two versions of a note, and an unreachable server.
- At this stage, real server sync, large system text across the rest of the app, tablets and the tag filter in the app had not been checked.
- After the move, 6,000 random edits in 40 notes had no difference. The latest local run passed all 25 document tests, including 8 link tests. It matched all 449 original notes (4,024 edits) and 8 more notes with automatic links (260 edits). The automatic link replay skips notes with tags in the text.
- Links: typing an address, using `[[` to link to a note, editing a link, following a note link and going Back were checked on the emulator. Removing a link was covered by a document test.
- Pictures (Android 15, debug build, 23 December 2026): the test note `Links` contained a gradient and a red circle from the photo picker. Dragging the bottom-right handle shrank the circle without changing its shape. The top-right X removed only the circle. Undo restored it at the smaller size. Both pictures and their sizes survived leaving and reopening the note and restarting the app.
- Fixed gray pictures on first open after a cold start. Android kept drawing the placeholder when the editor set the same image span at the same position. Removing and reattaching the span when the pixels arrive refreshes the drawing without changing the note. On Android 15, force-stopping the debug app, launching it and opening `Links` from Home showed both pictures at their saved sizes on 3 of 3 runs. We checked the colors after 1, 2 and 5 seconds respectively, without touching the note.
- Regression check in `android/editor-test`: install the debug test app, then run `adb -s <serial> shell am start -S -n local.upnote2.editortest/local.stash.editortest.MainActivity --es mode picture`. Look for `DONE picture: passed` under `EditorTest` in logcat. This checks a pixel from the actual window after opening a note with one magenta square. It found gray before the fix and magenta afterward.
- Tables (23 December 2026): following the Stash 2.0 phone prototype, tap **+** above the keyboard, then **Table**. A new table has two columns and three rows with a blank header row. Picture and Link to a note are also under **+**. Inside a cell, **Edit table** appears beside **+** instead of offering a nested table.
- Checked on Android 15 in light and dark mode with made-up notes. **Row below** moved the caret into the first new cell. **Column after**, **Remove row**, **Remove column** and **Remove table** worked, and Undo restored the table and its text. The menu hid the removal actions for the last row and column. Opening it kept the keyboard visible. A tap just inside a cell border now selects that cell. After a force-stop and restart, the added row, column and their text were still there.
- Two document tests in `TableMenuTest` cover the new row's caret, Undo and the last row and column. The replay tests also checked 852 table edits across 150 notes. These menu checks still need a physical phone.
- **Find in note** (23 December 2026): open a note and choose **… → Find**. As in the Stash 2.0 phone prototype, Find searches the body, including table cells, and skips the title. It ignores case, highlights all matches and shows the current count or **None**. The current match also has an underline. Tap the right arrow or the keyboard’s Search key for the next match. The last match wraps to the first. **X** clears the highlights and closes Find. Android Back hides the keyboard first, then closes Find.
- Checked on the Android 15 emulator in light and dark mode. Searching for `garden` in a made-up note found five matches in reading order, including two in a wide table and one far below it. The same word in the title did not count. Checked sideways and vertical scrolling, wraparound, overlapping matches (`ana` in `Banana`), no results, clearing and closing. Editing with Find open updated the results without jumping to the top. Rotating to landscape kept the fifth match visible above the keyboard by hiding the top bar when space was short.
- Three app tests in `FindTest` cover literal searches, overlapping matches, emoji offsets, words across text styles, boundaries at pictures and paragraphs, table order and link labels. A link to a note or task counts as one result when its label matches. Physical phone testing remains open.
- **Duplicate** and **Copy link** (23 December 2026): use the open note’s menu or hold its cover or row. Duplicate keeps the original open and adds an unpinned note with “ copy” after its title. It keeps the current text, notebook memberships, status, tags and Quick Access. Drawings get new IDs. Copy link uses the existing `upnote2://note/` format shared with web and macOS. A blank new note needs content first because the app discards it on exit.
- **Delete permanently** is only in Trash, beside Restore. Following the phone prototype, Undo returns the note to Trash. The app hides the note for six seconds before deleting it and its versions. Stopping the app during that window leaves it in Trash. The delete checks that the saved revision still matches and that the note is still trashed, unlinked and free of conflicts.
- Checked with made-up notes on Android 15 in light and dark mode. Duplicated a pinned note from the editor and from a long press after restart. The copy was unpinned. Pasted the original’s link into its copy, followed it and went Back. Checked Undo, force-stop during Undo, and force-stop after the deadline. After the deadline the copy stayed gone and the original still opened with its text. All eight local sync tests passed, including creating a copy on a second device and deleting it without losing the original on either device.
- Storage follow-up: the shared Rust API can receive a synced deletion but has no local command for deleting a note. Android currently runs one SQLite transaction in `stash-jni` under the library lock, using the existing search and sync triggers. Move this into the shared storage API with the macOS owner when both clients can use it.
- **Appearance** (23 December 2026) is under **Home → Settings → Appearance**. Auto follows Android. Light and Dark override it. The five accent colors from the Stash 2.0 phone prototype apply to the app and note links. The **Animations** switch controls motion between pages, in menus, and on switches. Turning off animations on the phone also stops them. All six choices stay on this device.
- **Checkbox side**, **List spacing** and **Counts** now apply to the task lists in Phase 5. The temporary preview has been removed. They leave note checklists and note rows alone. Writing settings, including note font and text size, are separate.
- Checked all six controls on Android 15, including a force-stop and restart, Auto when the phone changed theme, both manual overrides, large text up to 200%, a narrow screen and landscape. The same note link appeared teal in dark mode and coral in light mode after changing the accent. Checked menus with motion off in the app and in Android, and opened Sync through Settings. Four tests in `AppearanceTest` cover defaults, mode overrides, the five accents and reading saved or unknown values. Both debug and release builds passed, along with 73 app, document and model tests. Physical phone checks remain open.
- **Page transitions** (24 December 2026) fade in over 220 ms in both directions. Tab indicators slide and resize over 200 ms, and the selected view fades in with a 4 dp rise over 300 ms. A visible note cover and title still move between the list and editor over 280 ms. There is one live editor. Typing, updating a list and reopening the app do not replay the transition. The app’s Animations switch and Android’s reduced motion setting both turn off motion.
- **Reopen the last note** on startup before showing Home. The phone remembers the note IDs, the starting tab, list or notebook, whether Search was open, and up to 64 reading positions along the path through note links. It records the scroll position when the app pauses and loads the latest saved note from the library. Back follows the same path. Missing notes, Trash and notes in unsupported linked folders are skipped. Closing the note or leaving an untouched blank draft returns to Home on a fresh launch.
- Checked on the Android 15 emulator in light and dark, portrait and landscape. With the app in the background, `am kill` ended the process. The next launch showed the same note, with entry 18 still at the top of a 47-entry note. Back returned to the linked source note, Quick Access and search results in separate checks. Also checked a saved new note after a force-stop, a closed note, a blank draft, moving to Trash, and both ways of turning off motion. An abrupt force-stop can skip the last scroll update.
- Five tests in `NavigationTest` cover the saved path, unavailable notes and notebooks, malformed preferences, page direction and repeated renders. Debug and release builds passed, as did 78 app, document and model tests. Test scrolling and animation smoothness on a physical phone before closing the Phase 4 gate.

Before the first sync with the real server: back up the server, and merge `100a96b` from `feat/native-macos`, which fixes synced deletions in upgraded libraries. The native Android library is new, so it should not need that fix itself, but both apps should run the same sync code.

### Phase 5: Tasks, projects, calendar and habits

**Started 23 December 2026**

- **Quick add** follows the Stash 2.0 phone prototype. Tap **+** in Tasks or **+ Task** in a note. The sheet opens above the keyboard with a title, description and a single toolbar for date, destination, priority and tags. Tap the arrow or press Done to save. Adding from a note inserts a link to the task. On Home, a clear date or time puts **Add task** first. Otherwise **New note** comes first.
- **Smart input** highlights dates, times, time ranges, priorities and tags. For example, `Call Jo fri 3pm p1 #work` saves “Call Jo” for Friday at 15:00 with high priority and the work tag. Backspace at the end of a highlight cancels recognition and keeps the words. Type `#` for existing tags or `@` to choose an existing project or notebook. **Settings → Defaults** saves task priority and **Recognize dates**. Turning recognition off also leaves priorities and tags in the title.
- **Tasks** shows Today, Next 7 days, Inbox and Completed. Inbox holds undated tasks without a project. An extra **All** list keeps open tasks without a project reachable even when they are due beyond the next seven days. Tap a task to edit it or use the circle to check it off. Undo is available after adding from Home or Tasks and after completing a task.
- Quick Add offers Inbox, projects and [notebooks](#tasks-in-notebooks---24-december-2026). Picking one clears the previous choice.
- Checked on the Android 15 emulator with a temporary library in light and dark mode, portrait and landscape, and at 150% text size. Checked all three entry points, highlights and Backspace, tag suggestions, a time range, date and priority overrides, the Android date and time pickers, completion, Undo and saved appearance settings. Rotation kept the draft. After a force-stop, the note link, task details, defaults and assignment to a sample Garden project selected with `@gar` survived. That test used a project added directly to the library before the project form was available.
- Seven tests in `QuickTaskTest` cover Home suggestions, editing highlights, tags and projects, defaults, lists, note links and input limits. A storage test saves, reopens and removes a tagged project task with a time range. Debug and release built successfully. 102 Android unit and storage tests passed. The optional private library test was skipped. The web build and 1,408 web tests passed. Physical phone and live sync checks remain open.

**Task editor and date and time sheet (23 December 2026)**

- Tap a task row or a task link in a note to open the full page. Edits save as you type. Change the title, description, destination, priority, status and tags. Add, rename, check off or remove subtasks. Checkbox side applies to the title and subtasks. Completing a repeating task keeps a completed copy and resets the subtasks for the next date. Undo restores the original.
- **Task actions** in the top bar or on a long press offer completion, Date, Priority, Move, Tags, Duplicate, Copy link and Delete with Undo. A duplicate gets new task and subtask IDs. Pasting a copied `stash://task/` link into a note inserts a reference. **Mentioned in** uses the shared library’s task index. Tap a note to open it and use Back to return to the task.
- **Date and time** replaces both Android dialogs in Quick Add and is also available on the task page and from task actions. Pick Today, Tomorrow, Weekend or Next week, or browse the month grid. Time has 24-hour wheels in five-minute steps and lengths from 15 minutes to 3 hours. A typed minute such as 17 stays available. **Settings → Defaults** adds task length (initially 1 hour) and week start (initially Monday). An explicit range keeps its own length.
- Repeat offers Never, daily, weekly, monthly and After completion. The prototype does not give an interval for After completion, so Android uses one day after completion. Other saved rules still display. Changing the day keeps a multi-day plan or a separate work schedule. The sheet warns before a time change or date removal would replace it.
- Reminder choices save to the shared task record. New tasks use **Default**. Timed tasks start with the prototype’s 10 minutes before, which can be changed on this phone. **None** keeps reminders off for the task.
- Tested on an isolated Android 15 emulator with sample data in light and dark mode, portrait and landscape, and at 150% text size. Checked typing, tags, status, subtasks, completion and Undo, duplication, deletion and Undo, copying and pasting a task link, navigation in both directions and a renamed note under Mentioned in. Checked Quick Add, changing dates from a held row, crossing into January, the wheels, exact minutes, length, removal, rotation, swipe dismissal and Back. After a force-stop, the edited task, weekly repeat, reminder, project and settings were still there. The sample Travel project and multi-day task were inserted directly in the temporary library. Moving the multi-day task one day moved both ends together.
- Six tests in `TaskPageTest` cover presets, month boundaries, times, repeat and reminder labels, duplication, links and tag names. A storage test checks task mentions across restart and the difference between default, disabled and multiple reminders. 109 Android tests passed, with the optional private library test skipped. Five Rust interface tests and 1,408 web tests passed. Android debug, release and web builds passed. Physical phone and live sync checks remain open.

**Projects, task lists, board, timeline and filters (23 December 2026)**

- Switch between **Tasks** and **Projects** at the top of the Tasks tab. The phone prototype’s project cards show notebook, progress and end date or status. Create or edit a project with a name, description, notebook, status and dates. Choose a preset length or pick dates on the calendar. Deleting a project keeps its tasks and offers Undo. Home and Search also find projects and tasks.
- **Timeline** shows two weeks at a time. Swipe across dates with project names kept in view. A line marks today. Projects without dates remain accessible.
- Open a project in **List** or **Board**. Quick Add selects that project. Hold and drag to reorder tasks or move between To do, Doing and Done. Release a held task without dragging for menu actions. Moving a repeating task to Done advances it once. Undo restores its previous date and steps.
- Link an existing note from the project, open it and use Back to return. The phone remembers the view and project behind a reopened note. Project-to-note links stay on this device because the shared project record has no field for them.
- **Filter** adds a saved list alongside Today, Next 7 days, Inbox, Completed and All. Combine notebook, minimum priority, due date and tag. Counts update as tasks change. Hold a saved list to edit, duplicate or delete it. Filters use the local `appearance.taskFilters` setting. The notebook filter includes direct assignments and tasks in projects in that notebook or any of its children.
- Checked on an isolated Android 15 emulator in light and dark, portrait and landscape, and at 150% text size. Created three projects and four tasks through the UI. Checked dates across a month boundary, status, search, list ordering, dragging across board columns, completion, Undo, project deletion and recovery, and scrolling the timeline. Rotation kept a draft and the next project form opened blank. A four-condition filter matched one task, changed to zero on completion and returned to one on Undo. Checked duplicating and deleting a filter. After a force-stop, the saved filter still worked and Back from the linked note returned to the board.
- Android debug and release builds passed. 116 Android unit and storage tests passed, with the optional private library test skipped. All nine sync tests passed against a temporary local server, including board moves, project changes, deletion with tasks kept, and filters staying on the device. The web build and 1,408 web tests passed. A physical phone and the live server remain untested.

**Calendar views (23 December 2026)**

- **Day, 3 days, Week, Month, Year and Agenda** follow the Stash 2.0 phone prototype. Calendar opens in Month at first and remembers the last view on the phone. Tap the title for **Go to a date**, use Today to return to the current date, or choose Earlier or Later from the menu. The grids follow the week start in Defaults.
- **Month** shows project-colored previews and a count for hidden tasks. Tap a date to bring its week to the top and show the day’s task list. Tap it again or use Back to return. Swipe across the month or the expanded week to change periods. Add moves to the top bar in the expanded week and on short month screens. **Year** highlights dates with tasks and opens a month on tap. **Agenda** starts with overdue tasks and the next 14 days including today. Earlier and Later browse two weeks at a time.
- **Day, 3 days and Week** show untimed tasks above a scrollable grid with a current-time line. Tasks that overlap share the width. Overnight tasks continue on the next day. Day has a week strip. Week scrolls sideways on phones with the hours pinned.
- Tap an empty slot to start Quick Add on the half hour, or hold and drag to choose a range. Hold a task and drag it to another day or time. Drag the bottom handle to change its length. The handle adds the touch resizing required by this plan. Moves and lengths snap to 15 minutes. Moving just the day preserves the exact time. Undo restores the old schedule. **Arrange tasks** offers open tasks without a time that have no date or are due today or earlier. Drag one onto a date or time, then close the tray with Back or its close button.
- Calendar uses the existing Android task schedule. A separate work schedule or a multi-day plan still appears on its due date only. A drop that would replace it directs the user to Date and time for confirmation. The grid limits a new range or resize to 23 hours 45 minutes so it stays below the shared storage threshold for a multi-day plan.
- Checked all six views on an isolated Android 15 emulator using tasks created through Quick Add and extra sample records in the temporary library. Checked light and dark, portrait and landscape, 150% text, narrow phones, a tablet-sized display and Quick Add above the landscape keyboard. Checked Go to a date across New Year, Today, swiping months and expanded weeks, day list and Back, task actions, completion and Undo, dragging from Arrange tasks, overlap, resizing, and moving an overnight task by its second part and undoing it. The today marker moved from 23 to 24 December after midnight with Month open. After a force-stop, Calendar reopened in Agenda with the moved and resized task still at 19:00 to 21:30.
- Six tests in `CalendarTest` cover date navigation, agenda boundaries, the tray, range drawing, weekly repeats and overnight moves. Debug and release builds passed. 122 Android tests passed with the optional private library test skipped. The web build and 1,408 web tests passed. Physical phone and live sync checks remain open.

**Habits and activity (24 December 2026)**

- **Habits** follows the Stash 2.0 phone prototype. The seven days end on today. Tap a circle to check or uncheck it, or tap a name for details. Days before the start are disabled. A dot marks a day off, and a small corner dot marks a note. Home shows habits due today. Both lists follow the saved list spacing. Search and Home suggestions also find habits.
- **New habit** offers a name, notebook and Every day, Weekdays or 3 times a week. The detail page shows current and longest streaks in days or weeks. Browse months, select a day to check it off or write a note, and use Today to return. The note saves as you type and stays when unchecked. Change repeat, reminder or notebook, rename the habit, or delete with Undo. Existing custom repeat rules are kept until changed.
- Name, color, frequency, start, check-ins and daily notes use the shared records. The shared habit has no notebook ID or reminder time, so these two choices stay on this phone. The notebook supplies the habit color.
- **Activity** shows notes updated in the last seven calendar days, total finished tasks and an 18-week grid built from the local note edit log, task completions and habit check-ins. Tap a square or use arrow keys to read a day’s counts. Open recently finished tasks and recently written notes. The phone remembers the selected page, including when returning from a reopened note.
- Tested on an isolated Android 15 emulator. Created all three repeat types and a note through the UI. Added sample notebooks, tasks and past check-ins directly to the temporary library to test longer histories. Checked daily and weekly streaks, an earlier month’s note, changing repeat and notebook, a saved reminder, Home, search, rename, delete and Undo. Completing a task updated Activity alongside a note edit and habit check-ins. A force-stop kept the check-ins and daily notes. Back from the reopened note returned to Activity. Checked light and dark, compact and roomy spacing, 150% text, the landscape keyboard, narrow phones and a tablet-sized screen.
- Five app tests cover the seven days, repeat choices, activity dates and counts, and returning from a note. A model test covers the 2,000-character limit. Two storage tests verify fresh note counts and Undo when deletion reached disk before a pending daily note. 130 Android tests passed, with the optional private library test skipped. All nine sync tests passed on a temporary local server, including unchecking a habit on another device without losing its note. Debug, release and web builds and 1,408 web tests passed. Physical phone and live server checks remain open.

**Reminder notifications - 24 December 2026**

- **Settings → Notifications** follows the phone prototype. **Reminders** applies to this phone. **Timed tasks** offers None, When it starts, 10 min before, 30 min before and 1 day before. Turning reminders on or choosing an explicit reminder can ask for permission. Launch never asks. If blocked, Stash opens Android’s notification settings and checks again on return.
- **Recent reminders** opens from the Home menu or the Tasks bell. The dot clears on opening. The sheet shows the last seven days of reminders for open tasks and what is due today, including today’s habits. It uses current schedules, so it can show reminders even when delivery was off. Tap a row to open it or **Snooze** to delay the alert by 10 minutes.
- Android notifications open the task or habit and offer 10 minutes, 1 hour or 1 day. Following the [shared rules](TASK_REMINDERS.md), snoozing leaves the scheduled time intact. Cancel from the detail page or Recent reminders. Completing, moving or removing the item, checking in or turning reminders off clears the affected alarm.
- `Reminders.kt` uses the saved work start even with a separate deadline, then a legacy due time, then 09:00 local time for a date alone. Explicit offsets stay with the shared task. Habit reminders use this phone’s times and follow repeat days, check-ins and weekly targets. Snoozes and the seen time also stay local.
- Android keeps one wakeup for the next batch. Stash keeps pending IDs, checks them against the library on wake, and schedules the next batch. It also rebuilds after reboot and unlock, app updates, clock and time zone changes, edits and sync. If exact alarms are unavailable, Android may deliver late. Check [exact alarm eligibility](https://developer.android.com/develop/background-work/services/alarms/schedule) before publishing to Google Play.
- Tested on an isolated Android 15 emulator with sample records inserted in its temporary library. Checked permission denial, returning from Android settings, granting from the habit menu, the switch, timed defaults, both Recent entry points, opening tasks and habits, all three snooze actions, cancellation and completion. Checked light and dark mode and rotating the open sheet at 150% text size.
- With the app process stopped, a timed task fired. After a real emulator reboot the next task fired without opening Stash. The earlier snooze survived too. Advanced only the test emulator clock for longer waits. Snoozing an upcoming 08:00 task suppressed the original alert and delivered at 08:10. A 07:00 habit scheduled its next day. A date-only task and a habit fired together at 09:00. Checking in cleared the habit snooze and kept tomorrow’s alarm.
- Six `ReminderPlanTest` tests cover late delivery, defaults, snoozes, overlapping offsets and habit schedules. The storage test checks a separate deadline and a multi-day schedule. 136 Android tests passed, with the optional private library test skipped. Debug, unsigned release and web builds passed, along with all 1,408 web tests.

**Gate:** delivery with the app closed and after reboot passed on the emulator. The shared storage tests passed. Physical phone checks and a live cross-device sync of reminder edits are still open.

### Phase 6: Complete the editor

**Table editing - 24 December 2026**

- Tap a cell, then **Edit table** above the keyboard. The five actions from the phone prototype are still there. The table scrolls sideways, with a stronger rule under headers and a light divider under other cells. Adding a column puts the caret in the new column on the same row.
- **Select cells** starts at the current cell. Tap the opposite corner to highlight a rectangle, even after scrolling sideways. Tap **Merge cells**, or use **Edit table** to copy, clear or color the selection. The checkmark returns to typing. **Split cell** keeps the contents in the first cell. Undo restores the original cells and their contents after a merge.
- **Table options** adds Row above, Column before, Header row, Header column, Header cell, Cell color, Column width and Paste. The extra choices use the shared editor rules. The four width choices are Narrow, Default, Wide and Extra wide. Existing widths and colors are read from the shared note. Widths are changed through the menu. There is no drag handle.
- Tab and Shift+Tab move between cells. Arrow keys at a cell boundary move out of it. Pasting tab-separated spreadsheet text into a cell fills the grid and grows the table as needed. Stash also copies the formatted cells. Tables already inside cells can be edited. The phone insertion menu still only creates tables outside cells.
- On an isolated Android 15 emulator, created and edited a sample plant list. Checked adding rows above and columns on either side, removing a column, keyboard navigation, selecting across a sideways scroll, merge, split, Undo, headers, clearing contents, colors and changing widths. Fixed a stale Merge button and widths that only appeared after restart. A force-stop and reopen kept the edited contents, merged cells, widths, headers and colors. Checked light and dark, a narrow phone, landscape above the keyboard, 150% text and an 800 × 1280 tablet layout.
- The Android editor replay matched all 852 table edits across 150 notes, including the nested-table case. The full replay matched all 4,024 edits across 449 notes. A separate emulator check used Android’s clipboard to paste a grid, copy it, undo and paste the formatted cells back. Run the editor test app with `mode=fixtures` and `only=tables` for the table replay, or `mode=spreadsheet` on an isolated emulator for the clipboard check.
- Four new document tests cover insertion, merging and splitting, widths, selecting and clearing cells, headers, colors and spreadsheet paste. 140 Android tests passed, with the optional private library test skipped. Debug, unsigned release and web builds passed, as did 1,408 web tests. Physical phone, TalkBack and live sync checks remain open. The separate generated case from Phase 1 involving caret placement after deleting a column with a nested table has not been rerun.

**Collapsible sections, heading folds and numbering - 24 December 2026**

- Choose **Insert** (+) then **Collapsible section**. The rounded panel opens with “Section” selected. Type a title and press Enter to write inside. Enter on an empty last line returns to the note. Tap the arrow to close or reopen it. **Unwrap section** keeps the title and body. The shared document stores the section and its closed state. Undo works for both.
- Choose **Heading** or **Smaller heading** from Insert, or use the H2 shortcut. Tap the arrow to hide everything up to the next heading of the same or higher level. Nested headings remember their own folds. Like the shared editor, Android keeps folds on this device per note, outside the document and Undo. Enter at the end of a folded heading starts a heading of the same level after the hidden text. Backspace and Delete at a fold boundary reveal the text first.
- **Numbers** on a top-level heading turns numbering on or off. Each level counts separately and a higher level resets the lower levels. Tap a heading or list number to restart at 1, choose a starting number or continue the sequence. A list restart can split the list and continuing can join it again. Bullets and checkboxes do not count.
- **About this note** shows the word count, reading time and an indented Contents list. Tap a heading to reveal it and scroll there. **Find** searches hidden text, opens heading folds around the match and previews closed sections without changing their saved state. The phone prototype supplies the section panel, Insert choices and Contents. The fold and numbering rules follow the shared editor.
- On an isolated Android 15 emulator, created a garden note, typed in a section, exited, unwrapped it and used Undo. Checked nested folds, Enter and Backspace at a folded heading, heading and list numbering, Contents jumps and Find inside hidden text. A force-stop and reopen kept the closed section and nested folds. Repeated folding exposed stale lines drawn over a list. After fixing the redraw, repeated the same sequence and checked that each line appeared once. Checked light and dark mode, 360 × 780 at 150% text, the numbering sheet in landscape and an 800 × 1280 tablet layout.
- Six document tests and two editor view tests cover section editing, fold boundaries, duplicate and renamed headings, numbering, search positions and keyboard replacement across hidden text. 148 Android tests passed and the optional private library test was skipped. The emulator replay matched all 4,024 edits across 449 notes, including 2,650 through the keyboard connection. Debug, unsigned release and web builds passed, along with all 1,408 web tests. Physical phone, TalkBack and live sync checks remain open.

**Cursor, references, slash commands and paste - 24 December 2026**

- Reproduced the tall cursor from the phone screenshots. Android included the gap below a paragraph in the cursor height. The note and table fields now draw the cursor around the baseline at the current text size. Android still controls the blink, position, selection and drag handles. Checked a paragraph, an empty line, a heading and a table cell on the Android 15 emulator in dark mode. Retest the cursor on the phone that showed the problem.
- Type `[[` for a note or `@` at the start of a word for a task. Open tasks appear first, then completed tasks, with title prefixes first in each group. The phone uses creation time to break ties. Choose a task, or create one in Quick Add. Tap a reference to open it. Hold it to open, copy its link, turn it into text or remove it. **About this note** now includes **Linked from**. Task references also appear in the task’s **Mentioned in** list.
- Type `/` at a word boundary and keep typing to filter the menu above the keyboard. Available commands include H1 through H6, normal text, lists, quotes, inline formatting, tables, collapsible sections, code blocks, dividers, dates, times, pictures and references. `/task` uses the existing Quick Add sheet and replaces the query when the task is saved. Code blocks and addresses do not open suggestions.
- Paste reads Stash’s own formatted copy first, then supported HTML or Android styled text, with plain text as a fallback. It preserves common formatting, safe links, headings, lists, quotes, tables, embedded image data and blank lines in plain text. Image clipboard items still use the picture importer. It does not download remote pictures or reproduce every source style. **Paste as plain text** skips formatting. The HTML reader uses jsoup with its optional RE2/J dependency included for the release build.
- On an isolated Android 15 emulator, created a task with `/task`, referenced it with `@`, opened it and checked **Mentioned in**. Created a note with `/note`, followed its backlink, then used the long-press menu to convert and remove references. Tried `/h1` and `/table`. The editor test app’s `richpaste` and `spreadsheet` modes passed using Android’s clipboard, including bold, a link, table cells, Undo, plain-text paste and formatted cell copy. These used sample clipboard content. Cross-app checks with real source apps on a phone remain open.

**PDF reading and companion notes - 24 December 2026**

- Open **Notes > PDFs** and choose **Add a PDF** below the file list. Android’s document picker grants access to the selected file. The shared Rust store manages the local copy, detects duplicate files and saves page, zoom and scroll position. Only the ordinary companion note can sync. The reader uses Android’s `PdfRenderer` and shows a continuous vertical scroll. Use the minus and plus buttons to zoom. Tap the title or page count to jump, step to the previous or next page, or fit the width.
- Tap the note button to open the PDF’s companion. Hold and drag on a page, then tap **Add selection to note**. With no selection this button opens **Select text** for the current page. Stash appends a quote with a link to that page. Back returns to the reader. PDF links look up the matching local file by fingerprint. Text selection needs Android 15 or Android 14 with SDK extension 13 or later. Scanned pages without a text layer cannot be quoted this way.
- Imported a two-page garden guide through the Android 15 system picker. Checked page navigation, zoom, a direct text selection, the text sheet, adding a quote, reopening the same note, following the Page 2 link and Back. After a force-stop and relaunch, reopening the PDF restored page 2 at 115%. Checked light and dark mode, 150% text and landscape. The second UI pass below adds a 60-page file. The later Android 14 check is recorded below. Physical phones, very large scans, TalkBack in the reader and live sync of the companion note remain untested here.
- Ten new tests cover queries, task ordering, replacement and Undo, HTML and plain paste, quotes, shared PDF storage and backlinks. 158 Android tests and all five shared Rust interface tests passed, with the optional private library test skipped. The Android editor replay matched all 4,024 edits across 449 notes, including 2,650 through the keyboard connection. Debug, unsigned release and web builds passed, as did all 1,408 web tests.

#### App-wide prototype review - 24 December 2026

Compared the local `Stash 2.0 phone prototype.html` with the native app. The browser and Android screenshots use a 390 × 844 layout. The isolated Android 15 emulator used a temporary library built from the prototype’s sample notes, notebooks, projects, tasks and habit check-ins. The garden note included its checklist, headings, highlight, table, quote, link and section. The PDF test used a real two-page file. Extra notes and a task created during the review changed some counts. The sample import used simplified schedules and a shorter habit history.

| Area | Changes and emulator checks |
| --- | --- |
| Home | Restored Today below the last note. Timed tasks come first, then untimed ones and completed ones. Opened a task, followed the overdue count from a previously selected Inbox to Today, and added “Check soil 3pm” for today. The empty arrow focuses the field. Holding the large cover opens note actions. Recent notes shows three entries and All notes clears the prior notebook and filters. The main column stops at 640 dp on wide screens. |
| Notes and notebooks | Dragged a cover to another notebook and used Undo. A hold without a drag still opens the note menu. Holding a notebook offers Rename or recolor and New note here. Created Booklet inside Work and a note inside Booklet. Switching notebooks cleared Pinned. The Active filter now includes notes with no saved status, matching the status menu. Notebook badges leave room for pin and bookmark icons. |
| Writing and Defaults | Settings now includes Writing. Text settings in the note menu returns to the open note. Checked Serif, Large and Airy and disabled Markdown shortcuts. Typed a literal list marker and restarted. The text and choices survived. New notes use the default notebook and status unless a notebook is already selected. Verified Work and On hold from Home, then an override from Learning. New project and habit forms also started in Work. |
| Note editor | The Insert menu now includes lists, quote, code, divider and date and time. Inserted a timestamp and a bullet. Compared the garden note in light and dark. Android now adjusts low-contrast saved colors when displaying text, including white text on a yellow highlight, without rewriting the document. Checked the toolbar above the landscape keyboard. |
| Search and PDFs | Search checks file names and, where Android supports text extraction, PDF text in the background. A new query cancels the scan between pages. Imported Garden guide through the picker. Searching for “fern” and “garden fern” opened page 2. Back kept the query. Scans without a text layer and older Android 14 builds support file names only. |
| Tasks and projects | Checked Today, Inbox, the task editor, date and time sheets, Repeat, project cards, list, board and timeline. Task rows use the project’s notebook badge when available. About this note lists projects linked on this device. Opened Two garden beds from the garden note and returned with Back. |
| Calendar | Checked Day, 3 days, Week, Month, Year and Agenda with dated, timed, late and completed tasks. Checked Month in dark mode. |
| Habits and Activity | Checked the week, habit details, days and streaks, changing today’s check-in and the Activity grid. The longest streak uses actual history. The prototype gives its example a minimum of nine days. |
| Appearance, reminders and sync | Checked Appearance, Notifications, Recent reminders and disconnected Sync. Reviewed all five tabs in both themes, 360 × 780 with 150% system text, 844 × 390 landscape and an 800 × 1280 tablet layout. Fixed the clipped Calendar tab label. No real account or live server was used. |

**Verification**

- Android debug and unsigned release builds passed. 164 local tests passed across the app, editor, model, document and storage modules. The optional private-library test was skipped. All nine additional sync tests passed against a temporary local server.
- The emulator replay completed 4,024 edits across 449 notes, 2,650 through Android’s keyboard connection, with zero differences. Picture rendering, formatted paste and spreadsheet paste passed. Device token and certificate checks passed. In all eight forced stops during saving, the reopened library contained at least the last acknowledged save.
- Browser checks were separate. All 1,408 web tests and the production build passed. The local comparison report includes 22 pairs of prototype, emulator and before/after screens. The prototype and the test library stay outside the repository.
- Installed the debug build over Stash Preview on the regular emulator without clearing its data. The sample library and gesture checks ran only on the isolated emulator.

**Still open**

- Recheck the shorter cursor and the attached handle on the reporting phone with its own keyboard, dictation, font scale and writing settings. Measure typing and note switching there. Repeat the reminder and cross-device sync checks with real devices before cutover.
- Project-to-note links and writing preferences stay on this device.
- The screen and TalkBack reviews sampled common flows. A wider accessibility review and the upgrade and rollback rehearsal remain for cutover.

#### Phone UI migration - 24 December 2026

Used the [approved phone prototype](stash-2/phone.html), identical to the supplied HTML file, with the same sample library as the first review. The native preview keeps the shared document format and calculates progress, dates and project health from its own data. Sample counts, activity history and project health can differ from the prototype.

**Cursor and drag handle**

- The follow-up phone screenshot showed 36 px of empty space between the 42 px cursor and the pink drag handle. Reproduced a 35 px gap on the Android 15 emulator at 1080 × 2340. The previous fix shortened the visible cursor but left the gap below the paragraph inside Android’s line height.
- The editor now puts extra space above the following line and the last margin outside the text. The short cursor ends at the same line edge that [Android uses for the handle](https://github.com/aosp-mirror/platform_frameworks_base/blob/android-15.0.0_r1/core/java/android/widget/Editor.java#L4852-L4857). Android still draws and moves the handle in the device’s color. On the emulator the gap fell to 0 px and the cursor stayed 42 px tall. Dragging it to another word kept the two connected.
- Checked empty and filled lines, headings, wrapped text, larger writing with Airy spacing and the last line above the keyboard in portrait and landscape. The scroll view reserves room for the handle. A short screen reduces toolbar padding and keeps the 44 dp controls.
- On a long note, tapping the visible first line used to scroll the title away by 278 px. The editor now ignores the initial request to scroll the entire text field into view. The line stays under the finger while lower lines still move above the keyboard. The new `noteScroll` check in `android/test-device.sh` caught this on the earlier build and passed after the fix at 100%, 150% and 200% system text. Also checked by tapping the garden note’s first paragraph and its quote near the bottom.

| Area | Changes and emulator checks |
| --- | --- |
| Note editor | Added status and tag pills under the title, adjusted heading and paragraph spacing, checklists, quote marks and the formatting bar. Checked the garden note, folding, its table, checklist, highlight, section, Insert and About this note. Heading arrows remain available for folding. Typing a word such as `#garden` followed by Space or Enter adds the existing Stash tag mark. Loading or pasting a plain hashtag leaves it unmarked. Checked removing and retyping the tag, restarting and filtering Notes by it. |
| Menus | Holding a note offers Pin, Quick Access, Move and Status. The open note offers Find in place of Move. Task actions start with Done, Date, Priority and Move. The tiles wrap at large text sizes and destructive actions have a separate group. Checked status, task moves, Undo, and returning from text settings. |
| Navigation | Each tab remembers its own place. Project pages keep the tab bar. Tapping the current tab returns from a project or scrolls the list to the top. Verified two projects open under different tabs, including one opened from About this note. Back returned to the right note. A project opened from search returned to the same query after visiting another tab. |
| Notes | Updated the notebook strip, child notebooks, Quick Access, the New notebook button, filters, covers, compact list and PDF shelf. Checked Work and Interviews, Pinned, Tags, changing views, holding a cover and tapping Notes again after scrolling. |
| Tasks and projects | Updated property icons, values, status, priority, tag badges, mentions, project covers and progress, board cards and the scrolling timeline. Checked a timed task with a reminder and subtasks, its link from a note, board actions, horizontal scrolling and reopening projects. The board preserves manual order. |
| PDFs | Scroll across page boundaries, pan the whole document when zoomed, jump by tapping the title and quote directly from a visible page. Rendering runs off the UI thread with a page size limit. Selected text on page 2 while page 1 was still visible and checked the quote linked to page 2. Reopened the two-page guide at 160% and checked a 60-page file with mixed page sizes, including a jump with the keyboard, page 60 and reopening after a force-stop. |
| Shared controls | Matched button and label sizes, icons, spacing, focus and press feedback. Checked the five tabs, search, Activity and project headings, Compact spacing, counts off, a second accent and animations off. Large labels fit at 200% system text and previews can stack. |

**Checks for this pass**

- Android debug and unsigned release builds passed. 178 local tests passed across app, editor, model, document and storage. The optional private-library test was skipped. App lint found 0 errors, 33 warnings and 1 hint.
- The Android editor test app checked the cursor against 16 rendered lines. Picture, rich paste and spreadsheet checks passed. The replay matched 4,024 edits across 449 notes, including 2,650 through Android’s keyboard connection.
- Used an isolated Android 15 emulator for the sample data. Compared at 390 × 844 in light and dark. Also checked a 360 × 780 phone with 150% and 200% text, landscape above the keyboard and an 800 × 1280 tablet. The local review contains 39 comparisons using sample content and stays outside the repository. Installed the verified Stash Preview debug APK on the regular emulator with its data intact.
- The existing web app passed 1,408 tests and its production build. Separately checked `?mobile=1` in both themes at 360 × 780, 390 × 844, 844 × 390, 844 × 260 and 800 × 1280. No page overflow or script errors appeared in these previews.
- A physical phone was unavailable. Real-device checks, sync and conflict work, and upgrade and rollback testing remain separate. The checks used no live server or personal library. The phone screenshot was used to measure the gap.

#### Phone interactions - 24 December 2026

Compared the native preview with the [phone prototype](stash-2/phone.html). The checked-in page matches the supplied HTML file. Used a separate Android 15 emulator and a temporary copy of the prototype’s sample content. The local review includes nine screen comparisons, the previous Android screens and a short recording. The review and debug APK stay outside the repository.

| Change | What passed on the emulator |
| --- | --- |
| Link to a note | Insert and `/link` open a sheet of other notes. The original selection survived rotation. Choosing a title inserted the link in one undo step. Following it and going Back returned to the original paragraph. Canceling left the stored text, revision and edit time unchanged after a force-stop. With only one active note the list was empty. Typing `[[week` still showed suggestions, and pasting a copied link preserved the next two closing brackets. |
| Calendar drag | In Month, opened Thursday and dragged “Send the project outline” from the list to Friday in the week above it. It reopened on Friday at 10:00 with the same reminder. Checked Undo separately, the full month grid and a hold without a drag. |
| Notebook sheet | Created a notebook, picked its color and parent, reopened it and changed its name. The form kept its draft through rotation. Tapping the handle or padding kept the sheet open. A short pull settled back and a long swipe closed it. |
| Form focus | Typed directly into Name for new projects, habits and filters and saved each one. Picking a project end date or backing out of the calendar kept the keyboard closed. Checked a short landscape layout above the keyboard. |
| Hold menus | Held covers near the top and bottom of the screen. Actions opened by the press, moved above it when needed and scrolled at large text sizes. Also checked notebook, project, task, board and calendar menus and dragged a note to another notebook. |
| Motion | Checked recordings of sheets and Undo rising 60 dp over 240 ms and 200 ms respectively. With animations off in the app or in Android, both appeared in place. Undo clears a floating Add button and sits just above the tabs when Add moves to the top bar. |

**Checks for the interaction fixes**

- Debug and unsigned release builds passed. Verified the preview APK signature and updated Stash Preview on the regular emulator in place. The APK checksum matched on both emulators. 190 Android tests passed, including new checks for link insertion, canceling, undo, repeat days and menu placement. Nine server tests and the optional private-library test were skipped. App lint reported 0 errors, 33 warnings and 1 hint.
- Android replay matched all 4,024 edits across 449 notes, including 2,650 through the keyboard connection. The cursor passed on 16 rendered lines. The note scroll and handle check passed at 100%, 150% and 200% text. Picture, formatted paste and spreadsheet paste checks passed. After replay Android briefly delayed the keyboard. Repeated form openings showed it normally once the pending requests cleared.
- Compared at 390 × 844 and checked dark mode, a smaller phone with large text, landscape and an 800 × 1280 tablet. The local review works offline at widths from 320 to 1,440 pixels.
- The web production build passed. Both themes fit all five browser preview sizes. All 1,408 web tests passed once with four workers and again with retries enabled. Other runs intermittently failed in `noteNavigation.test.tsx` and `notebookActions.test.tsx` while looking for search inputs. No web source changed.

#### Keyboard and bottom tabs - 24 December 2026

Checked the [phone prototype](stash-2/phone.html) and recorded the same actions before and after the changes on a separate Android 15 emulator with Gboard and sample notes. The local videos include a normal-speed walkthrough and a side-by-side comparison at one fifth speed. Timings below use the original recordings.

| Where | Behavior checked |
| --- | --- |
| Home and the five tabs | Gboard covers the tabs in place. They used to return 116 to 132 ms late. They were visible on the first uncovered frame in four normal closes and four closes with rapid changes of direction or a back swipe. Android’s accessibility tree hid all five tabs while covered and included them again on close. Home’s arrow reopens the keyboard after Back. |
| Quick Add and forms | The page, tabs and Add button stay in place behind the sheet. The raised Add button appeared in 13 frames before the fix and none after. Close moves the sheet and keyboard away together. Opening Date and time keeps the same window. Back returns to the active field and selection. Checked title, Description, tags, priority, projects, outside taps and Back. |
| Notes | The formatting bar follows the keyboard. It previously stayed for another seven frames after close. It disappeared with Gboard in both recorded closes, using the chevron and Back. Leaving a new or existing note with the top arrow also closes the keyboard. The last line stays above the controls while the available height changes. |
| Tables | The editor keeps focus while replacing cells. Added a row and a column, typed, removed a column and removed the table without the keyboard dropping. With Gboard open, Tab moved to the next cell. After Back, Tab moved between cells with the keyboard closed. |
| Other layouts | Checked landscape, dark mode, large text, gesture and three-button navigation, interrupted transitions and disabled animations. Short screens make room for the active field. A floating keyboard hides the tabs and leaves the formatting bar available. A hardware keyboard’s narrow control strip leaves the tabs accessible above it. |

**Checks for the keyboard changes**

- When the keyboard scrolls the text, the cursor handle briefly hides and then returns beside the caret. Its touch area stays the same. Across three openings at the last line, the handle overlapped the toolbar or keys in 30 frames before the fix and zero afterward. Checked dragging, word selection, typing during the transition and reversing direction. Repeat this on the phone with its own keyboard.
- Debug and unsigned release builds passed. App lint reported 0 errors, 33 warnings and 1 hint. 196 Android tests passed. The nine server checks and optional private-library check were skipped. The web production build and 1,408 web tests passed. The mobile browser preview fit five sizes in both themes.
- The device check covers seven changes in the editor height and focus after inserting and removing table cells at 100%, 150% and 200% text. Android replay matched all 4,024 edits, including 2,650 through the keyboard. Home and Quick Add opened the keyboard immediately after replay. The cursor passed on 16 lines. Formatted paste and spreadsheet paste passed. After hardware Tab, Android’s focus highlight tinted the picture test. Returning to touch mode gave two passes with the expected color.
- Verified the debug APK signature. Updated Stash Preview in place on the regular emulator and checked that the APK matched the tested copy. The physical phone, other keyboards, sync and conflict handling remain separate checks.

#### Tasks in notebooks - 24 December 2026

- In **Quick Add**, type `@` or tap the destination. The task page and long-press **Move** menu use the same choices. Nested notebooks appear under their parent. Linked folders are excluded. Choosing Inbox clears the assignment.
- Creating a task from a note starts in its first available notebook. A note without a notebook starts in Inbox. Projects and notebook filters supply their own destination. Other entry points, including Home and Calendar, use the default notebook when available. The user can override it in Quick Add.
- A task stores either a direct `notebookId` or a `projectId`, or neither. Project tasks follow their project’s notebook. Rows, calendar colors, search and filters use the current assignment. As in the phone prototype, Inbox lists undated open tasks without a project, including those assigned directly to notebooks.
- The shared Rust library upgrades the database from version 23 to 24. It leaves existing tasks and revisions intact. The current web and native Mac code preserve direct assignments on ordinary edits. The new picker is on Android. **Older builds cannot open an upgraded library.** Use a separate copy for rollback tests. An older client editing through sync may also drop an unfamiliar field. Mixed-version sync and release rollout remain separate work.

**Checks**

- On an isolated Android 15 emulator, created Travel and its child Tickets. Selected Tickets with `@Tic`, checked the badge after a force-stop, moved the task to Inbox, Tickets, a project and back, and checked the Travel filter. Added a task from that filter. Created a task with `/task` in a Travel note, followed its link and checked Mentioned in. Checked Home and Calendar with a default notebook and selected Inbox explicitly in Calendar.
- Checked the picker at 390 × 844 and 360 × 780 in light and dark, in landscape above the keyboard and at 800 × 1280 with 150% text. On a second emulator, installed the new APK over the previous preview with a sample notebook and task. Assigned the existing task, restarted and checked the date, badge and database integrity. The regular emulator and physical phone were left untouched.
- Android debug and unsigned release builds passed. Verified the debug signature. Lint reported 0 errors, 33 warnings and 1 hint. 199 Android tests passed locally, plus 10 against a temporary server, including editing and clearing a direct assignment between two libraries. The optional private-library test was skipped.
- 158 shared Rust tests passed with five ignored. The Go sync server package and 25 Mac storage tests passed. The web production build and 1,409 web tests passed.

#### TalkBack and Android 14 PDFs - 24 December 2026

**TalkBack on Android 15**

- Swiping in **Insert** used to move focus to the toolbar behind the menu. Menus above the keyboard now take accessibility focus during touch exploration while the field keeps its keyboard. Actions such as Insert no longer report a selection state. Menu tiles, calendar dates and timed tasks announce one label each. Dates include the full weekday and date, with Today and task counts where applicable.
- With TalkBack enabled, used touch exploration, swipes, double taps and double-tap-and-hold. Pinned a note, opened **Move to notebook**, swiped through Insert to **Link to a note**, chose Garden and checked the inserted link. In Quick Add, opened the destination menu, returned to the draft with Back and picked a priority with the keyboard visible.
- In Calendar, selected a day, completed and reopened a task, then rescheduled it from the hold menu. Used **Shorten by 15 minutes** and **Extend by 15 minutes** in Day. Checked the updated time and the selected date in the date sheet using TalkBack’s speech display. Retested Insert with TalkBack off.

**PDF text on Android 14**

- The stock Android 14 Google APIs emulator (API 34, S extension 7) opened the PDF and showed the system update message for text selection. On isolated Android 14 emulators, installed signed system modules from the Android 15 SDK emulator image and rebooted. Verified API 34 and S extension 13 with `adb shell getprop ro.build.version.sdk` and `adb shell getprop build.version.extensions.s`. This exercised [PdfRendererPreV](https://developer.android.com/reference/android/graphics/pdf/PdfRendererPreV) on Android 14. No reader changes were needed.
- Dragged across a sentence on page 2 while page 1 was visible. Added the quote to the companion note and followed its **Page 2** link. Selected a single word through **Select text**, added it and verified both quotes after a force-stop and relaunch. Searching for the word opened page 2.

**Repeatable checks**

- Added a calendar label test and a two-page PDF generated by the device check. `android/test-device.sh <serial>` now checks PDF search, page text and drag selection, or the fallback on older Android 14 modules. The runner stops on a failed or missing result. The PDF check passed on API 34 with extensions 7 and 13 and on API 35.
- The full Android 15 device run passed the editor, token and certificate checks. In all eight forced stops during saving, the reopened library contained at least the last acknowledged save.
- Debug, Android test and unsigned release builds passed. Verified the debug APK signature. Lint reported 0 errors, 33 warnings and 1 hint. 200 local Android tests passed. The 10 server checks and optional private-library test were skipped. All 1,409 web tests and the web production build passed. The regular emulator and physical phone were left untouched.

#### API key sync - 24 December 2026

- **Settings → Sync** asks for **Server URL** and a masked **API key**. Generate a key using the [server setup instructions](SYNC.md). **Connect** verifies the server and key before saving them. Use **Sync now** to start the first manual sync.
- **Edit connection** fills in the saved URL and leaves the key blank. A rejected replacement keeps the previous connection. Android uses the existing encrypted file and Keystore alias so previously issued device tokens can still serve as API keys. A rejected saved key pauses automatic retries for the open session without changing the saved interval. Replacing the key or completing a manual sync clears the pause.
- On an isolated Android 15 emulator, used a test build that trusted only the temporary server’s certificate. Checked invalid input, connecting without transferring notes, manual sync, restarting and syncing again, blank key on edit, revocation, the paused status and recovery with another key. The regular debug APK passed the encrypted storage and certificate checks. Checked the form in light and dark at 360 × 780, 390 × 844, 844 × 390 and 800 × 1280, including the landscape keyboard.
- All 11 `android/test-sync.sh` tests passed with temporary libraries and a local server, including invalid keys, a rejected replacement and automatic sync resuming after reconnecting. 200 local Android tests passed. The optional private-library test was skipped. Debug and unsigned release builds passed. Lint reported 0 errors, 33 warnings and 1 hint. The web production build and 1,442 web tests passed. No personal server, library or phone was used.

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

## Next checks

1. When the phone is available, repeat keyboard open and close with the phone’s keyboard, including a rapid reopen on Home, the bottom tabs, Quick Add, the last line of a long note and a table cell. Check the cursor and drag handle during motion, finish dictation tests and measure both apps. Keep Phase 6 open until the phone checks pass.
2. Check sync between real devices, conflict handling and cutover separately. The API key tests used an isolated server.

## Sources

Checked 23 December 2026:

- [Compose rich text styling, August 2026](https://developer.android.com/blog/posts/what-s-new-in-the-jetpack-compose-august-26-release) and [Compose Foundation releases](https://developer.android.com/jetpack/androidx/releases/compose-foundation)
- [Jetpack PDF releases](https://developer.android.com/jetpack/androidx/releases/pdf)
- [Swift 6.3 and its Android SDK](https://swift.org/blog/swift-6.3-released/)
- [Android Gradle plugin 9.6](https://developer.android.com/build/releases/agp-9-6-0-release-notes)
- [Android developer verification FAQ](https://developer.android.com/developer-verification/guides/faq)
