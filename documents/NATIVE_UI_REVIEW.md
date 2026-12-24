# Stash for Mac UI review

The [prototype](stash-2/index.html) guides appearance. The existing app and shared storage rules determine what a control does. This first pass compares sample screens at normal and narrow window sizes, including selected dark appearances. Sample content varies between apps.

## What changed

- **Project boards** - Drag a card within or across columns and use the line to pick its new position. A task from the calendar uses the same line. Use Option + Up or Down on a focused card.
- **Cancelled tasks** - Choose Won't do in the status menu. A circle X and a text label distinguish these tasks from finished work. Open a task and click Reopen to return it to To do.
- **Planning beside tasks** - Open a resizable calendar in Tasks or an individual project. The side calendar remembers its own view. Both calendars share visible hours and a searchable time zone picker. Tasks outside the visible hours stay accessible above the grid.
- **Notes** - Open the heading to search the whole notebook tree. Pick a branch to see its children, return through the path above them, or choose a sibling at a leaf. Long rows have scroll buttons. The selected top notebook stays underlined.
- **Notebook forms** - New defaults to the current regular notebook. Rename or Recolor opens a compact form with the name selected. It leaves the parent, notes and children in place. Use explicit folder actions for linked Markdown files.
- **Cards and empty screens** - Notes and project cards use the narrower page. Project tables and timelines keep their extra space. Empty Notes, Projects and Habits offer an action. Filtered results offer a way back.
- **Project and habit creation** - Forms open at the button without dimming the window. Project options include status, start date and color. Habits use their saved start date and repeat rules. The current habit model has no notebook association.
- **Task filters** - Create and edit filters in a compact card. The live count stays in the header. Select multiple values in each rule and choose Any to clear it. The add button stays visible while tabs scroll.
- **Calendar** - The header has direct Day, Week and Month controls and a date jump. The mini calendar, task tray and time blocks follow the prototype. Overlapping tasks expand on hover. The task sidebar stays on the right at narrow widths. See the [planning review](NATIVE_PLANNING_REVIEW.md) for scheduling and remaining differences.
- **Shared pickers and long names** - Calendar, date pickers and weekday buttons use the selected week start. Date popovers handle arrows, Return and Escape. Tag menus scroll to keyboard selections. Long project names, tags and filters have limits and hover text. Multiple filter choices use a count when names do not fit.
- **PDFs** - New and Search can start an import. Search matches words in the names of imported PDFs and opens the existing reader. The reader has a single header, a Contents sidebar and a floating toolbar. Searching text inside a PDF stays in the reader.

## Screen comparisons

| Area | Keep | Follow-up |
| --- | --- | --- |
| Home and quick capture | Recent items, daily summaries and date recognition | Check whether the Home microphone should use the editor's local dictation flow. |
| Notes, notebook menus and editor | Wave covers, searchable tree, status, note tabs and pinning | Check popover position on a live window near the screen edge and with a long notebook name. |
| Tasks and saved filters | Doing, the advance arrow, separate completion action, mentions and compact menus | Long project and tag labels checked with sample filters at 720, 900 and 1280 pt. |
| Projects | Cards, board, table, timeline, scope and totals | Selected a long notebook name and set an end date in a narrow test window. |
| Calendar and date pickers | Additional views, multi-day scheduling and separate deadlines | Checked overlapping times, long titles and the open sidebar in light and dark. |
| Habits and activity | Weekly goals, progress rings and counts | Switched between custom weekdays and weekly goals and checked Sunday-first selection. |
| Search and PDF reader | Keyboard navigation, named PDF results and paired notes | Check deeply nested bookmarks in a long PDF. |
| Settings and sync | Storage, sync controls, shortcuts and writing options | Check long labels in narrow windows. Keep sync and credential testing separate. |

## Next checks

1. Check notebook popover positioning against the edge of a second display.
2. Check filters with long project and tag names on a real library.
3. Try the Contents list with a multi-level document outline.

The native screenshots come from test windows with sample data or temporary storage. They cover the form contents, selected menus and empty states. They do not establish live popover placement, every interaction, a sync round trip or recovery after a restart.
