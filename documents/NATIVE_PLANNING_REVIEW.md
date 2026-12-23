# Calendar, Projects and Habits on macOS

The [native implementation plan](NATIVE_MACOS_IMPLEMENTATION_PLAN.md) covers the broader migration.
This review uses the shipped app and the shared storage rules for behavior. The prototype guides presentation.

## Calendar

Checked [calendar layout](../src/projects/calendarLayout.ts), [schedule rules](../src/projects/schedule.ts)
and [the desktop calendar](../src/projects/TaskCalendar.tsx).

- Day, Week and Month now share a view picker with Year, a 30-day Agenda, 2 to 14 days and 2 to 8 weeks.
  The library remembers the view and range sizes. Click a day in Year or a date heading in Agenda to open Day.
- A deadline on its own leaves a task in **Find a time for**, even when due in the future.
  Dragging it from there onto the grid schedules work while keeping the deadline. Dragging a deadline
  between dates on the calendar moves the deadline. A task with a work period appears on the days
  it covers. Its deadline appears separately only when outside that period.
- Task details show the work period for multi-day and independently scheduled work. Use the Work
  menu to jump to the first day or remove the work period. A directly entered replacement time in
  the Date picker still replaces the old schedule. Undo is available for this change.
- The original task ID is used for each appearance. Saving preserves the separate deadline, time zone
  and duration. All-day periods use the backend's exclusive end date.

Remaining differences include the split task list and calendar, custom display time zone and visible
hours, dragging out a new time range, resizing from the start or the ends of an all-day span, and
the web calendar's view shortcuts. Multi-day items use individual day cells. Very full month cells
keep the existing link to the rest of the day's tasks.

## Projects

Checked [the project overview](../src/projects/ProjectsOverview.tsx) and [project rules](../src/projects/model.ts).
Cards, Table and Timeline share the Active & planned or All scope and the current sort.
Click Open in Table to sort by remaining tasks. Cards and the table show overdue work.
Top totals include all projects. Existing project lists, boards and notebook links stay in place.
Manual ordering within board columns and managing cancelled tasks still need separate work.

## Habits

Checked [the habits page](../src/habits/HabitsPane.tsx) and [Rust validation](../crates/stash-core/src/habits.rs).
The seven daily rings and today's total count active habits due on each date. Weekly goals keep their
own weekly counts. The native journal, streaks, activity, archive and restore controls stay in place.
Names and journal entries follow the backend character limits and keep emoji intact.

## Testing

The tests use sample data and temporary libraries. Calendar tests cover leap years, moving across
week boundaries, overnight work, visibility of completed tasks, drag and undo, and saving and reopening
separate dates. Project and habit tests check open and late counts, weekly goals and text limits.
The optional drawsPlanningViews test in ShellTests captures native windows in both appearances
when STASH_SNAPSHOTS points to a writable directory.
