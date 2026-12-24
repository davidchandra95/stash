# Calendar, Projects and Habits on macOS

The [native implementation plan](NATIVE_MACOS_IMPLEMENTATION_PLAN.md) covers the broader migration.
This review uses the shipped app and the shared storage rules for behavior. The prototype guides presentation.

## Calendar

Checked [calendar layout](../src/projects/calendarLayout.ts), [schedule rules](../src/projects/schedule.ts)
and the desktop [calendar](../src/projects/TaskCalendar.tsx), [split view](../src/projects/CalendarSplit.tsx)
and [options](../src/projects/CalendarOptions.tsx).

- Day, Week and Month have direct tabs. The view menu also offers Year, a 30-day Agenda,
  2 to 14 days and 2 to 8 weeks. The library remembers the view and range sizes. Click the
  date heading to jump to a date, or a day in Year or a date heading in Agenda to open Day.
- Use D, W, M, Y and A or keys 1 to 5 for the five main views, T for Today, left and right
  arrows for the previous and next range, and N to add a task. Typing in a field keeps these
  keys in the field.
- Click an empty slot or drag across empty time, all-day dates or month cells to open a task
  draft. A timed selection covers the first and last 15-minute cells. Drag the top or bottom
  of a timed range, or either end of an all-day bar, to resize it. A task with only a start
  time gets an end by dragging its bottom edge. Escape cancels a drag.
- All-day work runs across the visible dates in one bar in Day, Week and Multiple days.
  The date headings stay in place while a crowded all-day area scrolls. Hover an overlapping
  block for more room to read the title. The tooltip gives the complete title and schedule.
- A deadline on its own leaves a task in **Find a time for**, even when due in the future.
  Dragging it from there onto the grid schedules work while keeping the deadline. Dragging a deadline
  between dates on the calendar moves the deadline. A task with a work period appears on the days
  it covers. Its deadline appears separately only when outside that period.
- Task details show the work period for multi-day and independently scheduled work. Use the Work
  menu to jump to the first day or remove the work period. A directly entered replacement time in
  the Date picker still replaces the old schedule. Undo is available for this change.
- The original task ID is used for each appearance. Saving preserves the separate deadline, time zone
  and duration. All-day periods use the backend's exclusive end date.
- Open the calendar button in Tasks or an individual project to plan beside the list or board.
  Completed keeps the full list width. The side calendar starts in Day and remembers its own view,
  range lengths and width. Drag the divider, double-click to reset it, or focus it and use the
  arrow keys. Shortcuts follow the calendar when it has focus.
- Drag a list handle or a board card to an hour, all-day row or date cell. Drag back to Today,
  Next 7 days, Inbox, High priority or a project to change the date, list, priority or project.
  Drop on a board column to also set the status. The temporary **Drop here to unschedule**
  target removes the work time and keeps the deadline. Escape cancels a drag. Undo restores the task.
- The options menu and Calendar settings share **Visible hours** and **Display time zone**.
  Search for a city or zone, choose UTC, or select **This Mac** to follow the system clock.
  The date picker, task lists and timed work use the chosen clock. Existing reminders keep their
  original instant. All-day dates and independent deadlines keep their calendar dates.
- Set a first hour between 00:00 and 12:00 and an end between 13:00 and 24:00. A task that
  crosses either edge still shows its actual time. Open the count above the grid to see tasks
  outside the visible hours or choose **Show all hours** to return to a full day.

Month and Multiple weeks use individual day cells. Month follows the prototype with up to
three tasks and a link to the rest. The Mac
keeps the selected week length in narrow windows and shows times in Month.

## Projects

Checked [the project overview](../src/projects/ProjectsOverview.tsx) and [project rules](../src/projects/model.ts).
Cards, Table and Timeline share the Active & planned or All scope and the current sort.
Click Open in Table to sort by remaining tasks. Cards and the table show overdue work.
Top totals include all projects. Existing project lists, boards and notebook links stay in place.

Choose **Won't do** from Status to cancel a task without deleting it. It stays in its project
or in a separate Inbox section for unassigned tasks. Search and note links can still open it.
On the board it sits with Done cards, marked with a circle X. It does not count as completed,
overdue or open. It stays off the calendar and saved filters. Reminders pause and the repeat
date stays put. Reopen or use the arrow to return to To do.

Drop a card on the line between two others, including in another column. The same line accepts
tasks from the side calendar. Dragging within Done preserves each card's status. Dropping an
open repeating task in Done puts the finished occurrence there and keeps the next one open.
Option + Up or Down and the Move Up and Move Down menu items change the order within a column.
Escape cancels a drag. Undo restores the previous position and status.

## Habits

Checked [the habits page](../src/habits/HabitsPane.tsx) and [Rust validation](../crates/stash-core/src/habits.rs).
The seven daily rings and today's total count active habits due on each date. Weekly goals keep their
own weekly counts. The native journal, streaks, activity, archive and restore controls stay in place.
Names and journal entries follow the backend character limits and keep emoji intact.

## Testing

The tests use sample data and temporary libraries. Calendar tests cover leap years, moving across
week boundaries, overnight work, daylight saving time, visible hours, completed tasks, and saving
and reopening work and deadlines. Native window tests exercise mouse drags across panes, resizing,
scrolling, repeat completion, Undo, Escape and keyboard input in the date and time zone pickers.
Project and habit tests check open and late counts, weekly goals and text limits. Board tests
cover gaps between cards of different heights, scrolling in both directions, the status menu,
repeating tasks, Undo, and reading cancelled tasks and card order after reopening the library.
To capture native windows in both appearances, set STASH_SNAPSHOTS to a writable directory.
Run drawsPlanningViews, drawsCrowdedCalendarAndLongLabels, drawsSplitCalendars,
drawsCalendarPreferences and drawsBoardAndCancelledTasks in ShellTests.
