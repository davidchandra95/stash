# Third-party notices

`Sources/StashDocument` is a Swift port of parts of these projects, so the native
editor follows the same document rules as the TipTap editor:

- [ProseMirror](https://prosemirror.net) (model, state, transform, commands,
  schema-list and history). Copyright (C) 2015-2017 by Marijn Haverbeke
  <marijn@haverbeke.berlin> and others.
- [prosemirror-tables](https://github.com/ProseMirror/prosemirror-tables) (table
  editing). Copyright (C) 2015-2016 by Marijn Haverbeke <marijnh@gmail.com>
  and others.
- [Tiptap](https://tiptap.dev) (list, block and mark commands). Copyright (c)
  Tiptap GmbH.

Both are available under the MIT License:

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in the
Software without restriction, including without limitation the rights to use, copy,
modify, merge, publish, distribute, sublicense, and/or sell copies of the Software,
and to permit persons to whom the Software is furnished to do so, subject to the
following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A
PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF
CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE
OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

## Interface font

[Inter](https://github.com/rsms/inter) is bundled under the SIL Open
Font License 1.1. The app includes `Sources/Stash/Resources/Inter-OFL.txt`.

## Icons

`Sources/Stash/Resources/icons.json` has the shapes of icons from
[Lucide](https://lucide.dev). Copyright (c) 2026 Lucide Icons and Contributors,
under the ISC License. Some of them come from [Feather](https://feathericons.com),
copyright (c) 2013-present Cole Bemis, under the MIT License. The full text of both
is in `Sources/Stash/Resources/icons-license.txt`, which is also copied into the app.

## Code highlighting

The native app bundles Highlight.js with the same twelve language grammars as the web
editor. Its license is in `Sources/StashEditor/Resources/highlight-license.txt` and
ships with the app. Run `node macos/bundle-highlighter.mjs` after `npm ci` to rebuild it.
