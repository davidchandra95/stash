import { expect, it } from 'vitest'
import { getSchema } from '@tiptap/core'
import { writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { writingExtensions } from '../../src/editor/extensions'

/** Exports the note format, so the native editor reads the same schema instead of a copy. */
it('writes schema.json', () => {
  const schema = getSchema(writingExtensions)
  const attrs = (type: any) =>
    Object.entries(type.attrs).map(([name, attr]: any) =>
      attr.hasDefault ? { name, default: attr.default ?? null } : { name, required: true },
    )
  const flags = (spec: any, names: string[]) =>
    Object.fromEntries(names.filter((name) => spec[name]).map((name) => [name, true]))
  const nodes = Object.values(schema.nodes).map((type: any) => ({
    name: type.name,
    content: type.spec.content ?? '',
    group: type.spec.group ?? '',
    ...(typeof type.spec.marks === 'string' ? { marks: type.spec.marks } : {}),
    ...flags(type.spec, ['inline', 'atom', 'code', 'defining', 'isolating']),
    ...(type.spec.selectable === false ? { selectable: false } : {}),
    ...(type.spec.whitespace ? { whitespace: type.spec.whitespace } : {}),
    ...(type.spec.tableRole ? { tableRole: type.spec.tableRole } : {}),
    attrs: attrs(type),
  }))
  // Marks are stored in rank order.
  const marks = Object.values(schema.marks).map((type: any) => ({
    name: type.name,
    ...(type.spec.inclusive === false ? { inclusive: false } : {}),
    ...(typeof type.spec.excludes === 'string' ? { excludes: type.spec.excludes } : {}),
    ...(type.spec.group ? { group: type.spec.group } : {}),
    attrs: attrs(type),
  }))
  expect((schema as any).linebreakReplacement).toBeTruthy()
  writeFileSync(
    resolve('fixtures/editor/schema.json'),
    JSON.stringify(
      {
        top: schema.topNodeType.name,
        linebreakReplacement: (schema as any).linebreakReplacement?.name ?? null,
        nodes,
        marks,
      },
      null,
      2,
    ) + '\n',
  )
})
