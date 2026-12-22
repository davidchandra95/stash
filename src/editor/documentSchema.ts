import { getSchema, type JSONContent } from '@tiptap/core'
import type { Node as PMNode } from '@tiptap/pm/model'
import { writingExtensions } from './extensions'
import { markdownExtensions } from './markdown'

// Search validates immutable documents without constructing an editor. These
// extension sets are fixed; rebuilding their schemas for each body is needless.
let nativeSchema: ReturnType<typeof getSchema> | undefined
let markdownSchema: ReturnType<typeof getSchema> | undefined

export function documentSchema(markdown: boolean) {
  return markdown
    ? (markdownSchema ??= getSchema(markdownExtensions))
    : (nativeSchema ??= getSchema(writingExtensions))
}

// One-shot handoff so a document validated during a read is not parsed and
// checked a second time immediately afterward (e.g. readSearchNote -> searchDocument).
// Consuming removes the entry so parsed trees are never retained globally.
const validatedDocs = new WeakMap<JSONContent, { markdown: boolean; doc: PMNode }>()

export function validateDocumentNode(content: JSONContent, markdown: boolean): PMNode {
  const doc = documentSchema(markdown).nodeFromJSON(content)
  doc.check()
  return doc
}

export function rememberValidatedDocument(
  content: JSONContent,
  markdown: boolean,
  doc: PMNode,
) {
  validatedDocs.set(content, { markdown, doc })
}

export function consumeValidatedDocument(
  content: JSONContent,
  markdown: boolean,
): PMNode | undefined {
  const entry = validatedDocs.get(content)
  if (!entry || entry.markdown !== markdown) return undefined
  validatedDocs.delete(content)
  return entry.doc
}
