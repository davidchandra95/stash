# Stash editor behavior review

Date: December 8, 2026

## Scope

Manual testing through Computer Use in the installed macOS app at `/Applications/Stash.app` (reported version and build: 0.1.0). Test notes `Editor behavior test - 2026-12-08`, `Editor behavior test - additional`, and `Editor code block test`, plus the duplicate `Sea Labs copy`, were left in the Work / Job Prep notebook for inspection. The installed app was not verified to match this working tree, so these observations do not establish the behavior of the current source code.

This was a focused exploratory pass, not a complete editor test. No existing note was edited and no editor code was changed.

David later confirmed that the numbered-list Enter issue below has already been fixed in code, but that fix was not yet built into the installed app. The other findings also describe the installed app and have not been checked against the current unbuilt code.

## Obsidian list comparison

David shared an Obsidian screenshot as a reference for list behavior. A separate manual check used Obsidian 1.15.1 in Live Preview with a scratch note named `Stash list behavior comparison`.

- Enter after a nonempty bullet or numbered item creates a new empty item of the same kind. Enter again on the empty item exits the list to a plain line.
- When the new empty bullet or numbered item contained one additional space, Enter still exited the list and did not leave a blank item. In the installed Stash build, this case created another item and left the space-only item behind.
- In Obsidian, Backspace immediately before the text of a nonempty bullet or numbered item removed the space after the Markdown marker. The raw marker then appeared next to the text, such as `-Beta` or `2.Second`. Obsidian is a Markdown editor, so this is not automatically a suitable behavior for Stash's rich-text editor.

The screenshot shows empty list markers but cannot establish the preceding key presses on its own. The observed Enter behavior above is a candidate for Stash; David's intended scope for matching Obsidian is being clarified. These checks do not establish how Obsidian handles every list, heading, selection, or collapsed-section case.

## Findings

### Collapsed section: deleting a visible selection also deletes hidden text

Status: reproduced in a scratch note. This is a potential data-loss issue.

1. Create a heading `SectionOne`, followed by two paragraphs, then another heading `SectionTwo`.
2. Collapse `SectionOne`, so its paragraphs are hidden.
3. Drag-select from the start of `SectionOne` into `SectionTwo`. The visible selection and accessibility selection text show the two headings, but not the hidden paragraphs.
4. Press Backspace.

Actual: both hidden paragraphs are deleted along with the selected visible text. Undo restored the paragraphs and headings in this test and expanded the first section.

Expected for consideration: a selection should make it clear that hidden content is included before an operation removes it, or protect the hidden content. The exact interaction should be decided for both keyboard and mouse selections.

### Collapsed section: copy includes text the visible selection does not show

Status: reproduced with the same setup and mouse selection as the preceding finding.

Copy the visible selection across the collapsed section, then paste it elsewhere in the note. The pasted result contains both hidden paragraphs, although the visible highlight and accessibility selection text showed only the selected parts of the headings. This could cause someone to copy more information than they realize. The test was an internal Stash-to-Stash paste, not a paste into another application.

### Collapsed section: Backspace and Delete merge into hidden content

Status: reproduced; Backspace was repeated successfully.

1. Create `SectionOne` with two body paragraphs, followed by a separate heading `SectionTwo`, and collapse `SectionOne`.
2. Put the caret at the start of `SectionTwo` and press Backspace.

Actual: Stash expands the first section and joins `SectionTwo` to the end of its last previously hidden paragraph. `SectionTwo` loses its heading status. Undo restored the text and the separate heading in this test.

In the reverse direction, with `SectionOne` collapsed, placing the caret at the end of its heading and pressing forward Delete joined the first hidden paragraph to the heading. The section remained collapsed and the joined text became part of the heading. Undo restored it.

Expected for consideration: avoid changing hidden text without first making the affected content visible. The tests do not establish which exact alternative interaction is preferred.

### Enter at the end of a collapsed heading creates another heading

Status: observed, needs product decision.

With `SectionOne` collapsed and the caret at the end of its heading, Enter created an empty Heading 1 after the hidden section content. Typing filled that new heading. When the first section was expanded, its two original paragraphs were still under `SectionOne` and the new heading appeared after them. In a separate expanded-heading test, Enter at the end created a plain paragraph. This difference may surprise someone trying to insert body text.

### Backspace at the start of a list item removes its marker

Status: observed behavior, needs product decision.

In a two-item bullet list, placing the caret at the start of the nonempty second item and pressing Backspace made that item a plain paragraph instead of joining its text to the previous bullet. The same happened for the second item of a numbered list. No text was lost. Backspace at the start of a nested child bullet moved it up one level. Forward Delete at the end of a parent bullet removed the child marker and kept the child text as a separate line within the parent item.

These outcomes may be intentional, but they are recorded because they affect the user's expected editing flow.

### Enter keeps creating blank numbered items in the reported note

Status: reproduced in a duplicate of the note from the screenshot in the installed app. David reports this is already fixed in code and not yet built.

1. Duplicate `Sea Labs` using the note actions menu and open `Sea Labs copy`.
2. In the first numbered list, place the caret at the end of the text in item 5, before the next heading.
3. Press Enter four times.

Actual: the editor creates blank-looking numbered items 6, 7, 8, and 9, with the caret at item 9. Enter on the blank-looking items did not exit the list. This matches the reported screenshot. The original note was not edited.

Expected: the first Enter creates item 6; Enter on the empty item exits the list and creates a plain paragraph. The underlying reason and the smallest way to create this particular list structure remain unknown.

This did not occur in the simple, Shift+Enter multiline, pasted two-paragraph, or nested test lists described below. The exact source structure therefore matters to reproduction.

### Plain-text paste joins single line breaks

Status: reproduced twice in an ordinary paragraph.

1. Paste the plain text `Line one`, `Line two`, and `Line three` on three lines, with one newline between each line.
2. Inspect the inserted content.

Actual: the editor displays `Line one Line two Line three` as one line. A separate paste of `Plain A`, newline, `Plain B`, two newlines, `Plain C` joined the first two lines and put `Plain C` in a separate paragraph. Three newlines between `Alpha` and `Beta` also produced two adjacent paragraphs rather than preserving the extra blank line.

Expected: ordinary plain-text paste should preserve line breaks, or the app should provide a clearly distinguishable way to preserve them. The test used the computer tool's plain-text clipboard paste into the native app. Inside a code block, a separate plain-text paste did preserve line breaks and indentation.

### Plain-text paste converts literal asterisks into formatting

Status: reproduced in an ordinary paragraph.

1. Paste `A *literal* star and **literal** markers` as plain text.
2. Inspect the resulting text.

Actual: the asterisks disappear; the first occurrence of `literal` is italic and the second is bold. Undo removes the paste, and redo restores the converted result.

Expected for consideration: plain text that uses asterisks literally should be preserved unless the user chooses Markdown conversion. Automatic Markdown interpretation may be intentional, but it can change copied text without an explicit choice.

### Automatic links fail before a period or comma

Status: reproduced using typed text.

1. Type `https://example.com/test` followed by a space. It becomes a link.
2. On a new line, type `https://example.com/test.` followed by a space. Repeat with a comma instead of the period.

Actual: both versions with trailing punctuation remain plain text. A URL in parentheses followed by a space became a link with the parentheses outside it.

Expected: recognize the URL and leave sentence punctuation outside the link.

### Tab-separated table paste goes into one cell

Status: observed behavior, needs product decision.

1. Insert a 3 by 3 table and focus the first cell of the second row.
2. Paste plain text containing `one`, a tab, `two`, a newline, `three`, a tab, and `four`.

Actual: the target cell displays `one two three four`; the other cells stay empty. The tab and newline separation is lost.

Expected for consideration: paste the four values into a 2 by 2 cell area, or at least preserve the separators in the target cell. This test used a synthetic plain-text clipboard payload, not a live spreadsheet app.

### A space-only numbered item looks empty but does not exit the list

Status: observed. Whether space-only items should count as empty is a product decision.

1. Create a numbered list and type `Whitespace test` in its first item.
2. Press Enter to create the next item.
3. Type one space, then press Enter.

Actual: the visually empty second item remains numbered, and a third numbered item is created. Pressing Enter again on the truly empty third item exits the list, but leaves the blank-looking second item behind. A space-only bullet item behaved the same way.

Expected for consideration: an item containing only whitespace could be treated as empty when Enter is pressed, so the user exits the list without leaving a blank numbered item. This needs a decision, since the item does contain a space.

### Numbering restarts after splitting a list with a paragraph

Status: observed behavior, needs product decision.

1. Create a numbered list containing `One`, `Two`, and `Three`.
2. Put the cursor at the beginning of `Two`, then press Enter twice to leave the list between `One` and `Two`.
3. Insert text in the resulting paragraph.

Actual: `One` remains item 1; the list below the paragraph starts again with `Two` as 1 and `Three` as 2. The list was split and the lower list restarted its numbering.

Expected for consideration: if the two parts are intended to remain one numbered sequence, the lower part could continue at 2. Alternatively, restarting may be the intended behavior for two separate lists.

One other observation: when the caret was at the start of text that remained in a numbered item, repeated Enter presses inserted blank items before that text while the caret stayed with the text. Moving to the end of that text and pressing Enter twice exited the list. This is a different situation from the reproduced report above.

## Other checks

- A numbered list created with `1. ` followed by text exited on Enter from an empty item.
- A bullet list created with the toolbar exited on Enter from an empty item.
- Tab indented a numbered item; Enter on an empty nested item moved to the parent level, and another Enter exited the list.
- Bold formatting continued into the next paragraph. Undo removed the quickly entered bold paragraphs as a group, and redo restored them. Undo grouping was not tested with normal typing pauses.
- After switching to another open note and back, the test note's text, lists, and bold formatting were still present. This is a tab-switch check, not a restart or sync test.
- A `# ` heading shortcut created a heading, and Enter after it produced a paragraph. Rich HTML paste retained bold, italic, a link, and a numbered list starting at 5.
- A checklist continued on Enter and exited on Enter from its empty item. A new code block accepted multiple lines, and pasted code retained its line breaks and indentation.
- Tab moved across the first three cells of a new table. The entries and table were still present after switching notes and returning.
- Backspace at the beginning of a paragraph joined it to the previous paragraph; undo restored the separation. A separate edit could still be undone after switching notes and returning.
- Enter in the middle of a heading split it into two headings; Backspace at the start of the second joined them. Backspace at the start of a paragraph after a heading joined the text into the heading. Enter at the start of a heading inserted a blank paragraph before it; Backspace there removed the blank paragraph.
- Selecting all of a paragraph, two bullet items, and another paragraph, then copying and pasting within Stash, kept the two bullet items. Deleting a partial selection spanning the first paragraph and both bullets kept the unselected text, and undo restored the original content and bullet structure.

The additional scratch notes for these checks are `Editor keys selection tests`, `Editor selection copy tests`, `Editor collapsed section test`, and `Editor nested lists tests` in Work / Job Prep.

## Follow-up coverage

Reduce the reproduced numbering issue to a small test case and check how the original list structure was created. Test paste from real source applications, undo after normal typing pauses, selection and deletion across formatting boundaries, longer notes, app restart, sync, and mobile separately. None of those are established failures from this pass.
