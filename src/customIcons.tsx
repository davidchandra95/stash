import { customIcon, type RenderGlyph } from './customIconFactory'
export type { AppIconComponent, AppIconProps } from './customIconFactory'

/* ───────── App bar & navigation ───────── */

export const PanelLeft = customIcon('PanelLeft', ({ color, filled }) => (
  <>
    {filled && (
      <rect
        x="3.75"
        y="4.75"
        width="5.5"
        height="14.5"
        rx="2"
        fill={color}
        fillOpacity="0.2"
        stroke="none"
      />
    )}
    <rect x="3" y="4" width="18" height="16" rx="3.25" />
    <path d="M9.25 4v16" />
  </>
))

export const Columns2 = customIcon('Columns2', () => (
  <>
    <rect x="3" y="4" width="18" height="16" rx="3.25" />
    <path d="M12 4v16" />
  </>
))

export const Search = customIcon('Search', () => (
  <>
    <circle cx="10.75" cy="10.75" r="6.75" />
    <path d="m15.75 15.75 4.5 4.5" />
  </>
))

export const ChevronLeft = customIcon('ChevronLeft', () => (
  <path d="m14.75 6.5-5.5 5.5 5.5 5.5" />
))

export const ChevronRight = customIcon('ChevronRight', () => (
  <path d="m9.25 6.5 5.5 5.5-5.5 5.5" />
))

export const ChevronDown = customIcon('ChevronDown', () => (
  <path d="m6.5 9.25 5.5 5.5 5.5-5.5" />
))

export const ChevronUp = customIcon('ChevronUp', () => (
  <path d="m6.5 14.75 5.5-5.5 5.5 5.5" />
))

const renderEllipsis: RenderGlyph = ({ color }) => (
  <>
    <circle cx="5.5" cy="12" r="1.4" fill={color} stroke="none" />
    <circle cx="12" cy="12" r="1.4" fill={color} stroke="none" />
    <circle cx="18.5" cy="12" r="1.4" fill={color} stroke="none" />
  </>
)

export const Ellipsis = customIcon('Ellipsis', renderEllipsis)
export const MoreHorizontal = customIcon('MoreHorizontal', renderEllipsis)

/* ───────── Activity rail & global chrome ───────── */

export const NotebookPen = customIcon('NotebookPen', ({ color, filled }) => (
  <>
    {filled && (
      <path
        d="M14.5 3.5H7.25A2.75 2.75 0 0 0 4.5 6.25v11.5a2.75 2.75 0 0 0 2.75 2.75h9.5a2.75 2.75 0 0 0 2.75-2.75v-5.5"
        fill={color}
        fillOpacity="0.2"
        stroke="none"
      />
    )}
    <path d="M14.5 3.5H7.25A2.75 2.75 0 0 0 4.5 6.25v11.5a2.75 2.75 0 0 0 2.75 2.75h9.5a2.75 2.75 0 0 0 2.75-2.75v-5.5" />
    <path d="M3 8.25h2.75M3 12h2.75M3 15.75h2.75" />
    <path
      d="m14.25 13.5 5.25-5.25a1.6 1.6 0 0 0-2.25-2.25L12 11.25l-.75 3 3-.75Z"
      fill={filled ? color : 'none'}
    />
  </>
))

export const SquareCheckBig = customIcon('SquareCheckBig', ({ color, filled }) => (
  <>
    {filled && (
      <rect
        x="4"
        y="4"
        width="16"
        height="16"
        rx="2.75"
        fill={color}
        fillOpacity="0.22"
        stroke="none"
      />
    )}
    <path d="M20 11.75v5.5a2.75 2.75 0 0 1-2.75 2.75H6.75A2.75 2.75 0 0 1 4 17.25V6.75A2.75 2.75 0 0 1 6.75 4h8.5" />
    <path d="m9 11.75 2.75 2.75 8.5-8.5" />
  </>
))

export const Bell = customIcon('Bell', ({ color, filled }) => (
  <>
    <path
      d="M18.25 14.5c0-1.3-.25-2.2-.25-4.25a6 6 0 1 0-12 0c0 2.05-.25 2.95-.25 4.25 0 1.25-1.15 2-1.75 2.5h16c-.6-.5-1.75-1.25-1.75-2.5Z"
      fill={filled ? color : 'none'}
    />
    <path d="M9.75 19.5a2.35 2.35 0 0 0 4.5 0" />
  </>
))

export const Settings = customIcon('Settings', () => (
  <>
    <path d="M10.45 3.65a1.6 1.6 0 0 1 3.1 0l.35 1.35a6.8 6.8 0 0 1 1.65.95l1.35-.4a1.6 1.6 0 0 1 1.55 2.68l-.98 1.02c.2.62.3 1.27.3 1.95s-.1 1.33-.3 1.95l.98 1.02a1.6 1.6 0 0 1-1.55 2.68l-1.35-.4a6.8 6.8 0 0 1-1.65.95l-.35 1.35a1.6 1.6 0 0 1-3.1 0l-.35-1.35a6.8 6.8 0 0 1-1.65-.95l-1.35.4a1.6 1.6 0 0 1-1.55-2.68l.98-1.02A6.5 6.5 0 0 1 6.23 12c0-.68.1-1.33.3-1.95l-.98-1.02A1.6 1.6 0 0 1 7.1 6.35l1.35.4a6.8 6.8 0 0 1 1.65-.95l.35-1.35Z" />
    <circle cx="12" cy="12" r="2.85" />
  </>
))

export const Trash2 = customIcon('Trash2', ({ color, filled }) => (
  <>
    <path d="M4.25 6.5h15.5" />
    <path d="M9.25 6.5V4.75A1.25 1.25 0 0 1 10.5 3.5h3a1.25 1.25 0 0 1 1.25 1.25V6.5" />
    {filled ? (
      <path
        fillRule="evenodd"
        clipRule="evenodd"
        fill={color}
        stroke="none"
        d="M5.5 6.5h13l-.92 12.1a2.75 2.75 0 0 1-2.74 2.55H9.16a2.75 2.75 0 0 1-2.74-2.55L5.5 6.5Zm4 3.5a.8.8 0 0 0-.8.8v5.9a.8.8 0 0 0 1.6 0v-5.9a.8.8 0 0 0-.8-.8Zm5 0a.8.8 0 0 0-.8.8v5.9a.8.8 0 0 0 1.6 0v-5.9a.8.8 0 0 0-.8-.8Z"
      />
    ) : (
      <>
        <path d="M6.25 6.5 7.1 18.25a2.25 2.25 0 0 0 2.25 2.25h5.3a2.25 2.25 0 0 0 2.25-2.25L17.75 6.5" />
        <path d="M10.25 10.5v6M13.75 10.5v6" />
      </>
    )}
  </>
))

export const Cloud = customIcon('Cloud', () => (
  <path d="M7.25 18.5h9.75a4 4 0 0 0 .6-7.95 5.75 5.75 0 0 0-11.05-1.2A4.25 4.25 0 0 0 7.25 18.5Z" />
))

export const CloudOff = customIcon('CloudOff', () => (
  <>
    <path d="M19.8 16.9A4 4 0 0 0 17.6 10.55a5.75 5.75 0 0 0-8.6-4.2" />
    <path d="M6.2 9.45A4.25 4.25 0 0 0 7.25 18.5h8.25" />
    <path d="m3.5 3.5 17 17" />
  </>
))

export const RefreshCw = customIcon('RefreshCw', () => (
  <>
    <path d="M19.75 11.75A7.75 7.75 0 0 0 6.5 6.5L4.25 8.75" />
    <path d="M4.25 4.75v4h4" />
    <path d="M4.25 12.25a7.75 7.75 0 0 0 13.25 5.25l2.25-2.25" />
    <path d="M19.75 19.25v-4h-4" />
  </>
))

/* ───────── Sidebar views (Notes & Projects) ───────── */

export const Inbox = customIcon('Inbox', ({ color, filled }) =>
  filled ? (
    <>
      <path
        fill={color}
        stroke="none"
        d="M6.5 2.75h11a3.75 3.75 0 0 1 3.75 3.75v8.25h-5.15a1.5 1.5 0 0 0-1.34.83l-.46.92a1.5 1.5 0 0 1-1.34.83h-1.92a1.5 1.5 0 0 1-1.34-.83l-.46-.92a1.5 1.5 0 0 0-1.34-.83H2.75V6.5A3.75 3.75 0 0 1 6.5 2.75Z"
      />
      <rect x="3.5" y="3.5" width="17" height="17" rx="3" />
    </>
  ) : (
    <>
      <rect x="3.5" y="3.5" width="17" height="17" rx="3" />
      <path d="M3.5 14.25h4.35a1.5 1.5 0 0 1 1.34.83l.46.92a1.5 1.5 0 0 0 1.34.83h2.02a1.5 1.5 0 0 0 1.34-.83l.46-.92a1.5 1.5 0 0 1 1.34-.83h4.35" />
    </>
  ),
)

export const Calendar = customIcon('Calendar', ({ color, filled }) => (
  <>
    {filled && (
      <path
        d="M6.5 4.5h11a3 3 0 0 1 3 3v2h-17v-2a3 3 0 0 1 3-3Z"
        fill={color}
        stroke="none"
      />
    )}
    <rect x="3.5" y="4.5" width="17" height="16" rx="3" />
    <path d="M3.5 9.5h17" />
    <path d="M8 2.75v3.25M16 2.75v3.25" />
    <rect
      x="9.5"
      y="12.75"
      width="5"
      height="4"
      rx="1.25"
      fill={filled ? color : 'none'}
    />
  </>
))

export const CalendarDays = customIcon('CalendarDays', ({ color, filled }) => (
  <>
    {filled && (
      <path
        d="M6.5 4.5h11a3 3 0 0 1 3 3v2h-17v-2a3 3 0 0 1 3-3Z"
        fill={color}
        stroke="none"
      />
    )}
    <rect x="3.5" y="4.5" width="17" height="16" rx="3" />
    <path d="M3.5 9.5h17" />
    <path d="M8 2.75v3.25M16 2.75v3.25" />
    <circle cx="8" cy="13.25" r={filled ? 1.15 : 1} fill={color} stroke="none" />
    <circle cx="12" cy="13.25" r={filled ? 1.15 : 1} fill={color} stroke="none" />
    <circle cx="16" cy="13.25" r={filled ? 1.15 : 1} fill={color} stroke="none" />
    <circle cx="8" cy="16.75" r={filled ? 1.15 : 1} fill={color} stroke="none" />
    <circle cx="12" cy="16.75" r={filled ? 1.15 : 1} fill={color} stroke="none" />
    <circle cx="16" cy="16.75" r={filled ? 1.15 : 1} fill={color} stroke="none" />
  </>
))

export const CalendarClock = customIcon('CalendarClock', ({ color, filled }) => (
  <>
    {filled && (
      <path
        d="M6.5 4.5h11a3 3 0 0 1 3 3v2h-17v-2a3 3 0 0 1 3-3Z"
        fill={color}
        stroke="none"
      />
    )}
    <path d="M12.25 20.5H6.5a3 3 0 0 1-3-3v-10a3 3 0 0 1 3-3h11a3 3 0 0 1 3 3v3.25" />
    <path d="M3.5 9.5h17" />
    <path d="M8 2.75v3.25M16 2.75v3.25" />
    <circle
      cx="17.25"
      cy="17.25"
      r="4.25"
      fill={filled ? color : 'none'}
      fillOpacity={filled ? 0.18 : undefined}
    />
    <path d="M17.25 15.25v2l1.35.9" />
  </>
))

export const Files = customIcon('Files', ({ color, filled }) => (
  <>
    <path d="M15.5 6V4.75A1.75 1.75 0 0 0 13.75 3H6.5A2.5 2.5 0 0 0 4 5.5v10.75A1.75 1.75 0 0 0 5.75 18H7" />
    {filled ? (
      <path
        fillRule="evenodd"
        clipRule="evenodd"
        fill={color}
        stroke="none"
        d="M9.5 5.25h7.5A3.25 3.25 0 0 1 20.25 8.5v10A3.25 3.25 0 0 1 17 21.75H9.5A3.25 3.25 0 0 1 6.25 18.5v-10A3.25 3.25 0 0 1 9.5 5.25Zm.75 5.2a.8.8 0 0 0 0 1.6h6a.8.8 0 0 0 0-1.6h-6Zm0 3.75a.8.8 0 0 0 0 1.6h4a.8.8 0 0 0 0-1.6h-4Z"
      />
    ) : (
      <>
        <rect x="7" y="6" width="12.5" height="15" rx="2.5" />
        <path d="M10.25 11.25h6M10.25 15h4" />
      </>
    )}
  </>
))

export const FileText = customIcon('FileText', ({ color, filled }) =>
  filled ? (
    <path
      fillRule="evenodd"
      clipRule="evenodd"
      fill={color}
      stroke="none"
      d="M6.75 2.25h7.1a2.75 2.75 0 0 1 1.95.8l3.14 3.15a2.75 2.75 0 0 1 .81 1.95v10.1a3.5 3.5 0 0 1-3.5 3.5h-9.5a3.5 3.5 0 0 1-3.5-3.5V5.75a3.5 3.5 0 0 1 3.5-3.5Zm1.25 9.2a.8.8 0 0 0 0 1.6h8a.8.8 0 0 0 0-1.6H8Zm0 3.75a.8.8 0 0 0 0 1.6h5.25a.8.8 0 0 0 0-1.6H8Z"
    />
  ) : (
    <>
      <path d="M6.75 3h7.1a2 2 0 0 1 1.42.59l3.14 3.14a2 2 0 0 1 .59 1.42v10.1A2.75 2.75 0 0 1 16.25 21h-9.5A2.75 2.75 0 0 1 4 18.25V5.75A2.75 2.75 0 0 1 6.75 3Z" />
      <path d="M14 3.25v3.5A1.25 1.25 0 0 0 15.25 8h3.5" />
      <path d="M8 12.25h8M8 16h5.25" />
    </>
  ),
)

export const ListTodo = customIcon('ListTodo', ({ color, filled }) => (
  <>
    <path d="m4 7.75 1.75 1.75 3.25-3.5" />
    <path d="M12.25 7.75h7.75" />
    <rect
      x="4"
      y="13.5"
      width="4.5"
      height="4.5"
      rx="1.25"
      fill={filled ? color : 'none'}
    />
    <path d="M12.25 15.75h7.75" />
  </>
))

export const ListFilter = customIcon('ListFilter', ({ color, filled }) =>
  filled ? (
    <path
      fill={color}
      stroke="none"
      d="M4 5.35a1.15 1.15 0 0 0 0 2.3h16a1.15 1.15 0 0 0 0-2.3H4Zm3 5.5a1.15 1.15 0 0 0 0 2.3h10a1.15 1.15 0 0 0 0-2.3H7Zm3 5.5a1.15 1.15 0 0 0 0 2.3h4a1.15 1.15 0 0 0 0-2.3h-4Z"
    />
  ) : (
    <path d="M4 6.5h16M7 12h10M10 17.5h4" />
  ),
)

export const Pin = customIcon('Pin', ({ color, filled }) => (
  <>
    <path
      d="M14.5 3.75 20.25 9.5l-1.5 1.5-2.05-.65-3.35 3.35.6 2.95-1.35 1.35-6.6-6.6 1.35-1.35 2.95.6 3.35-3.35-.65-2.05 1.5-1.5Z"
      fill={filled ? color : 'none'}
    />
    <path d="M9.3 14.7 4 20" />
  </>
))

export const Star = customIcon('Star', ({ color, filled }) => (
  <path
    d="M12 3.25 14.68 8.68 20.68 9.55 16.34 13.78 17.36 19.75 12 16.93 6.64 19.75 7.66 13.78 3.32 9.55 9.32 8.68 12 3.25Z"
    fill={filled ? color : 'none'}
  />
))

export const Target = customIcon('Target', ({ color, filled }) => (
  <>
    <circle cx="12" cy="12" r="8.5" fill={filled ? color : 'none'} fillOpacity={filled ? 0.16 : undefined} />
    <circle cx="12" cy="12" r="4.75" fill={filled ? color : 'none'} />
    {!filled && <circle cx="12" cy="12" r="1.4" fill={color} stroke="none" />}
  </>
))

export const Activity = customIcon('Activity', ({ color, filled }) => (
  <>
    {filled && (
      <rect
        x="3"
        y="4"
        width="18"
        height="16"
        rx="3.25"
        fill={color}
        fillOpacity="0.18"
        stroke="none"
      />
    )}
    <path d="M3 12h3.75l2.25-6.5 4.5 13 2.75-6.5H21" />
  </>
))

export const Briefcase = customIcon('Briefcase', ({ color, filled }) => (
  <>
    <path d="M8.75 7.5V5.75A1.75 1.75 0 0 1 10.5 4h3a1.75 1.75 0 0 1 1.75 1.75V7.5" />
    {filled ? (
      <path
        fillRule="evenodd"
        clipRule="evenodd"
        fill={color}
        stroke="none"
        d="M6.25 6.75h11.5a3.5 3.5 0 0 1 3.5 3.5v7a3.5 3.5 0 0 1-3.5 3.5H6.25a3.5 3.5 0 0 1-3.5-3.5v-7a3.5 3.5 0 0 1 3.5-3.5Zm3 5.25a.75.75 0 0 0 0 1.5h5.5a.75.75 0 0 0 0-1.5h-5.5Z"
      />
    ) : (
      <>
        <rect x="3.5" y="7.5" width="17" height="12.5" rx="2.75" />
        <path d="M3.5 12.75h17" />
      </>
    )}
  </>
))

/* ───────── Core actions & task controls ───────── */

export const Plus = customIcon('Plus', () => <path d="M12 5.25v13.5M5.25 12h13.5" />)

export const Check = customIcon('Check', () => <path d="m4.5 12.75 5 5 10-10.5" />)

export const X = customIcon('X', () => <path d="m6.25 6.25 11.5 11.5M17.75 6.25l-11.5 11.5" />)

export const CircleCheck = customIcon('CircleCheck', ({ color, filled }) =>
  filled ? (
    <path
      fillRule="evenodd"
      clipRule="evenodd"
      fill={color}
      stroke="none"
      d="M12 2.5a9.5 9.5 0 1 0 0 19 9.5 9.5 0 0 0 0-19Zm4.34 7.56a.9.9 0 0 0-1.3-1.24l-4.2 4.41-1.7-1.7a.9.9 0 1 0-1.28 1.27l2.35 2.35a.9.9 0 0 0 1.29-.01l4.84-5.08Z"
    />
  ) : (
    <>
      <circle cx="12" cy="12" r="8.75" />
      <path d="m8.5 12.25 2.35 2.35 4.85-5.1" />
    </>
  ),
)

export const SquarePen = customIcon('SquarePen', () => (
  <>
    <path d="M12 4.25H6.75A2.75 2.75 0 0 0 4 7v10.25A2.75 2.75 0 0 0 6.75 20H17a2.75 2.75 0 0 0 2.75-2.75V12" />
    <path d="M15.75 4.25a1.77 1.77 0 0 1 2.5 2.5l-6.75 6.75-3.25.75.75-3.25 6.75-6.75Z" />
  </>
))

export const Flag = customIcon('Flag', ({ color, filled }) => (
  <>
    <path d="M5.5 20.5V4.5" />
    <path
      d="M5.5 4.5c2.25-1.25 4.75-1.25 6.75 0s4.25 1.25 6.25 0v9c-2 1.25-4.25 1.25-6.25 0s-4.5-1.25-6.75 0V4.5Z"
      fill={filled ? color : 'none'}
    />
  </>
))

/* ───────── Panels, menus, arrows & window controls ───────── */

export const PanelLeftClose = customIcon('PanelLeftClose', () => (
  <>
    <rect x="3" y="4" width="18" height="16" rx="3.25" />
    <path d="M9.25 4v16M15.75 9.25 13 12l2.75 2.75" />
  </>
))

export const PanelRightClose = customIcon('PanelRightClose', () => (
  <>
    <rect x="3" y="4" width="18" height="16" rx="3.25" />
    <path d="M14.75 4v16M8.25 9.25 11 12l-2.75 2.75" />
  </>
))

export const PanelRightOpen = customIcon('PanelRightOpen', () => (
  <>
    <rect x="3" y="4" width="18" height="16" rx="3.25" />
    <path d="M14.75 4v16M11 9.25 8.25 12 11 14.75" />
  </>
))

export const PanelsTopLeft = customIcon('PanelsTopLeft', () => (
  <>
    <rect x="3" y="4" width="18" height="16" rx="3.25" />
    <path d="M3 9.25h18M9.25 9.25V20" />
  </>
))

export const AppWindow = customIcon('AppWindow', () => (
  <>
    <rect x="3" y="4" width="18" height="16" rx="3.25" />
    <path d="M3 9h18M7.5 4v5M11.5 4v5" />
  </>
))

export const Menu = customIcon('Menu', () => (
  <path d="M4 6.75h16M4 12h16M4 17.25h16" />
))

export const MoreVertical = customIcon('MoreVertical', ({ color }) => (
  <>
    <circle cx="12" cy="5.5" r="1.4" fill={color} stroke="none" />
    <circle cx="12" cy="12" r="1.4" fill={color} stroke="none" />
    <circle cx="12" cy="18.5" r="1.4" fill={color} stroke="none" />
  </>
))

export const Settings2 = customIcon('Settings2', () => (
  <>
    <path d="M4 7.5h9M17.5 7.5H20M4 16.5h2.5M11 16.5h9" />
    <circle cx="15.25" cy="7.5" r="2.25" />
    <circle cx="8.75" cy="16.5" r="2.25" />
  </>
))

export const GripVertical = customIcon('GripVertical', ({ color }) => (
  <>
    <circle cx="9" cy="6.25" r="1.25" fill={color} stroke="none" />
    <circle cx="15" cy="6.25" r="1.25" fill={color} stroke="none" />
    <circle cx="9" cy="12" r="1.25" fill={color} stroke="none" />
    <circle cx="15" cy="12" r="1.25" fill={color} stroke="none" />
    <circle cx="9" cy="17.75" r="1.25" fill={color} stroke="none" />
    <circle cx="15" cy="17.75" r="1.25" fill={color} stroke="none" />
  </>
))

export const ArrowUp = customIcon('ArrowUp', () => (
  <path d="M12 19V5M6.25 10.75 12 5l5.75 5.75" />
))

export const ArrowDown = customIcon('ArrowDown', () => (
  <path d="M12 5v14M6.25 13.25 12 19l5.75-5.75" />
))

export const ArrowLeft = customIcon('ArrowLeft', () => (
  <path d="M19 12H5M10.75 6.25 5 12l5.75 5.75" />
))

export const ArrowRight = customIcon('ArrowRight', () => (
  <path d="M5 12h14M13.25 6.25 19 12l-5.75 5.75" />
))

export const ArrowDownWideNarrow = customIcon('ArrowDownWideNarrow', () => (
  <>
    <path d="m4.25 15.25 3 3 3-3M7.25 5.75v12.5" />
    <path d="M12.5 6.75h7.5M12.5 12h5.25M12.5 17.25h3" />
  </>
))

export const ArrowDownUp = customIcon('ArrowDownUp', () => (
  <>
    <path d="m4.5 15.5 3.25 3.25L11 15.5M7.75 5.25v13.5" />
    <path d="m19.5 8.5-3.25-3.25L13 8.5M16.25 18.75V5.25" />
  </>
))

export const ChevronsLeft = customIcon('ChevronsLeft', () => (
  <path d="m11.75 7-5 5 5 5M17.25 7l-5 5 5 5" />
))

export const ChevronsRight = customIcon('ChevronsRight', () => (
  <path d="m6.75 7 5 5-5 5M12.25 7l5 5-5 5" />
))

export const ChevronsUpDown = customIcon('ChevronsUpDown', () => (
  <path d="m7.75 9 4.25-4.25L16.25 9M7.75 15l4.25 4.25L16.25 15" />
))

export const MoveVertical = customIcon('MoveVertical', () => (
  <path d="M12 4.25v15.5M8.5 7.75 12 4.25l3.5 3.5M8.5 16.25 12 19.75l3.5-3.5" />
))

export const MoveHorizontal = customIcon('MoveHorizontal', () => (
  <path d="M4.25 12h15.5M7.75 8.5 4.25 12l3.5 3.5M16.25 8.5 19.75 12l-3.5 3.5" />
))

export const Maximize2 = customIcon('Maximize2', () => (
  <>
    <path d="M14.5 4.25h5.25V9.5M9.5 19.75H4.25V14.5" />
    <path d="m19.75 4.25-6 6M4.25 19.75l6-6" />
  </>
))

export const Minimize2 = customIcon('Minimize2', () => (
  <>
    <path d="M4.25 14.5h5.25v5.25M19.75 9.5H14.5V4.25" />
    <path d="m14.5 9.5 5.25-5.25M9.5 14.5 4.25 19.75" />
  </>
))

export const Scan = customIcon('Scan', () => (
  <path d="M4 8.25V6.5A2.5 2.5 0 0 1 6.5 4h1.75M15.75 4h1.75A2.5 2.5 0 0 1 20 6.5v1.75M20 15.75v1.75A2.5 2.5 0 0 1 17.5 20h-1.75M8.25 20H6.5A2.5 2.5 0 0 1 4 17.5v-1.75" />
))

export const Minus = customIcon('Minus', () => <path d="M5.25 12h13.5" />)

export const Copy = customIcon('Copy', () => (
  <>
    <rect x="8.5" y="8.5" width="11.5" height="11.5" rx="2.5" />
    <path d="M15.5 8.5V6.5A2.5 2.5 0 0 0 13 4H6.5A2.5 2.5 0 0 0 4 6.5V13a2.5 2.5 0 0 0 2.5 2.5h2" />
  </>
))

export const ExternalLink = customIcon('ExternalLink', () => (
  <>
    <path d="M14.25 4.25h5.5v5.5M19.75 4.25 11.5 12.5" />
    <path d="M18.25 13.75v3.5A2.75 2.75 0 0 1 15.5 20H6.75A2.75 2.75 0 0 1 4 17.25V8.5a2.75 2.75 0 0 1 2.75-2.75h3.5" />
  </>
))

export const EyeOff = customIcon('EyeOff', () => (
  <>
    <path d="M10.5 6.2A9.5 9.5 0 0 1 12 6c5 0 8.5 4.2 9.25 6-.35.85-1.2 2.25-2.55 3.45" />
    <path d="M14.2 14.2A3 3 0 0 1 9.8 9.8M6.55 6.55C4.5 7.95 3.25 10.2 2.75 12c.75 1.8 4.25 6 9.25 6 1.55 0 2.95-.4 4.15-1" />
    <path d="m3.5 3.5 17 17" />
  </>
))

export const Pencil = customIcon('Pencil', () => (
  <>
    <path d="M16.5 4.25a2.12 2.12 0 0 1 3 3L8.25 18.5 4 19.75l1.25-4.25L16.5 4.25Z" />
    <path d="m14.25 6.5 3 3" />
  </>
))

export const PenLine = customIcon('PenLine', () => (
  <>
    <path d="M12.5 19.75h7.5" />
    <path d="M16.25 4.25a2.12 2.12 0 0 1 3 3L8.5 18 4.25 19.25 5.5 15 16.25 4.25Z" />
  </>
))

export const PinOff = customIcon('PinOff', () => (
  <>
    <path d="M9.3 14.7 4 20M14.5 3.75 20.25 9.5l-1.5 1.5-2.05-.65-1.5 1.5" />
    <path d="M11.65 15.4 10.5 16.55 5.9 11.95l1.35-1.35 2.3.45" />
    <path d="m3.5 3.5 17 17" />
  </>
))

export const StarOff = customIcon('StarOff', () => (
  <>
    <path d="M8.75 8.75 3.32 9.55 7.66 13.78 6.64 19.75 12 16.93 17.36 19.75l-.68-3.95" />
    <path d="M18.35 12.1 20.68 9.55 14.68 8.68 12 3.25l-1.6 3.25" />
    <path d="m3.5 3.5 17 17" />
  </>
))

export const Square = customIcon('Square', () => (
  <rect x="4" y="4" width="16" height="16" rx="3" />
))

export const SquareCheck = customIcon('SquareCheck', () => (
  <>
    <rect x="4" y="4" width="16" height="16" rx="3" />
    <path d="m8.75 12.25 2.25 2.25 4.5-4.75" />
  </>
))

export const TextSearch = customIcon('TextSearch', () => (
  <>
    <path d="M4 6.5h15M4 12h6.5M4 17.5h6.5" />
    <circle cx="16.5" cy="15" r="3.25" />
    <path d="m19 17.5 2 2" />
  </>
))

export const FileSearch = customIcon('FileSearch', () => (
  <>
    <path d="M13.85 3H6.75A2.75 2.75 0 0 0 4 5.75v12.5A2.75 2.75 0 0 0 6.75 21h4.5" />
    <path d="M14 3.25v3.5A1.25 1.25 0 0 0 15.25 8h3.5v2.75" />
    <circle cx="16.25" cy="15.75" r="3" />
    <path d="m18.5 18 2 2" />
  </>
))

export const Keyboard = customIcon('Keyboard', () => (
  <>
    <rect x="2.75" y="5.5" width="18.5" height="13" rx="2.75" />
    <path d="M6.5 9.5h.01M10 9.5h.01M13.5 9.5h.01M17 9.5h.01M6.5 12.75h.01M10 12.75h.01M13.5 12.75h.01M17 12.75h.01M8.25 15.75h7.5" />
  </>
))
