# Stash UI design

Stash should feel like a well-made Mac app: quiet, compact, precise. Chrome stays out of the
way so the note is the main content. Density comes from tight, consistent geometry, not from
small type. The writing surface is the one roomy place, and it follows the user's own
typography settings.

The reference mockups are `documents/ui-v2/mockup.html` (desktop) and
`documents/ui-v2/mobile-mockup.html` (Android). These rules cover both; [Android](#android)
lists what changes for touch. Shared components must keep working on both.

## Principles

1. **Native first, by default.** The Native theme uses macOS conventions: system font, traffic
   lights, translucent sidebar, native context menus, a 34px app bar over 36px pane bars. Color comes
   from the shared tones and the user's Surface color setting (see [Themes](#themes)), never
   from area styles flooding surfaces with the accent. Other themes (see [Themes](#themes)) drop the macOS materials instead of
   mixing them with their own look.
2. **Balanced rhythm by default.** 33px sidebar rows, 42px task rows, 30px controls, 2/4/6/8/12/16/20/24px spacing. Don't add padding
   to make something look important. Settings › Appearance › Density (desktop only,
   `theme-density.css`, `<html data-density>`) swaps these for Compact (28px sidebar rows, 36px task rows, 24px menu
   items, 6px note-row padding) or Comfortable (38px sidebar rows, 48px task rows, 32px menu items, 14px note-row
   padding). Settings › Appearance › Interface text (desktop only, `<html data-ui-text>`) scales
   the UI type tokens independently between Small (14px base), Default (15px base) and Large (16px base),
   leaving editor typography to its own settings. Neither setting changes the app and pane bars. Size rows with `--row`,
   `--side-gap`, `--task-row`, `--task-group-gap`, `--control`, `--control-sm`, `--menu-row`, `--settings-row` and `--note-row-pad-y` rather
   than fixed pixels, so they follow the setting.
3. **One way to do each thing.** Tokens and shared classes own geometry and color. Area
   stylesheets own layout only.
4. **Quiet until needed.** Hover reveals secondary actions. Notices appear only for problems,
   progress and undo. Successful saves are silent.

## Where things live

| Area                     | Code                                                                     | Styles                                              |
| ------------------------ | ------------------------------------------------------------------------ | --------------------------------------------------- |
| Tokens, base, controls   | –                                                                        | `src/styles/tokens.css`, `base.css`, `controls.css` |
| Themes                   | `src/appearance.ts` (`interfaceThemes`, `themeAccents`, `surfaceColors`) | `src/styles/theme-workspace.css`, `theme-studio.css`, `theme-color.css` |
| Menus, popovers, dialogs | Radix + `components/*`                                                   | `src/styles/floating.css`, `dialogs.css`            |
| Window shell             | `src/App.tsx`, `src/app/WindowControls.tsx`                              | `src/styles/shell.css`                              |
| Activity rail            | `src/app/ActivityRail.tsx`                                               | `src/styles/sidebar.css`                            |
| Sidebar                  | `src/app/Sidebar.tsx`, `components/NotebookTree.tsx`                     | `src/styles/sidebar.css`                            |
| Notes list               | `src/app/NoteListPane.tsx`, `components/VirtualNoteRows`                 | `src/styles/notelist.css`                           |
| Editor chrome            | `src/app/EditorPane.tsx`, `NoteDocument.tsx`                             | `src/styles/editor.css`                             |
| Note windows             | `src/app/NoteWindow.tsx`, `src/noteWindow.ts`, `src-tauri/src/windows.rs` | `src/styles/note-window.css`                        |
| Menu bar companion       | `src/app/TrayPopover.tsx`, `src/trayWindow.ts`, `src-tauri/src/tray.rs`  | `src/styles/tray-popover.css`                       |
| Note content             | `src/editor/*`, `components/NoteEditor.tsx`                              | `src/styles/document.css`                           |
| Writing tools and menus  | `components/DesktopWritingToolbar.tsx`, editor menus                     | `src/styles/writing.css`                            |
| Command palette          | `components/CommandPalette.tsx`                                          | `src/styles/palette.css`                            |
| Settings                 | `src/app/Settings.tsx`                                                   | `src/styles/settings.css`                           |
| Android                  | `src/mobile/*`                                                           | `src/mobile/index.css`, `src/mobile/mobile.css`     |
| PDF reader, drawings     | `src/pdf/*`, `src/drawing/*`                                             | `src/pdf/pdf.css`, `src/drawing/drawing.css`        |
| Projects and tasks       | `src/projects/*`, `src/activity/*`                                       | `src/styles/projects.css`, `activity.css`           |

All workspace state and behavior lives in `src/app/useAppController.ts`. Views read it through
`useApp()` and render; they don't own workspace logic. Panes are wrapped in `trackApp()`
(`src/app/context.ts`), so they re-render only when a value they read while rendering changes.
Read controller values where they are used, and don't call functions that build new objects
during render (pass a function such as `() => app.actionsFor(note)` to menus instead).

## Native app icon

Use a black list with one thin page behind it on white. The bullets use the project
colors coral, lime and blue, from top to bottom. Keep the list in the lower right.
On a 256-unit tile, shift the [original list](assets/stash-concepts/list-cards-simple.svg)
right and down by 18 units on [macOS](macos/Stash.icon/Assets/List.svg) and 6 units on
[Android](android/app/src/main/res/drawable/ic_launcher_foreground.xml). The smaller
shift keeps the back page inside a circular launcher icon.

## Tokens

Defined in `src/styles/tokens.css`. Never hard-code a color or size in a component stylesheet
when a token exists.

- **Type:** `--text-xs` 13 (counts, dates, section headers), `--text-sm` 14 (secondary, task group headers),
  `--text-md` 15 (default UI), `--text-lg` 17, `--text-xl` 20 (palette input), `--text-page-title` 24 (project page titles).
  `--font-ui` is the system font; the interface font family is not configurable, while its scale follows `data-ui-text` (`small` / `default` / `large`) on desktop.
  Weights follow a 4-tier chrome scale (`--weight-normal` 400, `--weight-medium` 500 or 510 in Inter themes, `--weight-semibold` 600 or 590, `--weight-bold` 700) with optical tracking (`--tracking-tight` `-0.014em`, `--tracking-ui` `-0.006em`, `--tracking-micro` `0.06em` for uppercase section/KPI micro-labels) and inline `--font-mono` `.kpi-unit` suffixes paired against bold `tabular-nums` values. Note writing typography stays controlled exclusively by the user's editor settings.
- **Motion:** `--ease` (`cubic-bezier(0.2, 0.8, 0.2, 1)`), `--ease-out-strong` (`cubic-bezier(0.23, 1, 0.32, 1)`), `--fast` 120ms, `--normal` 180ms, `--motion-tab` 200ms, `--motion-panel` 220ms, `--motion-press` 160ms. `.panel-reveal` gives view switches a `4px` upward fade-in (`panel-fade-in-up`). All transitions, animations, and active-press scales (`0.98`) are disabled under `prefers-reduced-motion: reduce` and `:root[data-motion='off']`.
- **Geometry:** `--app-bar` 34px (the global app bar), `--bar` 36px (pane title bars), `--rail` 44px (activity rail), `--row` 33px (sidebar rows), `--side-gap` 2px, `--task-row` 42px, `--task-group-gap` 20px, `--control` 30px
  (buttons, fields, icon buttons), `--control-sm` 24px, `--icon` 19px, `--icon-sm` 16px.
- **Spacing:** `--space-1…8` = 2, 4, 6, 8, 12, 16, 20, 24px.
- **Radii:** `--radius-xs` 4 (menu items), `-sm` 5 (rows), `-md` 6 (controls), `-lg` 8 (groups,
  menus), `-xl` 10 (popovers), `-2xl` 12 (dialogs, palette, settings).
- **Color roles:** surfaces `--bg-window`, `--bg-sidebar`, `--bg-sidebar-translucent`,
  `--bg-content`, `--bg-elevated` (menus, popovers, palette; translucent with blur),
  `--bg-input`, `--bg-control`, `--bg-code`. Text `--text`, `--text-2` (secondary),
  `--text-3` (tertiary: counts, dates, section headers), `--text-4` (disabled, placeholders on
  titles). Lines `--line`, `--line-strong`. Neutral fills `--fill-1` (hover), `--fill-2`
  (pressed/open), `--fill-3` (inactive selection). Status `--danger`, `--warning`,
  `--success`. Search `--mark`, `--mark-current`.
- **Accent:** `--accent` and `--on-accent` are set at runtime by `useDocumentTheme`
  (`src/appearance.ts`) from the user's accent choice. `system` follows the macOS accent color
  (read natively, refreshed when the window regains focus). Derived: `--accent-soft`,
  `--accent-text`, `--focus-ring`, `--text-selection`. Use the accent for active state
  (selection, focus, pressed tools), not for resting icons.
- **Notebook colors** are the `--notebook-*` presets in `src/notebookColors.ts`, each with a
  light and a dark value at matched lightness and chroma. Notebooks store the preset's light
  hex; paint them with `notebookColorValue()` so presets follow the color mode, older hexes map
  to the nearest preset, and custom colors are pulled slightly toward `--text`.
- **UI chrome icons** live in `src/icons.tsx`. Every app UI icon (app bar, activity rail,
  sidebar views, menus, dialogs, and editor controls) is an original 24×24 optical-grid SVG
  defined across `src/customIcons.tsx`, `src/customIconsEditor.tsx`, and
  `src/customIconsGeneral.tsx` via `src/customIconFactory.tsx`, with optional `filled` active
  states on navigation and toggle glyphs (`PanelLeft`, `NotebookPen`, `SquareCheckBig`, `Bell`,
  `Trash2`, `Inbox`, `Calendar`, `CalendarDays`, `CalendarClock`, `Files`, `FileText`,
  `ListTodo`, `ListFilter`, `Pin`, `Star`, `Target`, `Activity`, `Briefcase`, `CircleCheck`,
  `Flag`, `Heart`). All UI icons honor `.ui-icon` CSS sizing/stroke rules (`19px` default,
  `18px` in menus, `1.55` stroke width) and rasterize cleanly at 48×48 through
  `src/nativeMenuIcon.ts`.
- **Notebook icons** are any Lucide icon. A notebook stores either one of the original 24 ids
  (`graduationCap`, `mapPin`, …) or a Lucide name in kebab case (`rocket`); the Rust store and sync
  server accept both and check only the spelling. The full set (`src/lucideIconNames.ts`, generated
  by `scripts/generate-lucide-icon-names.mjs` after a lucide-react upgrade) loads lazily through
  `src/lucideCatalog.ts`, so never import `lucide-react` wholesale outside it; always draw a
  notebook icon with `NotebookIconGlyph`, which falls back to the Notebook glyph for unknown names.
  The notebook dialog shows the 24 originals as favorites above a search field and a virtualized
  grid of every icon (11 columns, 30px rows, one name hint line instead of per-icon tooltips).
- **Interface theme** is `<html data-ui="native|workspace|studio">`, set by `useDocumentTheme` from
  `appearance.interfaceTheme`. See [Themes](#themes).
- **Color mode** is `<html data-theme="light|dark">`. Portaled menus and dialogs inherit it;
  never put `data-theme` on individual surfaces. Sepia keeps `data-theme="light"` and adds
  `data-tint="sepia"`. See [Themes](#themes).

## Themes

Settings › Appearance › Theme. Native is the default.

- **Native** follows macOS: vibrancy, the macOS accent for the automatic accent, AppKit context
  menus, translucent floating surfaces.
- **Workspace** (`theme-workspace.css`): a pill-grey frame (`#eef0f4` / dark `#0e1520`) holding
  the activity rail, with the sidebar, notes list and editor on bordered white cards (1px
  `#dfe4e7`, 8px radius, 8px inset; one shared card in the Standard layout, see
  [Surfaces](#surfaces) for Cards), slate text (`#1f2a3a` ink, `#686878` secondary, `#62748e` meta), navy note
  headings (`--text-heading` `#08093f`), and indigo (`#494bcb` / dark `#7577e6`) as the
  automatic accent, kept for selection, focus and primary buttons. Floating surfaces are opaque
  and bordered (no blur); notices are navy `#1e2433`; field errors sit on `--danger-soft`;
  search marks use gold `#f2b01e`.
  It turns off vibrancy (the
  Translucent sidebar setting is disabled) and native context menus, so the themed Radix menus
  show instead.
- **Studio** (`theme-studio.css`): a warm alabaster & stone border-first workspace (`#f7f5f2`
  frame/sidebar, `#fbf9f6` content, `#ffffff` cards and controls, `#1c1917` charcoal ink, `#78716c`
  secondary, `#8c857e` meta, `1px` `#e7e5e4` hairlines; dark mode `#141312` frame, `#1c1a18`
  content, `#242220` cards, `#f5f3f0` ink) using Inter with `'cv01', 'ss03', 'cv05'` optical features,
  510/590 variable weights, and a vermilion (`#fb5727` / dark `#ff7043`) automatic accent. Vibrancy
  and native menus stay off.
- **Color tones** (every theme, defined in `tokens.css`):
  `--tone-indigo|blue|teal|green|gold|orange|red|pink|purple|slate`, picked with `data-tone`. Sidebar
  view icons and activity rail area switches use bare outline glyphs at rest (`--text-2`) and
  switch to their filled active variant (`--accent` on `--accent-soft`, with `--accent-text` label)
  when selected—no solid badge containers. Notebook icons and sidebar status icons keep their color
  as bare glyphs. Tags get a stable
  tone from `tagTone()` (`src/tags.ts`) in the sidebar and in note text. Right-clicking a sidebar
  tag picks another tone (or Automatic); picks live in `Appearance.tagColors` and apply through a
  generated `#tag-colors` stylesheet matching `data-tag` / `data-body-tag`, so give every tag
  chip `data-tag` next to `data-tone`. Menus with a color choice use `NoteAction.color` and
  `checked`. Notebook chips and the notes-list notebook label take their notebook color through
  `--chip-color`. The rules live
  in the area stylesheets (`controls.css`, `sidebar.css`, `editor.css`, `notelist.css`,
  `document.css`); themes change only the tone values.
- **Accent** (Settings › Appearance › Accent color): Automatic (macOS or the theme accent), the
  presets in `accents` (`src/appearance.ts`, macOS colors plus indigo and teal), or Custom, a
  color-input swatch that stores `customAccent` as hex. `customAccentValue()` gives light picks
  dark ink on filled controls and lifts very dark picks in dark mode.
- **Surface color** (`theme-color.css`, `<html data-surface>`): Neutral, Tinted (the default) or
  Vivid washes the theme's surfaces with the accent. Themes and Sepia define neutral surfaces as
  `--base-window|sidebar|sidebar-translucent|content|elevated|elevated-solid|line|line-strong`;
  `theme-color.css` derives the matching `--bg-*`/`--line*` tokens by mixing in
  `--tint-frame|content|float|line`. Define new surface colors as `--base-*`, never `--bg-*`
  directly, or the tint won't reach them. Vivid also fills the sidebar selection with the accent
  and fills the view tiles with their tone. The writing surface stays near-white; headings and
  text keep their own colors.
- **Theme presets** (`src/themePresets.ts`, `ThemePresets.tsx`): preview cards at the top of
  Settings › Appearance and `Theme:` commands in the palette. A preset carries some of
  `presetKeys` (theme, color mode, accent, custom color, surface color, fonts) and applying it sets
  only those. It is current while they all match, so changing any of them deselects it rather than
  editing it. Built-in presets leave fonts alone except Paper; "Save current" stores the whole look,
  fonts included, in `Appearance.themePresets` (per device). Right-click a saved preset to rename or
  delete it. Card previews approximate the tokens in `presetPreview()`; update it when a theme's
  base surfaces change.
- **Sepia** (`theme-sepia.css`) is a color mode next to Light, Dark and Auto, not a theme: warm
  paper surfaces and brown ink in every theme. Its floating surfaces are opaque, and it turns off
  vibrancy (the Translucent sidebar setting is disabled). The accent, tones and notebook colors
  keep their light values.
- A theme only overrides tokens, plus the few surface rules it can't express with tokens. Area
  stylesheets stay theme-agnostic. Put a new theme in its own `theme-*.css`, imported right
  after `tokens.css` in both style entries.

## Surfaces

- The activity rail and sidebar are the only translucent panes. Their material is dense (`--bg-sidebar-translucent`,
  about 80% neutral) so the wallpaper doesn't tint it. With the native Mac app and "Translucent sidebar"
  on, the window uses the macOS sidebar material and the page is transparent behind them
  (`:root[data-vibrancy]`). Otherwise it is `--bg-sidebar`.
- The notes list and editor are `--bg-content` with 1px `--line` dividers. No cards, no gaps.
- Floating surfaces (menus, popovers, palette, notices, tooltips) use `--bg-elevated`,
  backdrop blur and `--shadow-pop`. Dialogs and Settings use `--bg-content` and
  `--shadow-window`.
- PDF pages, drawings and authored note colors keep their own colors.
- **Cards layout** (Settings › Appearance › Layout, `appearance.layout = 'cards'`, desktop
  only): the window takes the sidebar tone, with the activity rail bare on it. The sidebar and notes
  list share one rounded card (`--bg-content`, a 1px `--line` divider), and the editor or project
  page is a second card (`--radius-xl`, `--shadow-card`, 6px gaps); note rows lose their dividers and
  get 2px gaps. With translucency on, only the rail keeps the material. A saved v1 "Modern cards" style migrates to it. Standard stays the default.
- Desktop scrollbars are thin (4px thumb in a 10px gutter) and use `--scrollbar-idle` until
  their scroll area is hovered (`--scrollbar-hover`); the thumb itself brightens to
  `--scrollbar-active` while hovered or dragged. Android keeps native scrollbars.

## Selection, hover, focus

- Sidebar view and notebook icons sit in solid gradient badges (using their tone or notebook
  color); the selected row is `--fill-3` with a 3px vertical accent pill (`--tone`, falling back
  to `--accent`) on its left edge.
- Notes list selection: `--accent-soft` with a 1px accent hairline while the list is the active
  pane (`.window[data-active-pane='list']`) and the window is key; otherwise `--fill-3`. Text
  keeps `--text`, so the accent never floods the row.
- Menus, palette rows and slash menus highlight with the accent fill.
- Hover is always a neutral `--fill-1`. Pressed or open controls use `--fill-2`.
- Cursors: clickable controls (buttons, tabs, menu items, options, links) show `pointer`;
  disabled ones fall back to `default`. Text stays `text`; body tags only switch to `pointer`
  while Command is held. During an active note or tab drag the whole window shows `grabbing`
  (`dragCursor.ts` sets `data-drag-cursor` on the root; avoid window-wide `:has()`, which WebKit
  rechecks while typing). Image resize handles show `nwse-resize` / `nesw-resize`, the note writing-width ruler shows `ew-resize`, and all three hold the
  matching `data-resize-cursor` across the window while dragging. Splitters keep `col-resize`.
- Keyboard focus: a 2px `--focus-ring` outline. Text fields show focus with an accent border and
  a soft accent ring instead.
- A row whose context menu is open gets an inset accent outline.
- Radix tooltip triggers overwrite `data-state`, so style open popup buttons with
  `[aria-haspopup][aria-expanded='true']`, not `[data-state='open']`.

## Window layout

- Three columns: sidebar (default 232px), notes list (300px), editor.
  Widths are saved; pane resizers are invisible until focused.
- A full-width 34px `.app-bar` (`app/AppBar.tsx`, `--app-bar`) sits above every pane and holds what
  is global. Its search field is `--control-sm` tall; the traffic lights are centered on it
  (`trafficLightPosition` in `src-tauri/tauri.conf.json`).
  Left: 70px traffic-light clearance in the native app (`--window-controls`), the sidebar toggle,
  the Notes / Projects area switcher (bare outline at rest, filled accent on `--accent-soft` when
  active, with overdue badge on Projects), a divider, the animated active area label (`Notes` /
  `Projects`), and the notes-list toggle while that list is hidden.
  Center: Back/Forward and the search field.
  Right: the Appearance menu (Light, Sepia, Dark, Auto) and the Account & workspace dropdown
  (`UserRound` trigger with status dot for unread reminders or sync errors; opens a menu with
  workspace/sync header, Settings, Recent reminders submenu, Trash, and Sync).
  The panes and the content card start below it.
- The sidebar leads with a Todoist-style Quick Add button (`.side-quick-add`: accent circle `+`
  badge + `"New note"` in Notes or `"Add task"` opening the shared `NewTaskForm` dialog in
  Projects). On macOS in Projects, a compact `.side-ramble-btn` (`AudioLines` icon) sits beside
  `"Add task"` and opens the **Ramble** voice-to-tasks modal (`.ramble-dialog`, `src/projects/RambleDialog.tsx`):
  it transcribes speech locally with Whisper, sends the transcript to DeepSeek (`src-tauri/src/ramble.rs`,
  API key stored in macOS Keychain under Settings › Editor › Dictation), and presents editable task
  cards (title, project, `DateField` due date/time, priority, tags) before creating them in one
  batch with an Undo toast. Switching areas animates both the AppBar area label and the sidebar
  navigation view (disabled under reduced motion and `data-motion='off'`).
- Each other pane has a 36px `.pane-bar`. App and pane bars are window drag regions
  (`data-tauri-drag-region` on the bar and on empty filler elements).
- Notes bar: view title, count, "Sort and view options" menu, New note. Editor bar: tabs, note
  controls (Focus mode, Table of contents, Find in note, Note actions).
- The editor bar is a subtle tab strip shaded toward `--bg-sidebar` (`--tab-strip`), its bottom
  rule an inset `--line` shadow. Tabs render as floating chip-tabs (`28px` tall, `6px` gap, constant
  `--weight-medium` so labels never shift width) over a measured `.tab-chip-indicator` layer
  (`useChipIndicator`) that slides smoothly across tab switches in 200ms (`--motion-tab`,
  `--ease-out-strong`). During pointer drag-reorder, the indicator hides while dragged tabs track the
  pointer directly. In unfocused split groups, the indicator dims and active tab text shifts to `--text-2`.
- Back/Forward follow one timeline across notes, PDFs, project pages and tasks (`timeline.ts`).
  Stops that no longer exist are skipped, and a stop whose tab was closed reopens in a new tab.
- The editor can split into two groups side by side, each with its own tabs and tab bar. See
  [Split notes](#split-notes).
- Focus mode hides the sidebar and notes list. A PDF tab hides the notes list.
- The app has two areas, Notes and Projects. The AppBar area switcher picks one, as do Show Notes
  (⌘1) and Show Projects (⌘2). The sidebar belongs to the active area. Switching to Projects
  reopens the project page last open there (Today by default).
- The sidebar is customizable (`src/sidebarLayout.ts`, Settings › Appearance › Sidebar and
  Projects sidebar). Today, To-do, Uncategorized, Pinned notes, Quick Access, the task views and
  the task Tags section can be hidden; the Quick access, Notebooks, Status, Tags and PDFs sections
  can be hidden and moved up or down (`Appearance.sidebarOrder` / `sidebarHidden`, desktop only;
  default order is Quick access, Notebooks, Status, Tags, PDFs). In the Notes sidebar, Notebooks,
  Tags and PDFs cap their heights and scroll within their own section bodies (shrinking within the
  sidebar before falling back to outer scroll on very short windows), keeping the rest of the
  sidebar anchored. Hovering the Notebooks or Tags header reveals a Search action that turns the
  header into a compact inline `.field-shell` filter (`.side-section-search`); typing filters
  notebooks/sub-notebooks (keeping ancestor paths and expanding collapsed matches) or tags in place,
  and Escape, Close, or blurring while empty restores the header. All
  notes, All projects, the Projects list and Completed/Trash always show. Quick access hides itself
  once both its views are hidden. Right-clicking a section header offers Hide Section and Customize
  Sidebar…; a new sidebar section goes in `sidebarSections` so it can be ordered and hidden too.
- A project page replaces the notes list and editor; opening any notes view, note or PDF leaves
  it and returns to Notes. Selecting a task or habit opens a resizable detail panel on the right
  that animates open and closed (`motion.contents`, width + opacity reveal with fixed inner width,
  disabled under reduced motion and `data-motion='off'`). Desktop task list views (Today, Next 7
  Days, Inbox, Summary, Completed, Trash, tags, filters, and project List views) center both their
  header content and list at `760px` (`--project-content-max`, matching Calendar Agenda), while
  Board views stay full-width. Habits (`820px`) and Activity (`980px`) also center their header
  content and body.
- The top-right Account & workspace dropdown holds workspace sync status, Settings, Recent
  reminders, Trash, and Sync.
- Settings opens centered and can be dragged by its title bars, staying inside the window; it
  re-centers each time it opens.

## Components

Use the shared classes before writing new CSS:

- Buttons: `.btn` (push button), `.btn-primary`, `.btn-danger`, `.btn-plain`, `.btn-link`,
  `.btn-sm`; `.icon-btn` (24px) and `.icon-btn-sm` (20px).
- Fields: `.field` for plain inputs; `.field-shell` for an input with an icon or trailing
  buttons (the shell owns the border, the inner input has none). Labels `.field-label`, help
  `.field-help`, errors `.field-error`.
- Toggles: `button.switch[role=switch][aria-checked]`. Segmented control `.segmented` with
  `aria-pressed` / `aria-checked` buttons (`180ms` sliding `::after` layer via `installSegmentedMotion`).
  View switchers and section tabs use floating chip-tabs (`TabChips`, `.tab-chips`) with a measured
  `200ms` `--ease-out-strong` `.tab-chip-indicator` behind constant-weight buttons, paired with
  `.panel-reveal` content fades on view switches. Interactive push/icon/chip/tab buttons scale
  subtly (`0.98`) on press when motion is enabled. Native `<select>` in Settings (`.select-native`);
  `.select` for a custom popup trigger.
- Menus: Radix content `.menu`, items `.menu-item` containing `.menu-icon`, `.menu-text`,
  optional `.menu-shortcut`; `.menu-separator`, `.menu-label`. `MenuActionContent` renders icon
  and text.
- Dates: `DateField` (`components/DateField.tsx`), a `.field` button that opens the shared
  `Calendar` in a `.date-picker` popover with Today and Clear. Don't use `<input type="date">`;
  its popup is drawn by the system and ignores the theme. The calendar always shows six weeks,
  with outside days in `--text-4`, today in `--accent-soft` and the selection in `--accent`.
- Popovers `.popover`; dialogs `.dialog` with `.dialog-header`, `.dialog-title`,
  `.dialog-description`, `.dialog-body`, `.dialog-footer` (buttons right-aligned, primary last).
- Notices: `.notice` inside `.notices` at the bottom-left of the desktop window (centered above
  the keyboard on Android), for errors with Retry, progress, and Undo. Project action and
  timeline-update toasts (`.notice.is-toast`) use a dark high-contrast surface with an underlined
  target emphasis (e.g. `Date updated to Saturday`), an accent Undo button, a close button, and
  6s auto-dismiss paused on hover/focus. When one appears or leaves, the others slide to their new
  places (`useSlidingChildren`, `motion.notice`). Notices never collapse into a pile, since
  failures must stay readable.
- Chips `.chip` for tags and notebook memberships; counts `.count`; key hints `kbd`.
- Icons are Lucide through `src/icons.tsx` (stroke 1.6, sized by CSS). On macOS, note and
  notebook context menus, Note actions and writing action lists use native menus
  (`src/nativeContextMenu.ts`); keep their actions identical to the Radix menus.
- All hover hints use `AppTooltip`. Icon-only buttons pass `instant`; everything else uses the
  700ms delay.

## Split notes

- There are at most two groups, side by side. Open a split with the tab menu (Split Right, Split
  Left), the `Columns2` button in the editor bar, ⌘\, the command palette, or by dragging a tab.
- The menu, button and shortcut copy the tab; the original stays. Once split, they copy to the
  other group, and the menu only offers that direction. Dragging a tab moves it. A group's only tab
  is copied instead, since moving it would close the group.
- While dragging, the outer 35% of a lone document shows a half-pane `--accent-soft` band with a
  1px accent inset outline. With two groups, the other group shows the same band across its
  document. A `.note-drag-ghost` tab follows the pointer outside the strip. Escape cancels.
- A group closes when it loses its last tab. Divider, keyboard and drag resizing use the PDF split
  divider; groups keep 240px each when the pane allows it. The layout is saved.
- Clicking or tabbing into a group focuses it. Note lists, the palette and shortcuts act on the
  focused group. Both active tabs join their notes; the other group's active tab text is `--text-2`. Find and the
  table of contents show only in the focused group. Both bars keep the same controls, so moving
  focus never shifts tabs under the pointer.
- The same note can be open on both sides. Each side has its own scroll, selection and undo, and
  edits appear on the other side as they are typed. Undo only reverses that side's own edits.
- PDFs stay in the main group and can't be split, because they already pair with a note. The split
  hides while a PDF is showing and returns with the next note tab. Android has no split.

## Note windows

A native note can open in a window of its own beside the main window (desktop only; macOS
first). Entry points: "Open in new window" in the note context menu (also the native macOS menu,
which is built from the same action list), "Open note in new window" in the command palette,
and ⌘⇧O (`open-window`). A note already open in a window is brought to the front, never opened
twice. Notes in linked folders, notes in Trash and notes with an unresolved conflict don't offer
it: their saves go through files and fingerprints that each window would race on.

- **Window.** Labelled `note-<id>` (`src-tauri/src/windows.rs`; the id is checked to be label-safe),
  780×720, minimum 480×360, cascaded 28px from the window that opened it. It has the same overlay
  title bar, traffic lights, transparent background and hidden drag-drop handler as `main`, and
  is revealed by `show_startup_window` once its theme has painted. Capabilities for
  `core` and window controls list `main` and `note-*`. The native title is the note's title.
- **Shell.** The page is `index.html?note=<id>` and renders `app/NoteWindow.tsx`: a 34px
  `.app-bar` (traffic-light clearance, the note title centered, drag region) over the usual
  `.note-scroll` article: date and word count, save status, title field, editor. It reuses
  `.editor-pane`, `.note-scroll`, `.note-article`, `.note-title`, notices and the conflict
  dialog, and takes the typography variables from `appearanceVariables()`. It has no sidebar,
  list, tabs or tools, and its vibrancy is off; the surface is `--bg-content`. Appearance
  follows the main window and is never saved from a note window (`followPreferences`).
- **Consistency.** All windows share one SQLite store; each has its own `Library` and revisions.
  After `save_note`, `save_preferences`, sync, conversion and notebook deletion the backend emits
  `library-changed` (`kind`: `note`, `preferences`, `library`, plus the `origin` window label).
  Other windows react in `Library.applyChange`, one change at a time:
  - no unsaved edits to that note here: reload it, reset its editor session, take the new
    revision (an unopened note only has its list row updated);
  - unsaved edits here too: keep them, raise a `REVISION_CONFLICT:` conflict. The note turns
    read-only and the usual conflict banner and dialog offer Keep my version, Use latest
    version or Save edits as copy. Edits are kept in `file_conflicts`, so they survive a restart.
  - A save that still reaches the store with a stale revision is refused with the same
    `REVISION_CONFLICT:` error and handled the same way. Nothing overwrites silently.
- **Quit and close.** Quit asks every window that registered itself (`frontend_ready`) to flush;
  the app exits when each has called `finish_quit`. A window that cannot save (a conflict, a
  save error) calls `cancel_quit`: the app stays open, windows that had already saved unlock,
  and the failing window comes to the front. Closing a note window flushes it first and stays
  open if that fails; closing `main` still quits the app.
- **Opening a note elsewhere.** A note link clicked in a note window opens that note in its own
  window. Tags aren't navigable there.

When changing the note editor surface, check it in both the main window and a note window, with
the same note open in both.

## Menu bar companion

On desktop (macOS), Stash installs a monochrome template menu bar icon (`src-tauri/src/tray.rs`),
controlled by Settings › Appearance › Window › Menu bar icon (`Appearance.showMenuBarIcon`, on by
default). When enabled, closing the main window hides it to the menu bar instead of quitting;
clicking the Dock icon or choosing Show Stash restores it.

- **Hybrid interaction.** Left-clicking the menu bar icon toggles the `tray-popover` window
  (`index.html?tray=1`, `340×480`, borderless, always-on-top, vibrancy `Effect::Popover` in the
  Native theme, auto-hides on blur or Escape). Right-clicking opens a compact native menu:
  Show Stash, Settings…, Hide Menu Bar Icon, Quit Stash.
- **Views.** A bottom tab bar switches between **Today** (inline smart quick-add task, Overdue,
  Today's tasks, and Today's due habits — all checkable inline) and **Notes** (inline quick-capture
  note, Pinned & Quick Access, and Recent notes), with Settings on the right. Clicking any item
  hides the popover, focuses the main window, and navigates directly to that task, habit, or note.
- **Sync.** `tray-popover` follows the main window's theme and preferences (`followPreferences`)
  and stays live-synced across windows via `library-changed`, `projects-changed`, and
  `habits-changed`.

## Activity rail

- It is app-level navigation on the window frame, never on a card. All buttons are 32px `.rail-btn`s.
  Areas sit at the top as rounded-square (`--radius-lg`) toned badges with 18px Lucide icons at
  stroke 2.15; sync status, Recent reminders, Trash and Settings sit at the bottom as plain icon
  buttons (17px icons) in `--text-2`. It has a 1px `--line` divider only in the flat Native layout.
- Each area has a tone (`data-area-tone`: Notes orange, Projects blue). An idle tile is a 14% tint
  of its tone with a subtle 1px tone-tinted hairline and a tone icon; hover deepens the tint to
  22%. The current area is a vertical gradient of its tone with a white icon, a 1px top highlight,
  a 0.5px edge and a soft tone-tinted drop shadow (no heavy border); in an inactive window it mutes
  toward `--fill-2`.
  Bottom buttons hover with `--fill-frame` on themes that define it, else `--fill-1`; pressed is
  `--fill-2` with an `--accent` icon.
- Area buttons are `aria-pressed`; their tooltip shows the area's shortcut. Clicking the current
  area toggles the sidebar; clicking another area switches to it and shows the sidebar. A red count
  badge shows overdue tasks on Projects.
- Sync status is icon-only; its label is the button's accessible name and tooltip, and the icon
  turns `--danger` on failure. Tooltips open to the right.
- Add an area only when a real domain ships; the rail is not a launcher.

## Export and version history

- Export actions sit after Note information in the note menu (Export as Markdown…, Export as HTML…,
  Version history…), Export notebook… sits before Delete notebook, and Export all notes… is a
  command. Results and failures are a `.notice` with Dismiss; success stays quiet otherwise.
- Version history is an 880×640 `.dialog`: a 240px list (day labels in `--text-3`, rows with time,
  size and a one-line preview, selection as `--accent-soft` with a 2px accent edge) beside a
  read-only preview on `--bg-content` in the note typography. Restore is the primary button and
  stays disabled until an earlier version is selected.

## Note status

- A note has one optional status: Active, On Hold, Completed or Dropped (none by default). Each has a
  fixed glyph (`noteStatusIcons`: play, pause, check, x circles) and tone (`noteStatuses`: blue, gold,
  green, red), shared by every surface. It is app metadata and is never written into Markdown files.
- The sidebar's Status section follows Notebooks by default (before Tags and PDFs; untouched legacy
  defaults migrate once via `sidebarOrderVersion`, while saved custom orders stay intact) and
  renders as a single left-aligned row (`.side-status-row`) of icon-only `.side-row.is-status` buttons
  with bare toned glyphs, instant tooltips and optional inline counts; it hides and reorders like
  the other sections. A status page starts new notes with that status, like a tag page.
- The status chip is the first `.note-chips` item: a toned `.chip` (`.note-status`) when set, else a
  `.chip-add` "Status" ghost. It opens a native or `.menu` list of the four statuses with a check
  and, when set, Remove status. Note menus have no submenus, so the list menu shows four
  `Status: …` rows (checked group, choosing the checked one clears it) after Quick Access.
- Note list rows show a 12px toned status glyph before the title (after the pin), muted in the
  selected row of the active list. Android adds a Status page to the Notes browse menu with the four views and a
  Status row in the note actions menu that opens radio rows.
- Note list rows with checkboxes (checklist items and inline checkboxes) show task progress in
  the meta line after the date: a 28×4px `--fill-3` bar filled with `--accent` (`--success` once
  all are done) and "done of total". It follows typing once it pauses. Desktop only for now.

## Projects and tasks

- The Projects sidebar follows TickTick's order: Today (with its Overdue section), Next 7 Days,
  Inbox, Summary, Calendar, Habits and Activity, then All projects, the Projects section, Filters, Tags, then Completed and Trash.
  Android lists them in the Tasks browse menu. Next 7 Days runs through the sixth day
  ahead and repeats Overdue; later tasks stay in their project and in Calendar. Summary is read-only
  over the last 7 or 30 days. Trash rows only offer Restore, and the rail's Trash stays the notes one.
- Subtasks are one-line checklist items in the inspector's Subtasks section, between Reminders and
  Description, headed by a `.count` pill of done/total and a slim progress bar (`.subtasks-progress`).
  Rows are `--row` high with a 14px `.task-check` and an inline title that saves on blur or Return;
  done items are struck through in `--text-3`. The remove button appears on hover or focus (always
  on Android, where rows are 44px, unless its checkboxes are on the right). Below the list sits a seamless inline `+ Add subtask…` row
  (`.subtask-add`, borderless until focused on desktop; 44px bordered field on Android) whose
  leading 14px `Plus` icon aligns with the subtask checkboxes. Return keeps it open; pasting several
  lines adds one per line; Option+Up/Down reorders; Backspace in an empty item removes it. Task rows
  show a `ListChecks` "done/total" mark in the metadata (`--text-3` once all are done), and Board
  cards show a compact progress bar with "done/total". Subtasks never complete the task.
- Task tags are separate from note tags, but share `.chip` and `tagTone()`. Only tags in use are
  listed, in the `.side-tags` chips on desktop and the Tags page of the Tasks browse menu on Android; each opens
  a page grouped Overdue, To do, Completed, and a task added there starts with that tag. Task rows
  and Board cards show up to two tag chips and "+N"; calendar blocks show none. The desktop inspector's Tags
  row aligns with the other property controls and edits tags in place: Return, comma or space adds,
  Backspace on an empty field removes the last, and matching tags appear below while focused.
- Habits (`src/habits/*`, `src/styles/habits.css`) is a Projects page with a prominent primary
  "New habit" button (`CalendarSync` icon) and a daily progress strip in the header. A shared
  CSS Grid (`--habit-cols`) aligns the seven-day header—each day showing weekday, date, and a
  TickTick-style `DailyProgressRing` of total due habits completed that day—directly over bordered
  `.habit-card` rows (`--bg-control`), each showing a tinted habit badge, title, frequency and total
  check-ins, seven 24px day circles, and a Flame streak pill (`--warning` while active, `--text-4`
  at zero). Day circles use crisp `1.5px solid` borders (no inset shadow bevel) in the habit's
  notebook color at 48%, filled solid once done; off-days use a 1px dashed `--line-strong` ring;
  a note is a 7px `--text-2` dot at the corner. Clicking a day toggles it directly with no popup
  and selects that date in the inspector. The inspector (sharing the task inspector's resizable slot
  and saved width) shows a 2×2 stats grid (Monthly check-ins, Total check-ins, Monthly rate, Streak
  with Best), a bordered monthly calendar card, and an inline **Habit log** card whose textarea
  edits and auto-saves the selected day's note in place alongside past notes. Under 540px, day
  columns tighten to 32px and the streak column hides. Android keeps one
  grid: 54px rows with the name and streak, 22px circles, and today as an `--accent-soft` column with
  30px circles. Any of the seven days can be tapped, across its whole cell; a past day the habit wasn't
  due on is a dot. The habit page reuses the shared inspector body.
- Activity (`src/activity/*`, `src/styles/activity.css`) is a Projects page after Habits, opened
  from the Habits bar on Android, that shows streaks and a year of work. `TabChips` picks All,
  Notes, Tasks or Habits; a unified 4-column `--bg-control` KPI strip with `1px` dividers shows the current streak
  (a Flame in `--warning` while active, `--text-4` at zero), the longest streak, active days and
  the busiest day with uppercase micro-labels and bold `tabular-nums` values + `.kpi-unit` labels;
  below them is a 53-week grid,
  Monday first and ending with this week, with Mon/Wed/Fri and month labels and a Less-to-More legend.
  Days are the device's own calendar days. Cells are 9–14px, sized by the pane (narrower panes scroll
  sideways from the newest week, the weekday labels stay put) and are tints of `--success` at
  five levels, 0 being `--fill-2`: levels split the active days into quarters, and the busiest day is
  always the darkest. Today has a `--text-2` inset ring and the day being read an `--accent` outline.
  Cells are not buttons or tab stops: hovering (mouse), tapping, or arrow keys on the focused grid
  (←/→ a week, ↑/↓ a day, stopping at today) read a day out under the grid ("Nov 4 · 3 notes edited, 2
  tasks completed"), and that line is the only hint, so there are no per-cell tooltips and no 48px
  targets on Android. A streak counts consecutive active days; today extends it once something is done
  and never breaks it while the day is open. Sources: a note is active when its title or text changes
  (pinning, moving and trashing are not edits), a task when completed, a habit when checked off. Notes
  come from a native log (`note_activity`, one row per note per 15-minute slot, filled from created and
  updated times and kept versions when first created, kept after a note is deleted so streaks survive).
  It is per device like version history (an edit synced from another device is not replayed), and the
  browser preview falls back to each note's last update. The page reads the log when it opens and again after typing pauses.
- Filters are saved smart lists (desktop only, stored per device in `Appearance.taskFilters`). Rows
  use the `ListFilter` icon and an open-task count; their context menu edits, duplicates and
  deletes (with Undo). The dialog uses the project form grid with toggle chips (`.filter-option`,
  `aria-pressed`, selected as an `--accent` outline on `--accent-soft`; tag chips keep their tone
  until selected) and a live match count. A filter page groups like a tag page, and its header
  carries Edit and Delete icon buttons and a one-line summary of the conditions.
- Sidebar projects show a 17px progress ring in the project color (dashed while planned) and a
  6px dot when at risk (`--warning`) or overdue (`--danger`). Inactive projects sit under a
  collapsed "Other projects" row.
- Task checkboxes: empty for to do (tinted `--warning` for medium and `--danger` for high priority),
  half-filled with the accent for doing, accent-filled for done. Done and cancelled titles are struck
  through in `--text-3`. Completing a task with the checkbox draws the check (160ms, `motion.tick`)
  and holds the row for 320ms before it moves to Done; clicking again during the hold cancels
  (`useTaskToggle`). Reopening, the Space key and Animations off apply at once.
- In a project's task list, Today, Next 7 Days and Board, dragging a task past 6px lifts an
  elevated title-only `.task-drag-ghost` card that follows the pointer with a global `grabbing` cursor,
  edge auto-scrolling and Escape cancellation, leaving a recessed placeholder in place. The drop
  target is marked by a 2px accent line with a leading 8px hollow circle node. In project lists,
  tasks can be reordered within or dragged across status groups; in Today and Next 7 Days, tasks
  can be dragged between day sections (including empty days) to reschedule them. Any timeline or
  date update (by dragging or manual edit in the inspector or calendar) shows a bottom-left undo
  toaster. Drops, Option+Up/Down, completion and deletion slide the other rows into place in
  120ms (`motion.reorder`); a removed row fades and collapses.
- Task rows are `--task-row` (42px by default) with inset dividers and collapsible group headers (`--text-sm`) with pill counts; selection uses
  the notes-list treatment (`--accent-soft` with an accent hairline). Each desktop row separates its
  clickable main region (`.task-row-main`, spanning the title, subtle badges, and empty space up to
  the actions with `cursor: pointer`) from its right-aligned inline quick actions (`.task-row-actions`,
  which never open the detail sidebar): hovering reveals bordered quick-action buttons (`+` subtasks
  popover, `Tag` tags popover, `Pencil` inline title rename saving on Enter or blur and cancelling on
  Escape) beside interactive Date (`SmartDatePicker`), Priority (searchable flag picker with `⌘1`–`⌘3`
  / `⌘0`), and Status (searchable grouped pill picker) triggers. Due dates turn `--warning` within two
  days and `--danger` when late. Priority flags use `--tone-blue` (Low), `--warning` (Medium), and
  `--danger` (High).
- The desktop Today header shows a date pill, overdue pill, priority filter (`All` / `High priority`),
  and a compact daily progress strip. Desktop project headers show an inline health badge pill beside
  the title and a compact progress chip (`done/total done`) in the properties row alongside status,
  dates and linked notebook. Android's project page keeps its bar, which marks the elapsed share of
  the project's dates.
- Board columns are `--fill-1` panels (radius `--radius-lg`) with status dots in their headers,
  holding `--bg-control` cards bordered in `1px solid var(--line)` with mini subtask progress bars;
  the drop position is a 2px accent line, and the target column gets an accent inset outline.
  Timeline bars use the project color at 28% with the done share filled solid; today is a 1.5px
  `--danger` line.
- All projects shows a unified bordered 4-column KPI summary strip (Active projects, Needs attention,
  Open tasks, Completion) with `1px` dividers above a `Cards` / `Table` / `Timeline` `TabChips` switcher
  and `.panel-reveal` view transitions. Cards display ring, health badge,
  description, progress bar and dates; Table uses 38px rows with medium-weight headers, semibold
  project names, normal-weight cells, and sortable columns;
  Timeline sits inside a bordered `--bg-control` surface. Missing values render in `--text-4`.
- A task mention in a note is an inline chip with a `--line` outline: checkbox, title, and the
  task row metadata (timing with calendar icon and reminder bell, repeat, subtasks, priority, and
  tags). A missing or deleted task uses a dashed outline and muted text. Typing `@` at the start
  of a word opens a task picker built from the note-link menu rows; it shows nothing, rather than
  an empty state, when no task matches.
- Create task (formatting toolbar, Android formatting bar, ⌘⇧T) replaces selected text with a new
  Inbox task's mention, one task per selected line. A caret in a checklist item takes the whole
  item, which becomes a bullet so it doesn't show two checkboxes, and a ticked item starts done.
  Lines with images, mentions or inline checkboxes are left alone. The mention is the link back:
  the task's "Mentioned in" lists the note. Success is silent, as with autosave.
- `/task` opens a floating `.task-picker` popover at the caret reusing the shared smart-input field
  (`NewTaskForm`), defaulting to Inbox (`projectId: null`). Submitting replaces `/task` with a task
  mention followed by a space (matching `@` mentions); Escape dismisses without creating a task.
- The task detail panel is a compact, single-viewport inspector (no vertical scroll for typical
  tasks): its top bar holds an interactive project/Inbox selector pill (replacing a separate Project
  row) alongside Delete and Close. Below the checkbox and auto-sizing title sits a horizontal chip
  strip with a ClickUp-style fixed-width (`92px`) Status split pill (`[ STATUS | ▸ ]` advancing
  through `Won't do → To do → Doing → Done` with `Next status […]` tooltip and click-to-pick
  popover) plus a quick-complete `[ ✓ ]` button (turning solid `--success` on hover/done) and a
  Priority chip. Below
  that sits a unified bordered "When" card: its top row opens the global `SmartDatePicker`
  (two-column ClickUp-style popover with side-by-side `Start date` and `Due date` natural-language
  inputs, left-column quick presets `Today` / `Later` / `Tomorrow` / `This weekend` / `Next week` /
  `Next weekend` / `2 weeks` / `4 weeks` plus `Set Recurring`, and a right-column 6-week `DateCalendar`
  with vertical `Today` / `^` / `v` navigation, two-letter weekday headers, range highlight, and compact
  `Add time` / `At time` / `Range` 15-minute `TimeSelect` controls — always following system time with
  no time-zone picker), and its bottom row holds compact Repeat and Reminder chips
  (with a compact `Enable`/`Settings` warning pill when notifications are off). Description and
  Subtasks sit directly below, followed by a dedicated compact Tags bar above the footer (which
  pairs Created/Edited timestamps with a Mentions popover button). Its left edge is a pane resizer
  (280–560px, default 400px, always leaving the main view 360px); the width is saved.
- Task and project menus are Radix menus on every platform; destructive items use
  `.menu-item.is-danger`.
- New-task fields sit on an elevated `--bg-control` surface with a crisp `1px solid var(--line-strong)`
  border (no subpixel `0.5px` inset shadow), leading `Plus` icon, inline date pill, priority `Flag`
  toggle pill, and a compact primary `Add` button when text is entered. They share a date, time, tag
  and project smart input. Keep the native input and caret, mark accepted phrases with `--accent-soft`
  and `--accent-text`, and show the deadline or scheduled time beside a calendar button. Clicking the
  mark cancels recognition without deleting text. Typing `@` followed by a letter opens a `.menu`
  project picker (requiring a leading letter keeps `@2pm` and `@14:30` as times, and project names
  cannot start with a number); choosing a project removes the `@query` and shows a removable
  `--fill-1` project pill beside the date button. The popover embeds the shared calendar and uses
  shared fields, buttons and surface tokens; manual dates and times override recognition.
  See `documents/TASK_SMART_INPUT.md` for parsing, title and preference rules.

- Reminders are rows in the task inspector and task page: label, time in `--text-3`, and a remove
  button, with an "Add reminder" select below. Passed reminders use `--text-4`. Open tasks with a
  reminder still ahead show a 12px `--text-3` bell after their date; calendar blocks don't.
  Permission text appears only when notifications won't reach the person, and offers the one action
  that helps. Settings › Notifications always shows the status. See `documents/TASK_REMINDERS.md`.
  Recent reminders is a rail popover on desktop and a page opened from the Tasks browse menu on Android: title, then time and
  offset in `--text-3`. Its unread mark is an `--accent` dot, because red means a missed deadline.

- Calendar is a Projects pane with a sticky date header, scrollable all-day area and time grid.
  Today uses the accent, and the current time uses `--danger`. Hour lines are full `--line`,
  half-hour lines fainter. Task blocks are the project color at 16% on `--bg-content` with a 36%
  1px outline (`--text-3` for Inbox), a block's height is its true duration so it stays inside its
  cells, and its text is only the title and start time: one line under 40px, two lines above.
  Project, end time and offset stay in the tooltip and accessible name. Hover deepens the whole
  block's tint; resize edges show only a cursor. All-day work is one continuous bar with one
  checkbox. Deadline chips have no fill and a flag: `--warning` within two days,
  `--danger` and "Overdue" when late. A past unfinished block fades instead of turning red, since
  red means a missed deadline. Completed tasks use the usual strike-through. While dragging on the
  time grid or all-day row, an accent band with the task title shows where the block lands and the
  source dims to 40%. On Month and Multi-Week grids, only the floating title-only card glued to the
  pointer (at the exact grab point) and a soft highlight on the target day cell show while dragging
  (no full-cell accent border and no duplicate preview row shifting the grid); on drop, the task moves
  into that day and auto-sorts chronologically if it has a time. Use the shared task detail panel
  for exact date/time edits; its schedule fields save as you edit, with no Apply button, and wait
  until focus leaves before reporting a half-typed field. On desktop a new task opens a compact window
  centred on screen, with no dimming so its draft band stays in view: title, project and a summary
  of the time, with the full schedule fields behind "Edit time". A click elsewhere dismisses an untitled draft, but never a typed title;
  Escape and Cancel discard. On Android, the grid icon opens a menu with Agenda, Year, Month,
  Week, Multi-Day (2–14 days, 3 by default) and Day. The phone remembers its own view. Week
  and long Multi-Day ranges use columns at least 88px wide and scroll sideways. Day headings and
  Year's days and month names open that day or month. Month expands one week with a task list
  for the selected date. Year is two columns scrolling down
  in portrait and four in landscape, with fewer columns for large text. A new task is a bottom sheet (title, project, schedule fields,
  Cancel and Add task pinned below) that Android Back closes, and details use the existing task
  page. Touch gestures never take a swipe away from scrolling: resting a finger on an empty slot
  or all-day cell for 350ms (a short buzz) starts a range, and dragging sizes it, with the same
  accent band as desktop, then opens the draft sheet; a plain tap still adds a task at that
  time. Resting on a block picks it up: drag it to another time or day (the band shows where it
  lands, and the grid and Week scroll near their edges), or lift without moving to select it,
  which outlines it in `--accent` and shows round 40px grips on its top and bottom edges (the
  sides of an all-day bar) that resize it at once; a touch elsewhere deselects. The grid selects
  no text while this is on. The keys above work with a hardware keyboard.
  The toolbar is the top bar, with no empty pane bar above it. The time zone row shows only when
  the calendar's zone differs from the device's, or tasks fall outside the visible hours. The
  all-day "+" appears on hover or focus (always on Android). Overlapping blocks cascade: each is
  1.6 times its share of the column, the one under the pointer comes to the front, and a 6px gutter
  on the right keeps the cell clickable. In Week, a short overlapping block drops its time, and three
  or more drop the checkbox, so the room goes to the title. Keys: T today, ←/→ previous and next,
  D/1 Day, W/2 Week, M/3 Month, Y/4 Year, A/5 Agenda, N new task. They never apply while typing or
  in a dialog or menu, and arrows only apply in the calendar. Desktop chooses its range from one
  menu; Multi-Day (2–14) and Multi-Week (2–8) rows show their length, and − and + when highlighted
  (←/→ by keyboard), without closing the menu. Previous, Today and next are one joined control.
  Month and Multi-Week are rows of weeks where a day grows to fit its tasks, with no "+N more"; a
  timed task is one line that keeps its time when moved to another day. Year is always 4×3 and
  fits the pane, with a mark on days that have tasks. Agenda lists 30 days and lists a spanning
  task once. View options is a dialog. The range label opens a date popover, day headers and day
  numbers open that day, the view is remembered, and the time grid opens scrolled to the current
  time.
  A moved block keeps the point it was grabbed by, so changing only the day never changes the
  time. A click takes the start of its half-hour cell; drags snap to 15 minutes. Resizes stop at
  15 minutes, the grid scrolls at its edges during a gesture, and several-day all-day work stays
  all-day when dropped on the grid. A deadline chip
  dropped on the time grid schedules the task and keeps the deadline, or moves only the deadline
  if the task already has a work time or the drop is on the all-day row. Arrange tasks lists open
  work with no work time, including dated tasks.
- **Side-by-side task list and calendar split** (desktop only, `CalendarSplit.tsx`,
  `WorkspacePreferences.calendarSplit` / `calendarSplitWidth`): Project, Inbox, Today, Next 7 Days,
  Tag and Filter headers include a `CalendarDays` toggle (`aria-pressed`, `--accent-soft` when open)
  that opens a resizable compact `TaskCalendar` (`Day` by default, own saved view/span keys) beside
  the task list (`320–840px`, default `460px`, always leaving the task list `320px`; when narrower
  than `1320px`, the task detail inspector overlays the right edge). Its compact toolbar shows the
  date range, `+`, view switcher, joined `< Today >`, and `…` (`View options…`, `Hide calendar`).
  Pointer drags cross both panes seamlessly with a floating ghost, edge auto-scrolling and Escape
  cancellation: dragging a task from the list onto the calendar snaps to 15-minute slots (or all-day
  row / month cells) and saves via `saveTaskSchedule` with an Undo toast; dragging a calendar block
  onto Today / Next 7 Days reschedules it, onto a project / Inbox list moves/reorders it (updating
  project with Undo when crossing projects), and onto the transient dashed `"Drop here to unschedule"`
  banner (shown only while dragging a scheduled calendar task) clears its schedule with Undo.

## Writing surface

- Note typography is the user's: `--note-font`, `--title-font`, `--code-font`, `--note-size`,
  `--line-spacing`, `--paragraph-spacing`, `--list-item-spacing`, heading style variables, and
  `--writing-width` (percentage of the scroll pane). Defaults: system fonts, 15px, 1.6, and 8px
  between paragraphs. Enter starts a new paragraph and Shift+Enter a new line inside it, so
  paragraph spacing is what tells them apart.
- Above the title: a meta line with the edited date, word count, save problems, and (on desktop
  plain notes) a right-aligned `Ruler` handle (`NoteWidthRuler`) flush with the note's right edge.
  Dragging it horizontally adjusts `--writing-width` (40–100%, synced with Settings › Editor ›
  Writing width) while showing a vertical dotted accent guide from the icon to the bottom of the
  scroll pane and a live percentage readout; Escape cancels, arrow keys adjust by step, and
  double-clicking toggles between a comfortable ~720px reading measure and 100%. In split notes
  (`.editor-groups.is-split`), `.note-article` keeps a `min(100%, 600px)` floor so narrow split
  columns don't waste margin. The note title (`NoteTitleField`) is an auto-sizing wrapping
  `<textarea>` (`Enter` and `ArrowDown` on the last line focus the editor body; `ArrowUp` from the
  top line of the editor body returns focus to the end of the title). Below the title: notebook
  chips and the "Notebook" menu chip.
- External links (`https://`, `http://`, `mailto:`) in desktop native notes open directly on
  `⌘`/`Ctrl`-click (or plain click when read-only). Hovering or plain-clicking a link in desktop
  notes shows a compact `.link-popover` bar (`LinkPopover`) with Open, Copy, and (when editable)
  Edit and Remove actions.
- Clicking the empty space below the last line in `.note-scroll` focuses the editor at the end of
  the note. `Option+Up/Down` moves the current top-level block or list item up or down among its
  siblings while keeping the caret's relative position. Settings › Editor › Writing offers an
  optional **Typewriter scrolling** toggle (`Appearance.typewriterScroll`, desktop only) that keeps
  the active line centered vertically (~45% from top) while typing or navigating by keyboard.
- The formatting toolbar floats beside the selection (above it, or below near the top edge) and
  shows only while the editor has focus and a selection, or while one of its pickers is open.
  "Always show formatting toolbar" docks it at the bottom center. It is at most 460px wide;
  lower-priority tools move to its overflow menu.
- The floating formatting toolbar appears with a short 120ms fade and 2px movement toward
  its resting position. The docked toolbar stays steady, and selection movement, tool changes,
  and resizing never animate its position or size. Reduced motion and Animations off remove
  the effect.
- The editor's caret and selection are drawn by layers (`.writing-cursor-layer`,
  `.selection-highlight`); native selection paint stays transparent in editable notes.
- Native macOS dictation starts from the note toolbar's microphone in a floating bar docked
  where the formatting toolbar docks, centered on the editor pane (up to 640px, 20px radius,
  `--bg-elevated`). It is not modal, so the note stays editable, and it replaces the docked
  toolbar while open. Recording shows Cancel, the timer, a live level waveform (dots for silence,
  bars for speech, newest on the right), Stop and review, and the accent Insert button, which also
  stops and inserts directly. Review turns the same bar into a small auto-growing text box with
  Discard, Copy, Dictate more and Insert (Return inserts, Shift+Return adds a line). Text goes in
  at the note's cursor. The microphone button or shortcut starts and stops; Escape cancels.
  Model and language choices live only in Settings › Editor › Dictation.
- While dictation transcribes, a highlight sweeps across its status label (1.6s loop); without
  motion the label is plain `--text-2`. Copy changes to a check that fades in.
- Note information is a dialog from Note actions (a popup on Android) showing dates, length,
  notebooks and backlinks. Backlinks are `--row` rows with the title and a `--text-3` notebook.
- Find in note sits under the editor bar; the table of contents docks on the right or overlays
  when the pane is narrow. The TOC highlights the primary active section with an `--accent` left
  rule and `--accent-soft` tint, auto-scrolls the active row into view, and aligns clicked headings
  near the top of the reading pane (`24px` offset).
- Code blocks display a quiet language label (when non-plaintext) and a hover-revealed Copy button
  in the top-right corner. Longer notes (150+ words) show an estimated reading time beside the word
  count in `.note-meta`, and Focus mode softly dims `.note-meta` and `.note-chips` until hovered or
  focused.
- Top-level headings fold (`src/editor/headingFolds.ts`): a chevron in the left gutter
  (`--text-3`, accent on hover) shows on heading hover and stays, turned right, while folded.
  A fold hides the blocks up to the next heading of the same or a higher level. Folding is view
  state, remembered per note on the device; it never edits the note or its undo history. The
  caret skips folded sections, edits that land in one unfold it, find and the table of contents
  unfold what they navigate to, and Enter on a folded heading starts a new heading after it.
  Without hover (touch) the chevron is always shown at reduced opacity.
- Numbered headings show an automatic number (`1.`) in the accent color before the text, and
  the table of contents shows it too. Each level counts on its own and restarts under a higher
  heading. Clicking or right-clicking a heading number or numbered list marker opens a menu
  (`components/NumberingMenu.tsx`) to continue numbering, restart at `1.`, or set a custom
  starting value. The number is a widget, not text. Markdown notes can't store numbering.
- Desktop editable notes show a block handle beside the block under the pointer
  (`components/BlockHandle.tsx`, `src/editor/blocks.ts`): a 44×24 chip with the block's type
  icon and a grip, left of the fold chevron. Blocks are top-level nodes and every list item.
  Clicking opens the block menu: a turn-into grid (Text, H1–H4, numbered list or Number
  heading, bullet list, checklist, code block, quote, collapsible section), Align and Indent,
  Color Options, Cut, Copy, Delete and Insert Below. Dragging the grip past 6px moves the block
  instead, with a 2px accent line at the drop gap. While the menu is open or the block is
  being dragged, the block is shaded `--accent-soft` (view state, never saved). List items can land in any list, or become
  a one-item list between top-level blocks. Unsupported Lark actions (comments, translate,
  share, sub-docs, templates, block links) are left out until they exist.

## Behavior that must not regress

- Note list clicks open a replaceable preview tab (italic title); editing or double-clicking keeps
  it. Tabs can be pinned and reordered (drag after 6px, or Ctrl+Shift+Left/Right).
- Tab neighbors make room with a 120ms transform slide (`motion.reorder`). Drops, cancelled
  drags, keyboard moves and pin changes settle into their slots with the same short timing,
  without bounce or scaling. Dragged tabs follow the pointer directly; tab gaps and pinned
  group boundaries stay intact. Reduced motion and Animations off disable these slides.
- The sidebar view, pane widths, list mode, sorting, tabs, contents width and task detail width
  are workspace preferences restored on launch.
- Autosave is silent; failures, conflicts and preview-only storage are always visible.
- Command palette: Cmd/Ctrl+P finds notes, projects and tasks (titles first, then task and project
  descriptions), Tab toggles note text, `>` for commands, Cmd/Ctrl+Enter opens a note in a new
  tab. Trash and deleted work are excluded.
- Search syntax (`search/query.ts`) is shared by the palette, the note-list filter and Android
  search: words are ANDed; `"a phrase"`, `-word`, `title:`, `body:`, `book:` (includes
  sub-notebooks), `tag:` and `status:` (`none`, or a prefix such as `on`) narrow the notes. An
  unknown `word:` is plain text and a qualifier with no value yet is ignored. Qualifiers other
  than `title:` apply to notes only, so they hide projects and tasks. Note text needs a word to
  mark; a filter-only query lists notes under Titles. The hint lives in the empty note-text state.
- Note text search in the desktop and Android apps first asks the native trigram index
  (`search_note_ids`, via `useSearchCandidates`) which notes can match, then reads, parses and
  verifies only those. Notes with unsaved edits, conflicts or a linked file are always read, and
  the scan falls back to every note without the index, for words under 3 characters, or on error.
  Nothing is read until the first index answer, so a search never begins with a full scan.
- Reduced motion and the Animations setting disable transitions (`:root[data-motion='off']`).
- Pin and unpin use a brief list reorder only when the note's old and new rows are fully
  visible and at most 240px apart. Offscreen moves and removal from Pinned notes are immediate;
  pinning keeps the existing list order rules and separate Pinned notes view.
- Showing or hiding the sidebar, notes list or focus mode never animates grid columns. The grid
  snaps to its final columns and panes slide with transforms (`src/layoutMotion.ts`), so the
  editor lays out its text once, not on every frame.
- Panes scroll natively; the page itself never scrolls.

## Android

### Task status in the native apps

- In dropdowns and context menus, color only the status icon. Use neutral labels,
  the standard selection check and a full clickable row. To do has a grey dotted ring,
  Doing a blue play circle, Done a green check circle and Won't do a red X circle.
- In task details, board column headings and other standalone status labels, use a
  matching colored icon and label on a 13% tinted badge. Adapt the ink for dark mode.
- In compact spaces such as task checkboxes, suggestions and mentions, use just
  the symbol on its tint. A small flag keeps priority separate.
  Keep subtask checkboxes and note and project statuses independent.
- Both boards keep three columns. Won't do stays in Done with its own badge.
  Exclude it from progress, reminders, active lists and the calendar. Keep it findable
  in the project or Inbox, in search and in Android's All list.

### Native Android preview

The [phone prototype](documents/stash-2/phone.html) and the
[native Android plan](documents/NATIVE_ANDROID_IMPLEMENTATION_PLAN.md) guide the app in
`android/`. Use the bundled Inter through `StashType` for interface text. Keep Figtree
for the note title and the editor's Sans option. Preserve the reader's font, size and line spacing.

- Use `StashSize`, `StashShape` and `StashType` for shared controls. Keep 48 dp
  minimum targets, 18 dp page insets, 14 dp field insets and 14 dp control corners.
  Primary form actions start at 50 dp high. Keep the 26 dp top corners on sheets.
  Use 22 dp toolbar icons, 20 dp menu icons and 18 dp disclosure arrows.
- Use `MenuRow` for single choices in popups, sheets and inline suggestions.
  Allow the 48 dp row to grow when text wraps. Use 12 dp side padding, icon gaps
  and row corners, 24 dp thumbnails and 18 dp popup corners. Checked choices use
  bold 16 sp labels with a checkmark. Other labels use medium 16 sp. Keep locations
  and other details at 14 sp regular. Leave tile actions and the short keyboard
  layout free to wrap or scroll.
- Use 16 sp regular for standard fields and 18 sp for Home and global search.
  Use 16 sp semibold for search result titles, with 14 sp supporting text.
  Simple results use 40 dp thumbnails and at least 58 dp height. Keep preview
  rows and compact lists sized for their content. Use 14 sp regular for muted
  property labels, empty values and form messages, and 16 sp medium for set values.
  Page and sheet headings use 19 sp bold, with 17 sp bold for sections inside
  detail views. Keep the full page title, Home greeting and card headings distinct.
- Keep Home, Notes, Tasks, Calendar and Habits in that order. Find Projects inside Tasks.
  Project pages keep the tabs. Switching tabs keeps each tab's place. Tapping the current
  tab again returns from a project or scrolls a list to the top. Hide the tabs for a note,
  task, habit detail, search, settings or PDF reader. Let the keyboard cover and uncover
  the tabs in place, with no second animation. Hide the tabs from accessibility while
  covered and hide them for a floating keyboard too. Keep them above the narrow control
  strip that can appear with a hardware keyboard.
- Slide the active icon background, pill or underline to its measured bounds in 200 ms
  with `cubic-bezier(.23, 1, .32, 1)`. Fade new tab content in from 4 dp below over
  300 ms. Other page changes fade in place over 220 ms. Keep the 280 ms note cover
  transition. Skip these effects when Animations is off or Android disables animations.
- Use wave covers for notebooks, a horizontal notebook strip and two columns of covers on
  phones. List rows share a thumbnail, title, preview and notebook badge. At large text
  sizes move the badge under the preview. Keep counts and Compact spacing optional.
- Keep press feedback. Open long-press menus near the finger, above or below it where
  there is room. For a button, keyboard or accessibility action, anchor the menu to the
  control. Show frequent actions in a short row of tiles and wrap them when text needs
  more space. Keep destructive actions separate.
  With TalkBack, keep swipe focus inside the open menu and leave the keyboard
  attached to the field being edited. Announce each action, date or task once.
  Reserve the selected state for controls that have a selection.
- Open notebook, project, filter and habit forms in bottom sheets with Name ready for
  typing. Drag the header down to dismiss. A tap on the handle keeps the draft open.
  Sheets and short messages rise 60 dp in 240 ms and 200 ms respectively. Respect both
  the app and system animation settings. Keep Undo clear of the floating Add button.
  Leave the page and Add button in place behind a sheet. Move the sheet with its
  keyboard. Returning from the date picker keeps the field the user was editing.
- Quick Add and Move offer Inbox, projects and notebooks in that order. Indent child
  notebooks and show their parent in inline suggestions. A task uses its own notebook
  badge or inherits one from its project. An undated task without a project stays
  visible in Inbox even when assigned directly to a notebook.
- In Month, a task below the selected week can be dragged to another day in that week.
  Keep its time and offer Undo. Holding without dragging opens the task menu.
- Put status, edit time, word count and tags under the note title. The formatting bar sits
  above the keyboard with 44 dp controls and follows it as it opens and closes. In
  short layouts, reduce the padding and move the header away with the keyboard. Paragraph
  spacing belongs above the next line so the cursor ends where the Android drag handle
  starts. Keep room for the handle when bringing the cursor into view. If opening
  or closing the keyboard scrolls the text, show the handle at the new cursor
  position when the motion ends. Keep selection handles and dragging available.
- In the editor, **Link to a note** opens a sheet and waits for a choice before editing
  the text. Keep inline suggestions for people who type `[[` themselves.
- Keep PDF pages in a continuous vertical scroll with shared zoom and sideways movement.
  The title opens page controls. The quote action stays within reach over the document.

### Current Tauri app

Android uses the same tokens, color roles, accent and color mode, at touch size.
`src/mobile/index.css` loads the shared stylesheets (all but the sidebar and command palette),
then `src/mobile/mobile.css`, `month.css` and `popup.css` for touch sizes and mobile layouts.
Use the shared color tokens.

- **Touch tokens** on `html[data-platform='mobile']` set `--text-md` to 16, `--text-sm` to 14,
  `--text-lg` to 18, `--bar` to 56, `--row` to 48, `--control` to 40, `--control-sm` to 34,
  `--icon` to 22, `--target` to 44 and `--radius-sheet` to 24. Use a 2-unit stroke on the existing
  24-unit icon grid. Use 16px for primary text inputs and 14px for the secondary task description.
- **Targets** are 44px for bar buttons and 48px for sheet rows. Buttons, switches, swatches and
  task checkboxes can draw smaller and extend the hit area with a transparent `::before`.
- **Feedback** uses `:active` fills on touch screens. Keep focus rings for keyboard navigation.
  The active tab slides into place and fills its icon. Page changes follow tab order or navigation
  depth. Use `motion.tab` (200ms), `motion.panel` (220ms), `motion.row` (180ms) for calendar
  periods and list changes, and `motion.press` (160ms) for tap feedback. Keep the editor and
  scrollers mounted. The app's Animations switch and system reduced motion both disable effects.
- **App bar** uses a 20px title. Tap a title with
  a chevron to browse. Detail pages have a Back button. A note shows only Back and Note actions.
- **Bottom tabs** (`.mobile-tabs`) show Notes, Tasks, Calendar and Habits. Each tab in the 58px bar
  has a 21px icon over an 11px label. The current page has a filled icon on `--accent-soft` and a
  bold label. Landscape puts the icon and label on one 44px line. Hide tabs below 300px high, in a
  note, a task, a PDF and while the keyboard is open. Each tab keeps its own stack
  (`navigation.ts`). Tapping the current tab goes to its list, then its first page (All notes,
  Today). Back closes the keyboard, open pickers and sheets first. From a tab's list it goes to
  Notes, then leaves the app. Links open on top of the current tab. Reminders open in Tasks.
- **Browse menus** use one column throughout. The main lists come first, followed by notebooks
  or projects, then More, with Sync and Settings at the bottom. Tags, Status, PDFs and Filters
  open inside the menu. Keep notebook colors and the user's note count setting.
- **Popups** (`MobilePopup`) open next to the tapped button or held row. Use them for list
  navigation, calendar views and actions, priority, status, moving a task and other short choices.
  Keep 10px clear at the screen edges. Use `--bg-elevated-solid`, a hairline, `--shadow-pop`
  and 14px corners, with no dimmer. Simple choices start at 156px wide with 36px rows,
  17px icons and 14px text. Let longer labels wrap. Show the chosen value with an
  accent and check. Open from the control with a short scale and fade. A tap outside or Back
  dismisses the menu. Note actions start with four icon tiles.
- **Create** uses one labeled action beside the illustration and text on an empty page. Once the
  collection has items, use a 46px rounded square plus button above the tabs. Reserve enough room
  for the last row to scroll past it. Omit it from read-only lists such as Trash and Completed.
- **Add task** uses the same sheet from a list, the note toolbar and `/task`. The native input
  and its visible text layer share a centered line and the same font. Start at 44px high and
  let the field grow with the system text size. Keep recognized words on the baseline. Put the
  close action beside the title and keep the sheet heading available to screen readers. Leave
  a borderless line below the title for a multiline description. Show the hint only on focus.
  Save it as task Notes. The calendar draft uses the same field. In quick entry, keep the date,
  flag, tag shortcut (when smart input is on), project and send action in one 44px toolbar.
  Aim for 116px total at the default text size. Priority and project menus keep the keyboard
  open. On very short screens, show the choices in a horizontal row.
  When opening from a list or calendar on Android, focus immediately and use the keyboard
  position to reveal the form. Keep the page and Add button behind it stationary until the
  keyboard closes. Allow entry with a physical keyboard too.
  Close after saving without a success message. Keep the draft open on failure.
  From a note, creating a task
  inserts one reference at the saved selection.
- **Notes list** rows are 52px or 68px with a preview. Keep the virtual list estimates in sync.
  In All notes the notebook icon and name
  sit on the title line; a note with no notebook shows only a muted icon. Rows have no visible
  actions button: long-press opens note actions, and a button that stays hidden until focused
  gives keyboards and screen readers the same route.
- **Bottom sheets** are for forms such as Add task, date and time, project dates and scheduling
  a new task from the calendar. Use `--bg-elevated-solid`, `--shadow-pop`, 24px top corners
  and 22px icons. Center at up to 560px wide. Move the sheet with the keyboard and extend its
  surface behind it so no gap appears while the WebView resizes. Swipe down from
  the header to dismiss. A 30% drag or downward flick dismisses in
  160ms. A shorter drag settles back in 200ms. The sheet body scrolls independently.
- **Dialogs** keep the footer visible above the keyboard and let the fields scroll. Very short
  screens scroll the whole form. The notebook icon picker fits six columns of 44px rows and
  keeps the matches visible when the keyboard opens.
- **Note:** the formatting bar shows only while the note body is being edited (`data-writing`) and
  hides when the keyboard closes. It floats above the keyboard on `--bg-elevated-solid` (no blur, so
  the writing-tools sheet inside it isn't clipped) and scrolls sideways. The table of contents
  is an overlay panel. Mobile keeps the native caret and selection.
- **Projects** are a stack of pages: project list, project page, task page. The Tasks
  browse menu lists them. Task rows start at 46px. Use a 14px title, a single-line preview
  for nonempty descriptions and 12px metadata. Match these in the calendar day list.
  Date groups show a count. Today shows the weekday and date. Avoid repeating the group date on
  each task. The 18px checkbox takes taps across the 44px target, as does the small checkbox in a
  task mention. Its border shows High and Medium priority. Checkboxes on task
  rows, the task title and subtasks sit at the right edge, in thumb reach; Settings → Appearance →
  Checkbox side moves them left. On the right, a subtask's Remove button shows only while it is edited. Rows have no
  visible actions button: a long press opens task actions, and a button that stays hidden until
  focused gives keyboards and screen readers the same route. A project's name is in the app bar with
  a List/Board button; under it one line (status, dates, health, tasks done) opens the project menu,
  over a 2px progress line. Undo sits clear of the keyboard and Add button. It stays for six
  seconds or while focused. Task and habit pages end with the `Created · Edited` / `Started` line. The desktop resizable inspector has no
  phone counterpart.
- **Task page** keeps one completion checkbox beside the title. Below it, align the icon and label
  for Status, Priority, Date, Repeat, Reminders and Tags with a shared column of values. Tapping either
  the label or value opens the field. Dim the value briefly on press. Keep its full touch area
  transparent even while the picker is open. The status badge has a separate 32px arrow segment with a
  44px target for advancing. Keep Date as one field, with an independent deadline beneath it only
  when present. Show selected tags as colored chips. Their popup offers existing tags, removal and
  a preview of the normalized tag name before creation. Prefer the space above the field so
  the input stays in place as the keyboard opens and matches change. On a short landscape
  screen put suggestions beside the input above the keyboard.
  Stack labels above values when large system text leaves too little space. Follow with Subtasks
  and Notes. The project's name in the app bar opens Move to project.
- **Date & time sheet** (`WhenSheet.tsx`) is the phone counterpart of `SmartDatePicker` and shares
  its quick picks (`datePresets`), repeat rules and store actions: Start and Due fields, a typed
  date, quick picks, the calendar, then Time, Repeat and Reminders rows. Those open pages inside
  the same sheet, whose back arrow and Android Back return to the first page; from the task's own
  buttons they open directly, and Back closes. Edits save at once, so the header has Done, not a
  cross. Controls are 36px, fields and rows 42px. Times are wheels whose middle row is the value,
  each with the shared `TimeSelect` for keyboards and screen readers. A deadline kept apart from
  the work time has its own button, and the sheet says before a new date replaces it. Project dates
  still use fields as rows over one inline calendar, not the native date input.
- **Task lists and boards:**
  The Tasks browse menu opens Today, Next 7 Days, Summary, Completed and Trash, which use the same task
  rows with the project name; Trash rows have only Restore.
  The project list switches to a Timeline that opens on today and scrolls sideways with names pinned,
  and a project
  to Board: snap-scrolling status columns of task rows. Holding a card for 350ms lifts it (a short
  buzz, `--shadow-pop`, the target column outlined in `--accent`, a 2px accent line for the gap)
  and it follows the finger across columns; the board and page scroll near their edges and the
  board stops snapping meanwhile. A finger that moves before the hold ends is a scroll, so
  nothing takes touches away from scrolling; a mouse drags past 6px at once. Releasing sets the
  column's status and the order, as the desktop board does; the Status menu and Move up and
  Move down remain for keyboards and screen readers. Rows in a project's list lift the same way to
  reorder within their status group. A row or card held and let go in place opens its actions.
  Task actions opened from a project's
  list or board add Move up and Move down within the task's status group (the menu stays open,
  and the ends are disabled); the smart lists, ordered by date, omit them. New tasks come from
  the + button.
  Saved task filters sit on the browse menu's Filters page and open as a task list with
  the one-line description under the bar. The filter menu offers Edit, Duplicate and Delete with
  Undo. New and Edit reuse the desktop dialog with 32px option chips.
- **Calendar** shows the period title, a grid icon for views and a three-dot actions menu.
  The actions menu offers Go to a date, Arrange tasks and View options. Previous, Today and
  Next sit in that menu in Month and whenever the title needs the extra space. Other views
  show them in the bar when they fit. Day uses a 64px week strip (36px in landscape). Keep complete rows in the all-day area with space below for the first
  visible hour. Keep the chosen date visible on rotation, view change and Today. Close Arrange
  tasks from its header or with Back. Below 900px, multi-day blocks use up to two lines for
  the name and open the task on tap. Agenda and calendar blocks with room for a checkbox
  respect the Checkbox side setting.
- **Month** fits seven columns across on a lightly tinted surface. Keep project-colored previews
  on one line, clip at the edge and show a count when more tasks are hidden. Tapping a date or
  preview moves its week to the top and highlights the chosen column. The list below scrolls
  independently. Use Today's task rows and dividers, with checkboxes on the right by default
  or on the left when selected in Appearance. Show full titles, project names, dates and times.
  Move Add task to the top bar while the list is open to keep every checkbox in reach.
  It starts on the selected date. Back from a task returns to this list and its scroll position. Back or
  tapping the selected date again restores the month. Swipe across the grid to change months
  or across the expanded week to change weeks. A long press still starts a drag.
- **PDFs** are a page of the Notes browse menu and a reader page: the shared reader under the app bar. Its notes button
  opens the companion note as an ordinary note page instead of a paired pane. Its top bar is 44px; page and
  zoom controls take two rows, or one from 640px wide.
- **Drawings** open on tap in a full-screen dialog with Excalidraw's touch interface.
- **Settings** are pages with the desktop Settings content and groups, minus desktop-only items
  (translucent sidebar, writing width, formatting toolbar, cursor drawing, shortcuts). Sliders
  stack under their label. Short choices use `MobileSelect` with a popup, a checkmark and up to
  two lines for the current value. Shared forms use `ChoiceField` to keep the desktop selector.
  Use one centered 18px chevron inset 9px from the edge. Long lists scroll the checked row into
  view after positioning, including when the keyboard resizes the viewport. Defaults includes
  task date recognition and whether to keep date words.
- **Wide screens** (landscape phones, tablets) use the same pages, not split panes. Settings, task and
  habit pages keep a 640px column; lists, boards and notes use the full width.
- Keep the safe area and the visual viewport variables (`--mobile-height`, `--mobile-top`,
  `--mobile-bottom`). A landscape keyboard can leave only 127px. Move the note controls to
  the sides and put the calendar draft actions next to the fields. Keep the task input, chips
  and submit action in view.

## Native macOS app

The Swift app in `macos/` follows its own design, `documents/stash-2/index.html`, not the sections above.
Use the prototype as a visual reference. The existing Stash app and backend define feature
behavior, document formats and storage rules. Keep intentional improvements in the native app.

- **Interface text** uses the bundled Inter through `.interface(size:weight:)` in
  SwiftUI and AppKit. Keep system symbols in their native font. The editor controls
  note titles, body text and code separately through `Theme.font`.
- **Text hierarchy** follows the role of each label. Use `InterfaceType` for shared
  styles. Standard fields use 15 pt regular. Keep the larger Home and global search
  fields. Their results use 15 pt medium titles and 13 pt regular supporting text,
  including locations and match counts. Reserve 12 pt for compact details such as
  time zone offsets. Use 14 pt regular for empty results, hints and errors.
  Property labels use 14 pt regular in secondary ink. Give set values more emphasis
  with 15 pt medium or the existing compact pill style. Use 13 pt semibold for overdue counts.
- **Headings** use 17 pt bold for side panel sections and 19 pt bold for page sections.
  Use 15 pt semibold for document bar titles and project names in lists, and 22 pt
  heavy for note and project card titles. Mini calendars use 12 pt medium weekdays
  and 14 pt medium dates, with bold for today and the chosen day.
- **Theme** in Settings › Appearance offers Auto, Light, Dark and Paper. Paper uses
  the shared sepia mode with cream pages, brown ink and lighter floating panels.
  It starts with Coral and Georgia for note titles and text. Remember its accent
  and note font separately. Keep code monospaced and preserve authored colors.
- **Shortcuts** in Settings show the current Mac key symbols. Editable combinations
  use a raised button. Fixed shortcuts use a plain label. Keep the action names and
  bindings in `MacCommand` so menus, help text and Settings show the same keys.
  Explain conflicts in the recorder and leave the original key in place until a
  valid shortcut is entered. Esc cancels recording.
- **Cursors** show a pointing hand for enabled actions, an arrow for disabled controls
  and an I-beam for text. In notes, use the hand only where the current click will
  act, including Command-click links and tags. Use an open hand for drag handles,
  board cards and movable calendar items, then a closed hand while moving them.
  Use a crosshair for selecting a calendar range and resize cursors for edges and dividers.
- **Scrollbars** use a rounded 4 pt thumb in the prototype’s strong fill (light `#e7e7ea`, dark
  `#2b2b2f`) on a transparent track. The permanent track is 10 pt wide, with 3 pt on each
  side of the thumb. All vertical and horizontal scroll views reserve only this track size.
  Keep page margins separate. The track replaces the trailing inset in compact lists. Keep
  native overlays and intentionally hidden indicators. Use `StashScrollView` in SwiftUI
  and `useStashScrollbars()` in AppKit.
- **Notes, the PDF library and project cards** use a centered page up to 1120 pt wide, including the
  32 pt side margins. Project tables and timelines can use 1364 pt. Offer a direct
  action for an empty library or a filter with no results when one is available.
- **Notebook navigation** uses the current name as a heading and opens the searchable
  tree from it. Underline the top notebook on the cover strip. Show the path back
  for deeper levels and a scrollable row for “All of” and children. At a leaf, keep
  the siblings visible. Provide edge arrows for overflow and full names on hover.
- **Linked folders** use a folder link icon beside the notebook name. Put Link Folder
  and PDFs after New, beside Trash. Show the selected path and refresh action under the
  notebook strip. Confirm the location and file count before linking and explain what
  happens to the original files before converting. Keep Both preserves a separate draft.
- **Writing** keeps the system caret at the same height and baseline on an empty line and
  after its first letter. Show edited time, settled word count and note tags below the title.
  Count words after typing pauses. Show reading time from 150 words, at 225 words per minute.
- **Editor controls** include the floating dock, a toolbar for selected text, and a block
  handle in the left margin. Keep the handle clear of the text. In narrow panes, group
  commands into menus. The slash picker uses 32 pt rows and opens on the side of the caret
  with enough room. Keep typing focus in the editor while filtering commands. Keep the
  typing line and menus above the dock. Reposition controls on scroll and resize, and
  dismiss suggestions when their line scrolls out of view.
- **Heading folds** use a chevron between the handle and the heading. Show it on hover
  and keep it visible while folded. Remember folds locally per note. Find and the outline
  reveal hidden matches. Folding leaves the document and its undo history unchanged.
- **Code blocks** show a language label and a Copy button on hover. Choose the language
  from the block menu. Highlight supported languages locally. Keep Mermaid as plain code.
- **Existing drawings** display their saved PNG when it matches the current revision.
  Otherwise show “Drawing preview unavailable”. Keep the scene unchanged and read-only.
- **Task mentions** use the same task IDs and fallback titles as the existing app. Use
  `@` to link, `/task` to compose, and ⇧⌘T to turn eligible text into Inbox tasks.
  The checkbox updates the task. The title opens it.
- **Dictation** uses the shared local speech engine. Download a model only on request.
  Review the transcript before inserting at the current caret, preserving selected text.

- **Icons** use the prototype's Lucide shapes in `Resources/icons.json`. Use `IconSize`
  for 18 pt toolbar and Settings icons, 16 pt menu and compact task actions, 15 pt pill
  icons and form or submenu arrows, 14 pt chip icons and 13 pt pill arrows. Use a stroke
  of 2 in 24ths for standard icons and menu checks. Add new shapes to the same file.
- **Spacing** comes from `Spacing` in `Parts/Style.swift`. Leave 10 pt between page
  header controls, 8 pt between filter pills and 6 pt between a pill icon and text.
  Use 18 pt side insets in detail panels and 6 pt between toolbar icons. Leave 4 pt
  between Find actions. Place note and PDF docks 22 pt above the bottom edge.
- **Forms** start with 18 pt above the heading and 12 pt before the name field.
  Use 12 pt horizontal padding in text fields and 14 pt in action buttons.
  Use `CornerRadius` for 9 pt fields, 10 pt buttons and list highlights, 12 pt
  habit tiles and 14 pt creation forms. Keep larger covers and Home controls distinct.
- **Outlines** on focused fields and selected items use 1 pt of the theme's ink at 50% opacity.
  Draw field outlines inside the existing corners, without a gap. Tab and Shift+Tab give fields
  a stronger 2 pt accent outline until a click or focus change. Keep whole-point widths for clean
  corners on 1x screens. Draw thin capsules as two filled shapes.
- **Controls** use 38 pt form fields, 36 pt action buttons and 36 pt square toolbar buttons.
  Use the same hover background for More and other toolbar icons. Disabled custom buttons
  use 40% opacity and skip hover feedback. Keep the 62 pt Home input, 60 pt global search
  header, 42 pt search results and 48 pt collapsed task composer.
- **Navigation motion** slides and resizes the selected highlight over 200 ms with
  `cubic-bezier(.23, 1, .32, 1)`. Tab content fades in from 4 pt below over 300 ms.
  Pages and open documents fade in place over 220 ms. Keep the controls interactive
  and their hit areas fixed. Skip these effects with Motion off or Reduce Motion on.
- **Document tabs** share one 34 pt row for PDFs and notes. Show the close button on
  the active tab and on hover. Use a 36 pt linked-note row with a 24 pt thumbnail and
  15 pt medium text for Linked from and Mentioned in.
- **Task details** show one row per property: icon, grey label, value, with a grey "None" when it is empty.
  The header has Mark done on the left and Copy task link, Delete and Close on the right.
  Close with X or Escape. Return adds a line to the description. The Status label and value
  open the status menu. The arrow advances one stage and stops at Done. The adjacent check
  turns green on hover and completes the task or reopens it when done. **Won't do**
  uses a red X circle and a struck-through title in lists and cards.
  Reopen or the status arrow returns it to To do. Below Subtasks,
  keep Mentioned in visible even when empty. Each note uses a 24 pt thumbnail and its title.
- **Project boards** keep three columns, To do, Doing and Done. Show cancelled cards
  with a Won't do label in Done and leave them out of progress. While dragging, leave
  a placeholder and mark the exact gap with a 2 pt accent line and an 8 pt circle.
  Use the same gap for a task dragged in from the calendar. Scroll near the edges,
  keep the selected column visible when details open, and let Escape cancel the move.
  Option + Up or Down moves a focused card within its column.
- **PDFs** open from Notes or filename matches in Search in a separate reader tab.
  Offer Import PDF in New and Search alongside ⌘O. Keep paper colors unchanged.
  Use one draggable 56 pt header with Back and Contents on the left, a centered
  filename and Note beside and Focus controls on the right. Keep the shared tab
  row when several tabs are open. Put page navigation, zoom, find, reference and
  quote actions in a floating dock above the bottom edge of the PDF pane. Leave
  enough room to scroll the last line clear of the dock. Use document bookmarks
  for Contents, falling back to page numbers. Float the list over narrow panes.
  The paired workspace starts at 60% PDF and 40% note, with an 8 pt divider and 360 pt minimum
  on each side. Below 728 pt, switch between PDF and Notes without losing either pane.
  Keep the capture confirmation clear of the writing dock. Focus mode retains both panes.
- **Calendar** shows Day, Week and Month as tabs where they fit. The adjacent menu
  includes Year, Agenda and custom day and week counts. In narrow panes, keep all
  views in one menu. The date heading opens a date picker. Today brings the current
  date and time back into view. The scheduling tray shares the task detail panel's
  356 pt width, including the divider, so opening and closing a task keeps the
  calendar grid in place. The tray opens with a six-week mini calendar.
  Click the month heading to switch between the full month and
  the selected week. Under Unscheduled, use flat draggable rows with thin dividers
  and up to two lines for the title. Show the deadline and project name with a
  colored dot below the title. The + button opens Add to Inbox in a wider popover
  without moving the list. The task sidebar replaces the tray or floats on the
  right in a narrow window.
  Year and Agenda use the available width without the tray.
  Show all-day work as one bar across the visible dates in the time grid. A work
  block and a deadline can belong to the same task. Show a separate deadline with
  a flag when it falls outside the work period. Give the title first claim on space,
  show the time range when it fits, and keep the full title and schedule available
  on hover. Dragging empty space previews a range. Dragging either end of a range
  resizes it. Month shows up to three tasks and a link to the rest.
- **Calendar beside tasks** opens in Day view from an open task list or project.
  Remember its own view, range length and width. Start at 460 pt and allow 320 to
  840 pt, leaving at least 320 pt for tasks and 8 pt for the divider. Below 1320 pt
  the task sidebar floats over the calendar. Switch narrow task tabs to a list
  picker and keep the add-filter button available. Keep the date, add button and
  options above the range and navigation controls. In wide date ranges scroll
  the columns horizontally with hour labels fixed at the left. Keep the list draft
  when the calendar opens, closes or resizes. Show the unschedule target only
  while dragging a scheduled task from the calendar.
- **Calendar options** share one display clock and visible hour range across both
  calendars and Settings. Show the city when the selected zone differs from this
  Mac. Keep tasks outside the range accessible from a count above the grid with a
  Show all hours action. Leave all-day dates, separate deadlines and existing
  reminders unchanged when the display clock changes.
- **Date pickers** follow the Calendar week start, including weekday buttons in
  repeat rules. Changing the display order leaves the saved weekdays unchanged.
  In a standalone picker, arrows move the highlight, Return chooses the date and
  Escape closes the picker without changing the form.
- **Saved filters** use the same 344 pt card for creating and editing. Keep the
  add button visible when task tabs scroll. Show the live match count next to the
  title. Project, Priority, Due and Tag allow multiple selections. Keep these menus
  open while choosing values. Any clears that rule. Show selects one task state.
- **New project, Edit project and New habit** open in a 344 pt card below the button that was
  clicked. Keep the page visible at normal brightness. Use a 19 pt heading, a
  focused name field, 38 pt controls with aligned labels and a full-width action.
  Return in the name field saves a valid draft. Escape or an outside click cancels.
  Keep the whole form in the window when expanding options or resizing.
  Projects show Notebook, Ends and a multiline description. Options reveals status,
  start date and color. Select the existing project name when editing. Only the interactive
  project status badge shows a chevron and a hover outline. Habits show Starts and Repeat
  with a separate Color control.
- **Projects** starts with active and planned projects. The scope and sort carry across
  Cards, Table and Timeline. Summary totals always cover all projects.
- **Habits** shows daily progress in the seven column headers. Keep weekly goals in their
  own rows. The rings use the accent color and a text description of the count.
- **Note header** uses one draggable 56 pt title bar. Reserve the window controls on the
  left, followed by Back and the list toggle. Center the notebook pill and status badge
  in the window. Use a 22 pt wave cover, name and chevron in the pill and the status
  icon beside the status name. Keep the status badge 25 pt high with the same 32 pt click
  area as the notebook pill. Keep actions on the right and tabs below the bar.
- **Notebook pickers** share a collapsible tree with standard 32 pt menu rows, 22 pt wave covers
  seeded by notebook ID, disclosure arrows, connecting lines and a trailing checkmark.
  Typing reveals search across all eligible branches. Show the parent path beside
  results. Escape clears search before closing. The native Move to menu opens this
  same picker. Preserve the destination restrictions for linked files.
- **New notebook** opens below New without dimming the window. The 344 pt popover
  includes a focused name field, nine colors, the Inside picker, a full-width primary
  action and Link a Markdown folder. Default to the selected regular notebook, even
  several levels down. Creating a linked subfolder keeps its parent fixed.
- **Edit notebook** uses the same popover under the Notes header. Select the name
  on open, keep color and Delete available, and preserve the existing parent.
  Linked folders keep their separate file actions.
- **Popovers** follow the Stash 2 prototype. Open over 160 ms from 40% opacity, 98% scale
  and 5 pt above the final position using `cubic-bezier(.22, 1, .36, 1)`. Close immediately.
  Skip the entrance when Motion is off or macOS Reduce Motion is on.
- **Dropdowns** use the shared SwiftUI `Dropdown` with a leading Lucide icon, a label and a
  trailing accent checkmark for the selected value. Use a raised surface and 12 pt corners.
  Use `DropdownList.rowHeight` (32 pt) for every single-line menu row, including notebook
  trees, Back actions, editor suggestions, date and reminder choices, and the menu bar
  popover. Use the same height for highlights, hit areas and scroll calculations.
  Use `MenuRowLabel` for 9 pt side padding and an 8 pt icon gap. Preserve notebook
  indentation and space for separate clear controls. Use `MenuCheckmark` for the
  16 pt accent check. Use 14 pt medium labels and bold for checked choices. Moving
  the keyboard highlight leaves the weight unchanged. Keep paths and other supporting
  text at 13 pt regular in secondary ink. Use 7 pt row corners and 5 pt list insets.
  Use `dropdownPresentation()` for custom SwiftUI menu popovers. Search fields inside
  pickers use 15 pt text in a 34 pt field, with a search icon and a clear button when filled.
  Scroll long lists. Keep context menus and the macOS menu bar native. Share their
  actions with the dropdown where possible.
- **Sync** uses only Server URL and a masked API key on desktop and mobile. Pre-fill the
  saved URL when editing. Never display the saved key. On native macOS, show a paused
  status in the popover and Settings when credentials need attention. Keep the saved
  switch position and offer Sync now or Edit connection. Background sync must never
  open a Keychain prompt.
- **Opening the add field** must not move the text in it, so it has no icon in front.

## Review checklist

- Check 1280×800 and 900×650 in light and dark, in each theme, with two or more accent colors,
  a custom accent, and each Surface color.
- For Android changes, check `?mobile=1` at 360×780, 390×844 and 844×390 in light and dark, plus a
  short viewport (about 844×260) for the keyboard-open case and 800×1280 for tablets.
- Check the sidebar hidden, notes list hidden, focus mode, a PDF with notes, split notes, and
  Settings at a narrow width.
- Check hover, selection (active and inactive pane), keyboard focus, disabled and error states,
  and menus opened from both the mouse and the keyboard.
- Run `npm test` and `npm run build`. Report browser-preview checks and native-app checks
  separately; a browser preview doesn't show vibrancy, traffic lights or native menus.
- Update this file when an approved change alters these conventions.
