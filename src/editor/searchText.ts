import type { Node } from '@tiptap/pm/model'

export type TextMatch = { from: number; to: number }
export type TextSegment = {
  text: string
  from: number
  to: number
  atom?: boolean
  nodeType?: string
}
export type DocumentMatch = TextMatch & {
  segment: TextSegment
  offset: number
  endOffset: number
  atom?: boolean
}
export type ReferenceLabel = (id: string, fallback: string) => string

let cachedQuery = ''
let cachedPattern: RegExp | null = null

/** A query of several words is its words joined by this character, longest match first. */
export const TERM_SEPARATOR = '\u001f'

function literalPattern(query: string): RegExp {
  if (query !== cachedQuery || !cachedPattern) {
    cachedQuery = query
    const terms = query
      .split(TERM_SEPARATOR)
      .filter(Boolean)
      .sort((a, b) => b.length - a.length)
      .map((term) => term.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))
    cachedPattern = new RegExp(terms.length ? terms.join('|') : '(?!)', 'giu')
  }
  cachedPattern.lastIndex = 0
  return cachedPattern
}

export function literalMatches(text: string, query: string): TextMatch[] {
  if (!query) return []
  const pattern = literalPattern(query)
  const matches: TextMatch[] = []
  let match: RegExpExecArray | null
  while ((match = pattern.exec(text)) !== null) {
    matches.push({ from: match.index, to: match.index + match[0].length })
    if (match[0].length === 0) pattern.lastIndex++
  }
  return matches
}

// Each segment is a searchable run with stable document positions. Formatting
// does not split text; blocks, hard breaks, and inline atoms do.
export function documentText(doc: Node, referenceLabel?: ReferenceLabel): TextSegment[] {
  const segments: TextSegment[] = []
  const atom = (node: Node, pos: number) => {
    const text =
      node.type.name === 'rawMarkdown'
        ? String(node.attrs.source ?? '')
        : node.type.name === 'noteReference'
          ? (referenceLabel?.(node.attrs.noteId, node.attrs.fallbackTitle) ??
            node.attrs.fallbackTitle)
          : node.type.name === 'taskReference'
            ? String(node.attrs.fallbackTitle ?? '')
            : ''
    if (text)
      segments.push({
        text,
        from: pos,
        to: pos + node.nodeSize,
        atom: true,
        nodeType: node.type.name,
      })
  }
  doc.descendants((node, pos) => {
    if (node.isAtom && !node.isText) {
      atom(node, pos)
      return false
    }
    if (!node.isTextblock) return
    let text = '',
      start = pos + 1
    const flush = () => {
      if (text) segments.push({ text, from: start, to: start + text.length })
      text = ''
    }
    node.forEach((child, offset) => {
      if (child.isText) {
        if (!text) start = pos + 1 + offset
        text += child.text!
      } else {
        flush()
        atom(child, pos + 1 + offset)
      }
    })
    flush()
    return false
  })
  return segments
}

export function segmentMatches(segments: TextSegment[], query: string): DocumentMatch[] {
  if (!query) return []
  const results: DocumentMatch[] = []
  for (const segment of segments) {
    const pattern = literalPattern(query)
    let match: RegExpExecArray | null
    while ((match = pattern.exec(segment.text)) !== null) {
      const from = match.index
      const to = from + match[0].length
      results.push({
        from: segment.atom ? segment.from : segment.from + from,
        to: segment.atom ? segment.to : segment.from + to,
        segment,
        offset: from,
        endOffset: to,
        ...(segment.atom ? { atom: true } : {}),
      })
      if (match[0].length === 0) pattern.lastIndex++
    }
  }
  return results
}

export function documentMatches(
  doc: Node,
  query: string,
  referenceLabel?: ReferenceLabel,
): DocumentMatch[] {
  return query ? segmentMatches(documentText(doc, referenceLabel), query) : []
}
