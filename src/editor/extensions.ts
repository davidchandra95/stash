import { KeyboardShortcuts } from './shortcuts'
import { FindInNote, NavigationReveal } from './noteTools'
import Code from '@tiptap/extension-code'
import { Collapsible, CollapsibleHeader, CollapsibleBody } from './collapsibles'
import { HeadingFolds } from './headingFolds'
import { HeadingNumbers } from './headingNumbers'
import { BlockHighlight } from './blocks'
import { TextStyleKit } from '@tiptap/extension-text-style'
import TextAlign from '@tiptap/extension-text-align'
import Subscript from '@tiptap/extension-subscript'
import Superscript from '@tiptap/extension-superscript'
import { MixedList, MixedListItem } from './mixedLists'
import { InlineCheckbox, ContainerColors, SessionImage, ReadableColor } from './richNodes'
import { ImageClipboard } from './images'
import { ShortcutStarterKit as StarterKit } from './shortcuts'
import { TableKit } from '@tiptap/extension-table'
import { CodeBlock } from './codeBlock'
import Placeholder from '@tiptap/extension-placeholder'
import Highlight from '@tiptap/extension-highlight'
import Typography from '@tiptap/extension-typography'
import { createLowlight } from 'lowlight'
import bash from 'highlight.js/lib/languages/bash'
import css from 'highlight.js/lib/languages/css'
import go from 'highlight.js/lib/languages/go'
import javascript from 'highlight.js/lib/languages/javascript'
import json from 'highlight.js/lib/languages/json'
import markdown from 'highlight.js/lib/languages/markdown'
import python from 'highlight.js/lib/languages/python'
import rust from 'highlight.js/lib/languages/rust'
import sql from 'highlight.js/lib/languages/sql'
import typescript from 'highlight.js/lib/languages/typescript'
import xml from 'highlight.js/lib/languages/xml'
import yaml from 'highlight.js/lib/languages/yaml'
import { Typing } from './typing'
import { AutoLinkPunctuation } from './links'
import { NoteReference } from './noteReferences'
import { TaskReference } from './taskReferences'
import { BodyTagMark } from './tagMark'
import { BodyTags } from './bodyTags'
import { Slash } from './slash'
import { Clipboard } from './clipboard'
import { CursorLayer } from './cursor'
import { TypewriterScroll } from './typewriterScroll'
import { SelectionHighlight } from './selectionHighlight'
import { Drawing } from '../drawing/node'
export const writingExtensions = [
  Drawing,
  KeyboardShortcuts,
  CursorLayer,
  TypewriterScroll,
  SelectionHighlight,
  FindInNote,
  NavigationReveal,
  HeadingFolds,
  HeadingNumbers,
  BlockHighlight,
  StarterKit.configure({
    codeBlock: false,
    code: false,
    bulletList: false,
    orderedList: false,
    listItem: false,
    listKeymap: {
      listTypes: [{ itemName: 'mixedListItem', wrapperNames: ['mixedList'] }],
    },
    link: { openOnClick: false, protocols: ['file', 'upnote2'] },
  }),
  TableKit.configure({ table: { resizable: true } }),
  CodeBlock.configure({
    lowlight: createLowlight({
      bash,
      css,
      go,
      javascript,
      json,
      markdown,
      python,
      rust,
      sql,
      typescript,
      xml,
      yaml,
    }),
    defaultLanguage: 'plaintext',
    exitOnTripleEnter: false,
    enableTabIndentation: true,
  }),
  MixedList,
  MixedListItem,
  Collapsible,
  CollapsibleHeader,
  CollapsibleBody,
  Placeholder.configure({ placeholder: 'Write something, or type / for commands' }),
  Code.extend({ excludes: '', addKeyboardShortcuts: () => ({}) }),
  TextStyleKit.configure({ color: false }),
  ReadableColor,
  TextAlign.configure({ types: ['heading', 'paragraph'] }),
  Subscript.extend({ addKeyboardShortcuts: () => ({}) }),
  Superscript.extend({ addKeyboardShortcuts: () => ({}) }),
  InlineCheckbox,
  ContainerColors,
  SessionImage,
  ImageClipboard,
  Highlight.extend({ addKeyboardShortcuts: () => ({}) }).configure({ multicolor: true }),
  Typography,
  Typing,
  AutoLinkPunctuation,
  BodyTagMark,
  BodyTags,
  Slash,
  NoteReference,
  TaskReference,
  Clipboard,
]
