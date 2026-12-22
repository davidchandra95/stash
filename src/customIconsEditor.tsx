import { customIcon } from './customIconFactory'

/* ───────── Text alignment & typography ───────── */

export const AlignLeft = customIcon('AlignLeft', () => (
  <path d="M4 6h16M4 10h11M4 14h16M4 18h11" />
))

export const AlignCenter = customIcon('AlignCenter', () => (
  <path d="M4 6h16M6.5 10h11M4 14h16M6.5 18h11" />
))

export const AlignRight = customIcon('AlignRight', () => (
  <path d="M4 6h16M9 10h11M4 14h16M9 18h11" />
))

export const AlignJustify = customIcon('AlignJustify', () => (
  <path d="M4 6h16M4 10h16M4 14h16M4 18h16" />
))

export const Bold = customIcon('Bold', () => (
  <>
    <path d="M6.5 4.5h6.25a3.75 3.75 0 0 1 0 7.5H6.5V4.5Z" />
    <path d="M6.5 12h7.25a3.75 3.75 0 0 1 0 7.5H6.5V12Z" />
  </>
))

export const Italic = customIcon('Italic', () => (
  <path d="M10.5 4.5h7M6.5 19.5h7M14 4.5 10 19.5" />
))

export const Underline = customIcon('Underline', () => (
  <>
    <path d="M6.5 4.5v6.25a5.5 5.5 0 0 0 11 0V4.5" />
    <path d="M5 19.5h14" />
  </>
))

export const Strikethrough = customIcon('Strikethrough', () => (
  <>
    <path d="M16.5 7.5c-.4-1.8-2.1-3-4.5-3-2.5 0-4.25 1.3-4.25 3.15 0 1.4.85 2.25 2.45 2.85" />
    <path d="M4 12h16" />
    <path d="M14.2 12c1.65.6 2.55 1.55 2.55 3.1 0 2.05-1.9 3.4-4.75 3.4-2.5 0-4.3-1.2-4.75-3" />
  </>
))

export const Subscript = customIcon('Subscript', () => (
  <>
    <path d="m4 6.5 7.5 8.5M11.5 6.5 4 15" />
    <path d="M15.5 14.5a2 2 0 0 1 3.75.95c0 1.35-1.5 2.15-3.75 3.8h4" />
  </>
))

export const Superscript = customIcon('Superscript', () => (
  <>
    <path d="m4 9 7.5 8.5M11.5 9 4 17.5" />
    <path d="M15.5 6.5a2 2 0 0 1 3.75.95c0 1.35-1.5 2.15-3.75 3.8h4" />
  </>
))

export const Highlighter = customIcon('Highlighter', () => (
  <>
    <path d="m9.5 11.5-5 5v3h3l5-5" />
    <path d="m19.5 6.5-5-5-6 6 5 5 6-6Z" />
    <path d="M4 20.5h16" />
  </>
))

export const Type = customIcon('Type', () => (
  <>
    <path d="M5 6.75V5h14v1.75" />
    <path d="M12 5v14" />
    <path d="M9 19h6" />
  </>
))

/* ───────── Headings ───────── */

const headingStem = <path d="M4 6v12M12 6v12M4 12h8" />

export const Heading1 = customIcon('Heading1', () => (
  <>
    {headingStem}
    <path d="M16.5 10.5 19 8.5V18" />
  </>
))

export const Heading2 = customIcon('Heading2', () => (
  <>
    {headingStem}
    <path d="M15.75 11a2.5 2.5 0 0 1 4.5 1.45c0 1.85-2 3-4.75 5.55h5" />
  </>
))

export const Heading3 = customIcon('Heading3', () => (
  <>
    {headingStem}
    <path d="M15.75 10.25a2.4 2.4 0 0 1 4.25 1.5A2.15 2.15 0 0 1 17.85 14a2.2 2.2 0 0 1 2.25 2.2 2.4 2.4 0 0 1-4.4 1.3" />
  </>
))

export const Heading4 = customIcon('Heading4', () => (
  <>
    {headingStem}
    <path d="M19.25 18V8.75l-4 6.25h5.25" />
  </>
))

export const Heading5 = customIcon('Heading5', () => (
  <>
    {headingStem}
    <path d="M19.75 9h-3.75l-.4 4.1a2.6 2.6 0 0 1 1.75-.6 2.65 2.65 0 1 1-1.95 4.45" />
  </>
))

export const Heading6 = customIcon('Heading6', () => (
  <>
    {headingStem}
    <circle cx="17.75" cy="15.5" r="2.5" />
    <path d="M19.5 9.25a3.5 3.5 0 0 0-4.25 3.5V15.5" />
  </>
))

/* ───────── Blocks, lists & code ───────── */

export const Code = customIcon('Code', () => (
  <path d="m8.25 7.5-4.75 4.5 4.75 4.5M15.75 7.5l4.75 4.5-4.75 4.5" />
))

export const Code2 = customIcon('Code2', () => (
  <path d="m7.5 8-4 4 4 4M16.5 8l4 4-4 4M13.75 5.5l-3.5 13" />
))

export const Quote = customIcon('Quote', () => (
  <>
    <path d="M10 11.25H6.25A1.75 1.75 0 0 1 4.5 9.5V7.75A1.75 1.75 0 0 1 6.25 6H8.5A1.75 1.75 0 0 1 10.25 7.75V12c0 3.25-1.5 5-4.25 5.75" />
    <path d="M19.25 11.25H15.5a1.75 1.75 0 0 1-1.75-1.75V7.75A1.75 1.75 0 0 1 15.5 6h2.25a1.75 1.75 0 0 1 1.75 1.75V12c0 3.25-1.5 5-4.25 5.75" />
  </>
))

export const Table2 = customIcon('Table2', () => (
  <>
    <rect x="3.5" y="4.5" width="17" height="15" rx="2.75" />
    <path d="M3.5 9.75h17M3.5 14.5h17M9.75 4.5v15" />
  </>
))

export const WrapText = customIcon('WrapText', () => (
  <>
    <path d="M4 6.5h16M4 12h12.25a3.25 3.25 0 0 1 0 6.5H12.5" />
    <path d="m14.75 16-2.5 2.5 2.5 2.5M4 18.5h4.5" />
  </>
))

export const List = customIcon('List', ({ color }) => (
  <>
    <circle cx="5" cy="7" r="1.2" fill={color} stroke="none" />
    <circle cx="5" cy="12" r="1.2" fill={color} stroke="none" />
    <circle cx="5" cy="17" r="1.2" fill={color} stroke="none" />
    <path d="M9 7h11M9 12h11M9 17h11" />
  </>
))

export const ListOrdered = customIcon('ListOrdered', () => (
  <>
    <path d="M10 6.5h10M10 12h10M10 17.5h10" />
    <path d="M4.25 5.5 5.5 4.5V9M4 11.25a1.25 1.25 0 0 1 2.25.75c0 .85-1 1.35-2.25 2.25h2.5M4 16.5h2.25L4.5 18.5a1.25 1.25 0 1 1 0 2" />
  </>
))

export const ListChecks = customIcon('ListChecks', () => (
  <>
    <path d="m4 7.5 1.75 1.75 3.25-3.5M12 7.5h8" />
    <path d="m4 16.25 1.75 1.75 3.25-3.5M12 16.25h8" />
  </>
))

export const ListCollapse = customIcon('ListCollapse', () => (
  <>
    <path d="M10.5 6.5h9.5M10.5 12h9.5M10.5 17.5h9.5" />
    <path d="m4 5.5 2.5 2.25L4 10M4 14l2.5 2.25L4 18.5" />
  </>
))

export const ListTree = customIcon('ListTree', () => (
  <>
    <path d="M9.5 6.5h10.5M13 12h7M13 17.5h7" />
    <path d="M4.5 5.5v9.25A2.75 2.75 0 0 0 7.25 17.5H9.5M4.5 12h5" />
  </>
))

export const TableOfContents = customIcon('TableOfContents', () => (
  <path d="M4 6.5h11.5M4 12h9M4 17.5h11.5M19 6.5h1M19 12h1M19 17.5h1" />
))

export const Rows3 = customIcon('Rows3', () => (
  <>
    <rect x="3.5" y="4" width="17" height="16" rx="2.75" />
    <path d="M3.5 9.33h17M3.5 14.67h17" />
  </>
))

export const IndentDecrease = customIcon('IndentDecrease', () => (
  <>
    <path d="M11 6.5h9M11 12h9M4 17.5h16" />
    <path d="M7.5 9.25 4.25 12l3.25 2.75" />
  </>
))

export const IndentIncrease = customIcon('IndentIncrease', () => (
  <>
    <path d="M11 6.5h9M11 12h9M4 17.5h16" />
    <path d="M4.25 9.25 7.5 12l-3.25 2.75" />
  </>
))

/* ───────── Links, media & editing actions ───────── */

export const Link = customIcon('Link', () => (
  <>
    <path d="M10.25 13.75a4.5 4.5 0 0 0 6.36 0l2.64-2.64a4.5 4.5 0 0 0-6.36-6.36l-1.5 1.5" />
    <path d="M13.75 10.25a4.5 4.5 0 0 0-6.36 0L4.75 12.9a4.5 4.5 0 0 0 6.36 6.36l1.5-1.5" />
  </>
))

export const Link2 = customIcon('Link2', () => (
  <>
    <path d="M9.5 16.5H7.25a4.5 4.5 0 0 1 0-9H9.5" />
    <path d="M14.5 7.5h2.25a4.5 4.5 0 0 1 0 9H14.5" />
    <path d="M8.5 12h7" />
  </>
))

export const Unlink2 = customIcon('Unlink2', () => (
  <>
    <path d="M9.5 16.5H7.25a4.5 4.5 0 0 1 0-9H9.5" />
    <path d="M14.5 7.5h2.25a4.5 4.5 0 0 1 0 9H14.5" />
    <path d="m4.5 4.5 15 15" />
  </>
))

export const ImagePlus = customIcon('ImagePlus', () => (
  <>
    <path d="M12.5 4H6.75A2.75 2.75 0 0 0 4 6.75v10.5A2.75 2.75 0 0 0 6.75 20h10.5A2.75 2.75 0 0 0 20 17.25V11.5" />
    <circle cx="8.75" cy="9.25" r="1.5" />
    <path d="m4.5 16.5 4.5-4.25 3.25 3 2.5-2.25 4.75 4.5" />
    <path d="M18.25 3.75v5.5M15.5 6.5h5.5" />
  </>
))

export const TextCursorInput = customIcon('TextCursorInput', () => (
  <>
    <path d="M5 5.25h1.5a2 2 0 0 1 2 2v9.5a2 2 0 0 1-2 2H5" />
    <path d="M12 5.25h-1.5a2 2 0 0 0-2 2v9.5a2 2 0 0 0 2 2H12" />
    <path d="M5.5 8.5H4.25A1.75 1.75 0 0 0 2.5 10.25v3.5A1.75 1.75 0 0 0 4.25 15.5H5.5" />
    <path d="M12.5 8.5h7.25a1.75 1.75 0 0 1 1.75 1.75v3.5a1.75 1.75 0 0 1-1.75 1.75H12.5" />
  </>
))

export const Scissors = customIcon('Scissors', () => (
  <>
    <circle cx="6.5" cy="6.5" r="2.75" />
    <circle cx="6.5" cy="17.5" r="2.75" />
    <path d="M19.5 5 8.6 15.4M14 14l5.5 5M8.6 8.6 12 12" />
  </>
))

export const Undo2 = customIcon('Undo2', () => (
  <>
    <path d="M8.5 13.25 4 8.75l4.5-4.5" />
    <path d="M4.25 8.75H15a4.75 4.75 0 0 1 0 9.5H11" />
  </>
))

export const Redo2 = customIcon('Redo2', () => (
  <>
    <path d="m15.5 13.25 4.5-4.5-4.5-4.5" />
    <path d="M19.75 8.75H9a4.75 4.75 0 0 0 0 9.5h4" />
  </>
))

export const RotateCcw = customIcon('RotateCcw', () => (
  <>
    <path d="M4.25 12a7.75 7.75 0 1 0 2.2-5.45L4.25 8.75" />
    <path d="M4.25 4.5v4.25h4.25" />
  </>
))

export const Mic = customIcon('Mic', () => (
  <>
    <rect x="8.75" y="3.5" width="6.5" height="10.5" rx="3.25" />
    <path d="M5.75 11.25a6.25 6.25 0 0 0 12.5 0M12 17.5v3.25M8.75 20.75h6.5" />
  </>
))

export const Ruler = customIcon('Ruler', () => (
  <>
    <path d="M21.3 15.3a2.4 2.4 0 0 1 0 3.4l-2.6 2.6a2.4 2.4 0 0 1-3.4 0L2.7 8.7a2.41 2.41 0 0 1 0-3.4l2.6-2.6a2.41 2.41 0 0 1 3.4 0Z" />
    <path d="m14.5 12.5 2-2" />
    <path d="m11.5 9.5 2-2" />
    <path d="m8.5 6.5 2-2" />
    <path d="m17.5 15.5 2-2" />
  </>
))
