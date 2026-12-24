// @vitest-environment jsdom
import { Editor } from '@tiptap/core'
import { readFileSync, writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { resolve } from 'node:path'
import { expect, it } from 'vitest'
import { writingExtensions } from '../../src/editor/extensions'

/** Exports the domain endings that linkifyjs knows, such as `com`. */
it('writes domains.txt', () => {
  const source = readFileSync(createRequire(import.meta.url).resolve('linkifyjs'), 'utf8')
  const decode = (name: string) => {
    const words: string[] = []
    const letters: string[] = []
    const encoded = new RegExp(`${name} = '([^']+)'`).exec(source)![1]
    // Letters lead to the next word. A number ends a word and says how many letters to drop.
    for (const [part] of encoded.matchAll(/\d+|\D/gu)) {
      if (!/\d/.test(part)) letters.push(...part.split(''))
      else {
        words.push(letters.join(''))
        letters.length -= Number(part)
      }
    }
    return words
  }
  const domains = [...decode('encodedTlds'), ...decode('encodedUtlds')]
  expect(domains).toContain('com')
  writeFileSync(
    resolve('macos/Sources/StashDocument/Resources/domains.txt'),
    domains.sort().join('\n') + '\n',
  )
})

const hosts = ['example.com', 'Example.COM', 'a-b.co.uk', 'x--y.dev', 'sub.example.org', '1.com']
hosts.push('foo1.com', 'localhost', '192.168.0.1', 'münchen.de', 'пример.рф', 'example.com1')
hosts.push('notes.md', 'file.txt', 'example', 'a_b.com', '-a.com', 'a-.com', 'x.co-m', 'a..com')
const ends = ['', ':80', ':3000/', '/', '/a', '/a/b.html', '/a?b=c&d=e', '?q=1', '#top', '/a#top']
ends.push(
  '/a(b)',
  '/a(b',
  '/(a.)',
  '/a)',
  '/a%',
  '/a%20b',
  '/a.',
  '/a,b',
  '/é',
  '/a[1]',
  '/~x',
  '//',
)
const around = [
  ['', ''],
  ['(', ')'],
  ['[', ']'],
  ['"', '"'],
  ['', '.'],
  ['', '!?'],
  ['(', ').'],
  ['<', '>'],
]
around.push(["'", "',"], ['', ')'], ['x:', ''], ['', "'s"])
const starts = ['', 'http://', 'https://', 'HTTPS://', 'ftp://', 'file://', 'upnote2://', 'mailto:']
starts.push(
  'http:/',
  'me@',
  'me.too+1@',
  'http://me@',
  'tel:',
  'mailto:me@',
  'file:',
  'mailto:?',
  '.a@',
  'a_b@',
)

/** Every word that the editor makes a link of when a space is typed after it, and what it leads to. */
it('writes links.json', () => {
  const e = new Editor({ extensions: writingExtensions, content: '<p></p>' })
  const words: [string, number, number, string][] = []
  const text: string[] = []
  const all = new Set<string>()
  for (const start of starts)
    for (const host of hosts)
      for (const end of ends) for (const [a, b] of around) all.add(a + start + host + end + b)
  // Every combination takes minutes. A fixed part of them covers each piece many times.
  ;[...all].forEach((word, index) => {
    if (index % 13) return
    e.commands.setContent({
      type: 'doc',
      content: [{ type: 'paragraph', content: [{ type: 'text', text: word }] }],
    })
    e.view.dispatch(e.state.tr.insertText(' ', word.length + 1))
    let found = false
    e.state.doc.descendants((node, pos) => {
      const href = node.marks.find((mark) => mark.type.name === 'link')?.attrs.href
      if (!href) return
      words.push([word, pos - 1, pos - 1 + node.nodeSize, href])
      found = true
    })
    if (!found) text.push(word)
  })
  e.destroy()
  expect(words.length).toBeGreaterThan(100)
  writeFileSync(
    resolve('fixtures/editor/links.json'),
    '{\n"links": [\n' +
      words.map((word) => JSON.stringify(word)).join(',\n') +
      '\n],\n"text": [\n' +
      text.map((word) => JSON.stringify(word)).join(',\n') +
      '\n]\n}\n',
  )
})
