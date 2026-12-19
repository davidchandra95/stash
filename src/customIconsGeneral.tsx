import { customIcon } from './customIconFactory'

/* ───────── Status, alerts & feedback ───────── */

export const AlertTriangle = customIcon('AlertTriangle', ({ color }) => (
  <>
    <path d="M10.4 4.35 3.3 16.9a1.85 1.85 0 0 0 1.6 2.75h14.2a1.85 1.85 0 0 0 1.6-2.75L13.6 4.35a1.85 1.85 0 0 0-3.2 0Z" />
    <path d="M12 9.25v4.25" />
    <circle cx="12" cy="16.5" r="0.95" fill={color} stroke="none" />
  </>
))

export const CircleAlert = customIcon('CircleAlert', ({ color }) => (
  <>
    <circle cx="12" cy="12" r="8.75" />
    <path d="M12 8.25v4.5" />
    <circle cx="12" cy="15.85" r="0.95" fill={color} stroke="none" />
  </>
))

export const Info = customIcon('Info', ({ color }) => (
  <>
    <circle cx="12" cy="12" r="8.75" />
    <path d="M12 11.25v4.5" />
    <circle cx="12" cy="8.25" r="0.95" fill={color} stroke="none" />
  </>
))

export const LoaderCircle = customIcon('LoaderCircle', () => (
  <path d="M20.5 12a8.5 8.5 0 1 1-5.25-7.85" />
))

export const CirclePause = customIcon('CirclePause', () => (
  <>
    <circle cx="12" cy="12" r="8.75" />
    <path d="M10 9v6M14 9v6" />
  </>
))

export const CirclePlay = customIcon('CirclePlay', () => (
  <>
    <circle cx="12" cy="12" r="8.75" />
    <path d="m10.25 8.75 5.25 3.25-5.25 3.25v-6.5Z" />
  </>
))

export const CircleX = customIcon('CircleX', () => (
  <>
    <circle cx="12" cy="12" r="8.75" />
    <path d="m9.25 9.25 5.5 5.5M14.75 9.25l-5.5 5.5" />
  </>
))

export const CloudAlert = customIcon('CloudAlert', ({ color }) => (
  <>
    <path d="M17 18.5a4 4 0 0 0 .6-7.95 5.75 5.75 0 0 0-11.05-1.2A4.25 4.25 0 0 0 7.25 18.5" />
    <path d="M12 12v3.75" />
    <circle cx="12" cy="18.75" r="0.95" fill={color} stroke="none" />
  </>
))

/* ───────── Files, folders & archives ───────── */

export const Archive = customIcon('Archive', () => (
  <>
    <rect x="3" y="4" width="18" height="4.5" rx="1.5" />
    <path d="M4.75 8.5v9.25A2.25 2.25 0 0 0 7 20h10a2.25 2.25 0 0 0 2.25-2.25V8.5" />
    <path d="M9.75 12.75h4.5" />
  </>
))

export const ArchiveRestore = customIcon('ArchiveRestore', () => (
  <>
    <rect x="3" y="4" width="18" height="4.5" rx="1.5" />
    <path d="M4.75 8.5v9.25A2.25 2.25 0 0 0 7 20h1.75M19.25 8.5v9.25A2.25 2.25 0 0 1 17 20h-1.75" />
    <path d="m9.25 14.5 2.75-2.75 2.75 2.75M12 11.75V20" />
  </>
))

export const FilePlus2 = customIcon('FilePlus2', () => (
  <>
    <path d="M5 12V5.75A2.75 2.75 0 0 1 7.75 3h6.1a2 2 0 0 1 1.42.59l3.14 3.14a2 2 0 0 1 .59 1.42v10.1A2.75 2.75 0 0 1 16.25 21h-5.5" />
    <path d="M14 3.25v3.5A1.25 1.25 0 0 0 15.25 8h3.5" />
    <path d="M6.25 15v5.5M3.5 17.75H9" />
  </>
))

export const FileDown = customIcon('FileDown', () => (
  <>
    <path d="M6.75 3h7.1a2 2 0 0 1 1.42.59l3.14 3.14a2 2 0 0 1 .59 1.42v10.1A2.75 2.75 0 0 1 16.25 21h-9.5A2.75 2.75 0 0 1 4 18.25V5.75A2.75 2.75 0 0 1 6.75 3Z" />
    <path d="M14 3.25v3.5A1.25 1.25 0 0 0 15.25 8h3.5" />
    <path d="M12 11v6.25M9.25 14.75 12 17.5l2.75-2.75" />
  </>
))

export const FileCode = customIcon('FileCode', () => (
  <>
    <path d="M6.75 3h7.1a2 2 0 0 1 1.42.59l3.14 3.14a2 2 0 0 1 .59 1.42v10.1A2.75 2.75 0 0 1 16.25 21h-9.5A2.75 2.75 0 0 1 4 18.25V5.75A2.75 2.75 0 0 1 6.75 3Z" />
    <path d="M14 3.25v3.5A1.25 1.25 0 0 0 15.25 8h3.5" />
    <path d="m10 12.25-2 2 2 2M14 12.25l2 2-2 2" />
  </>
))

export const Hash = customIcon('Hash', () => (
  <path d="M4.5 9.25h15M4.5 14.75h15M10 4.25l-2 15.5M16 4.25l-2 15.5" />
))

export const Folder = customIcon('Folder', () => (
  <path d="M3.5 7.25A2.75 2.75 0 0 1 6.25 4.5h3.1c.6 0 1.15.28 1.5.75l1.1 1.5c.35.47.9.75 1.5.75h4.3a2.75 2.75 0 0 1 2.75 2.75v7a2.75 2.75 0 0 1-2.75 2.75H6.25a2.75 2.75 0 0 1-2.75-2.75v-10Z" />
))

export const FolderOpen = customIcon('FolderOpen', () => (
  <>
    <path d="M3.5 17.5V7.25A2.75 2.75 0 0 1 6.25 4.5h3.1c.6 0 1.15.28 1.5.75l1.1 1.5c.35.47.9.75 1.5.75h4.3a2.25 2.25 0 0 1 2.25 2.25v1.25" />
    <path d="M3.5 17.5 5.4 11.7a2 2 0 0 1 1.9-1.45h12.2a1.75 1.75 0 0 1 1.66 2.3l-1.7 5.2a2.5 2.5 0 0 1-2.38 1.75H5.75a2.25 2.25 0 0 1-2.25-2Z" />
  </>
))

export const FolderInput = customIcon('FolderInput', () => (
  <>
    <path d="M3.5 9.75V7.25A2.75 2.75 0 0 1 6.25 4.5h3.1c.6 0 1.15.28 1.5.75l1.1 1.5c.35.47.9.75 1.5.75h4.3a2.75 2.75 0 0 1 2.75 2.75v7a2.75 2.75 0 0 1-2.75 2.75H6.25a2.75 2.75 0 0 1-2.75-2.25" />
    <path d="M2.5 13.75h9.25M9.25 11.25l2.5 2.5-2.5 2.5" />
  </>
))

export const FolderPlus = customIcon('FolderPlus', () => (
  <>
    <path d="M3.5 7.25A2.75 2.75 0 0 1 6.25 4.5h3.1c.6 0 1.15.28 1.5.75l1.1 1.5c.35.47.9.75 1.5.75h4.3a2.75 2.75 0 0 1 2.75 2.75v7a2.75 2.75 0 0 1-2.75 2.75H6.25a2.75 2.75 0 0 1-2.75-2.75v-10Z" />
    <path d="M12 11v5.5M9.25 13.75h5.5" />
  </>
))

export const FolderDown = customIcon('FolderDown', () => (
  <>
    <path d="M3.5 7.25A2.75 2.75 0 0 1 6.25 4.5h3.1c.6 0 1.15.28 1.5.75l1.1 1.5c.35.47.9.75 1.5.75h4.3a2.75 2.75 0 0 1 2.75 2.75v7a2.75 2.75 0 0 1-2.75 2.75H6.25a2.75 2.75 0 0 1-2.75-2.75v-10Z" />
    <path d="M12 10.75v5.75M9.5 14l2.5 2.5 2.5-2.5" />
  </>
))

/* ───────── Time, schedule & theme ───────── */

export const Repeat = customIcon('Repeat', () => (
  <>
    <path d="m16.5 3.75 3.25 3.25-3.25 3.25" />
    <path d="M4.25 11.25V10a3 3 0 0 1 3-3h12.5" />
    <path d="m7.5 20.25-3.25-3.25 3.25-3.25" />
    <path d="M19.75 12.75V14a3 3 0 0 1-3 3H4.25" />
  </>
))

export const CalendarSync = customIcon('CalendarSync', () => (
  <>
    <path d="M11.25 20.5H6.5a3 3 0 0 1-3-3v-10a3 3 0 0 1 3-3h11a3 3 0 0 1 3 3v3" />
    <path d="M3.5 9.5h17M8 2.75v3.25M16 2.75v3.25" />
    <path d="M20.5 16.5a3.75 3.75 0 0 0-6.5-2.25M14 14.25h2.5V12" />
    <path d="M13.5 17.5a3.75 3.75 0 0 0 6.5 2.25M20 19.75h-2.5V22" />
  </>
))

export const CalendarPlus = customIcon('CalendarPlus', () => (
  <>
    <path d="M12.5 20.5H6.5a3 3 0 0 1-3-3v-10a3 3 0 0 1 3-3h11a3 3 0 0 1 3 3v4.5" />
    <path d="M3.5 9.5h17M8 2.75v3.25M16 2.75v3.25" />
    <path d="M18 15v6M15 18h6" />
  </>
))

export const Tag = customIcon('Tag', () => (
  <>
    <path d="M12.59 3.59A2 2 0 0 0 11.17 3H5.5A2.5 2.5 0 0 0 3 5.5v5.67a2 2 0 0 0 .59 1.42l7.82 7.82a2.25 2.25 0 0 0 3.18 0l5.82-5.82a2.25 2.25 0 0 0 0-3.18l-7.82-7.82Z" />
    <circle cx="8" cy="8" r="1.25" fill="currentColor" stroke="none" />
  </>
))

export const Ban = customIcon('Ban', () => (
  <>
    <circle cx="12" cy="12" r="8.5" />
    <path d="m6 6 12 12" />
  </>
))

export const History = customIcon('History', () => (
  <>
    <path d="M4.25 12a7.75 7.75 0 1 0 2.2-5.45L4.25 8.75" />
    <path d="M4.25 4.5v4.25h4.25" />
    <path d="M12 7.75v4.5l3 1.75" />
  </>
))

export const Sun = customIcon('Sun', () => (
  <>
    <circle cx="12" cy="12" r="4" />
    <path d="M12 3.25v1.75M12 19v1.75M3.25 12H5M19 12h1.75M5.8 5.8l1.25 1.25M16.95 16.95l1.25 1.25M18.2 5.8l-1.25 1.25M7.05 16.95 5.8 18.2" />
  </>
))

export const Moon = customIcon('Moon', () => (
  <path d="M19.75 13.85A7.75 7.75 0 0 1 10.15 4.25a8 8 0 1 0 9.6 9.6Z" />
))

export const SunMoon = customIcon('SunMoon', () => (
  <>
    <path d="M12 8.25a3.75 3.75 0 1 0 3.75 3.75A3 3 0 0 1 12 8.25Z" />
    <path d="M12 3.25v1.75M12 19v1.75M3.25 12H5M19 12h1.75M5.8 5.8l1.25 1.25M16.95 16.95l1.25 1.25M18.2 5.8l-1.25 1.25M7.05 16.95 5.8 18.2" />
  </>
))

export const Flame = customIcon('Flame', () => (
  <path d="M12.25 3.25c1.5 2.75 5.75 5.25 5.75 10.25a6 6 0 0 1-12 0c0-2.5 1.35-4.75 2.75-6.25.25 1.5 1 2.25 2 2.25-.4-2.25.1-4.5 1.5-6.25Z" />
))

/* ───────── Books & notebooks ───────── */

export const AudioLines = customIcon('AudioLines', () => (
  <>
    <path d="M3 10.5v3" />
    <path d="M7.5 6.5v11" />
    <path d="M12 3.5v17" />
    <path d="M16.5 7.5v9" />
    <path d="M21 10.5v3" />
  </>
))

export const Book = customIcon('Book', () => (
  <>
    <path d="M5 19.25V5.75A2.75 2.75 0 0 1 7.75 3H19v17.5H7.25a2.25 2.25 0 0 1 0-4.5H19" />
  </>
))

export const BookOpen = customIcon('BookOpen', () => (
  <>
    <path d="M12 6.5A3.5 3.5 0 0 0 8.5 3.5H4a1.5 1.5 0 0 0-1.5 1.5v12.5A1.5 1.5 0 0 0 4 19h4.5a3.5 3.5 0 0 1 3.5 2V6.5Z" />
    <path d="M12 6.5a3.5 3.5 0 0 1 3.5-3H20a1.5 1.5 0 0 1 1.5 1.5v12.5A1.5 1.5 0 0 1 20 19h-4.5a3.5 3.5 0 0 0-3.5 2V6.5Z" />
  </>
))

export const BookPlus = customIcon('BookPlus', () => (
  <>
    <path d="M12 3H7.75A2.75 2.75 0 0 0 5 5.75v13.5A2.25 2.25 0 0 0 7.25 21H19v-8" />
    <path d="M5 18.25A2.25 2.25 0 0 1 7.25 16H19" />
    <path d="M17.5 3.75v5.5M14.75 6.5h5.5" />
  </>
))

export const Notebook = customIcon('Notebook', () => (
  <>
    <rect x="5" y="3.5" width="14.5" height="17" rx="2.75" />
    <path d="M3 8.25h3.25M3 12h3.25M3 15.75h3.25" />
  </>
))

export const NotebookText = customIcon('NotebookText', () => (
  <>
    <rect x="5" y="3.5" width="14.5" height="17" rx="2.75" />
    <path d="M3 8.25h3.25M3 12h3.25M3 15.75h3.25" />
    <path d="M9.5 8.5h6M9.5 12h6M9.5 15.5h4" />
  </>
))

/* ───────── General & category icons ───────── */

export const Camera = customIcon('Camera', () => (
  <>
    <path d="M4.25 7.5h2.5l1.5-2.25h7.5l1.5 2.25h2.5A2.25 2.25 0 0 1 22 9.75v8A2.25 2.25 0 0 1 19.75 20H4.25A2.25 2.25 0 0 1 2 17.75v-8A2.25 2.25 0 0 1 4.25 7.5Z" />
    <circle cx="12" cy="13.5" r="3.25" />
  </>
))

export const Coffee = customIcon('Coffee', () => (
  <>
    <path d="M4.5 9h11.5v5.25a4.75 4.75 0 0 1-4.75 4.75h-2a4.75 4.75 0 0 1-4.75-4.75V9Z" />
    <path d="M16 9h2a2.5 2.5 0 0 1 0 5h-2M7.75 3.75v2M11.75 3.75v2" />
  </>
))

export const Dumbbell = customIcon('Dumbbell', () => (
  <>
    <path d="M7 12h10M5.25 7.5v9M18.75 7.5v9M3 9.5v5M21 9.5v5" />
  </>
))

export const Feather = customIcon('Feather', () => (
  <>
    <path d="M19.5 4.5a5.5 5.5 0 0 0-7.78 0L5.5 10.72V18.5h7.78l6.22-6.22a5.5 5.5 0 0 0 0-7.78Z" />
    <path d="M15 9 4 20M16.5 15h-7" />
  </>
))

export const Gamepad2 = customIcon('Gamepad2', () => (
  <>
    <path d="M6.75 7.5h10.5a3.75 3.75 0 0 1 3.7 3.1l.65 4.15a2.6 2.6 0 0 1-4.3 2.35l-2.3-1.85H9l-2.3 1.85a2.6 2.6 0 0 1-4.3-2.35l.65-4.15a3.75 3.75 0 0 1 3.7-3.1Z" />
    <path d="M7.75 11.5v3M6.25 13h3M15.5 12h.01M17.5 13.75h.01" />
  </>
))

export const Globe = customIcon('Globe', () => (
  <>
    <circle cx="12" cy="12" r="8.75" />
    <path d="M3.5 12h17M12 3.25a13 13 0 0 1 0 17.5M12 3.25a13 13 0 0 0 0 17.5" />
  </>
))

export const GraduationCap = customIcon('GraduationCap', () => (
  <>
    <path d="m2.75 9.75 9.25-4.5 9.25 4.5L12 14.25l-9.25-4.5Z" />
    <path d="M6.5 11.75v4.5c0 1.4 2.45 2.75 5.5 2.75s5.5-1.35 5.5-2.75v-4.5M21.25 10v5.5" />
  </>
))

export const Heart = customIcon('Heart', ({ color, filled }) => (
  <path
    d="M12 19.75s-7.75-4.65-7.75-10.1A4.4 4.4 0 0 1 12 6.85a4.4 4.4 0 0 1 7.75 2.8c0 5.45-7.75 10.1-7.75 10.1Z"
    fill={filled ? color : 'none'}
  />
))

export const Home = customIcon('Home', () => (
  <>
    <path d="m3.5 10.75 8.5-6.75 8.5 6.75" />
    <path d="M5.75 9.25v9A2 2 0 0 0 7.75 20h8.5a2 2 0 0 0 2-1.75v-9" />
    <path d="M9.75 20v-5.5h4.5V20" />
  </>
))

export const Lightbulb = customIcon('Lightbulb', () => (
  <>
    <path d="M9.25 17.5h5.5M10 20.5h4" />
    <path d="M12 3.5a6.25 6.25 0 0 0-3.75 11.25c.75.6 1.25 1.4 1.25 2.25v.5h5v-.5c0-.85.5-1.65 1.25-2.25A6.25 6.25 0 0 0 12 3.5Z" />
  </>
))

export const MapPin = customIcon('MapPin', () => (
  <>
    <path d="M19 10.25c0 5.1-7 10.25-7 10.25S5 15.35 5 10.25a7 7 0 1 1 14 0Z" />
    <circle cx="12" cy="10.25" r="2.5" />
  </>
))

export const Music = customIcon('Music', () => (
  <>
    <path d="M9.5 17.25V6.25l10-2v11" />
    <circle cx="7" cy="17.25" r="2.5" />
    <circle cx="17" cy="15.25" r="2.5" />
  </>
))

export const Palette = customIcon('Palette', ({ color }) => (
  <>
    <path d="M12 3.25a8.75 8.75 0 0 0 0 17.5h1.25a2.25 2.25 0 0 0 1.6-3.85 1.6 1.6 0 0 1 1.15-2.7h1.75A3 3 0 0 0 20.75 11.2 8.75 8.75 0 0 0 12 3.25Z" />
    <circle cx="8" cy="10.5" r="1" fill={color} stroke="none" />
    <circle cx="11.25" cy="7.5" r="1" fill={color} stroke="none" />
    <circle cx="15.5" cy="8.5" r="1" fill={color} stroke="none" />
  </>
))

export const Plane = customIcon('Plane', () => (
  <path d="M19.5 4.5 14 20l-3.25-6.75L4 10l15.5-5.5Z" />
))

export const ShoppingBag = customIcon('ShoppingBag', () => (
  <>
    <path d="M6.25 8h11.5l1 10.25A2.25 2.25 0 0 1 16.5 20.5h-9a2.25 2.25 0 0 1-2.25-2.25L6.25 8Z" />
    <path d="M9 8V6.25a3 3 0 0 1 6 0V8" />
  </>
))

export const UserRound = customIcon('UserRound', () => (
  <>
    <circle cx="12" cy="8" r="3.75" />
    <path d="M5 19.75a7 7 0 0 1 14 0" />
  </>
))
