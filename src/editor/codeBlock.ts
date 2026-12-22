import CodeBlockLowlight from '@tiptap/extension-code-block-lowlight'
import type { Node as PMNode } from '@tiptap/pm/model'
import { Plugin, PluginKey } from '@tiptap/pm/state'
import { Decoration, DecorationSet } from '@tiptap/pm/view'
import { renderMermaid } from './mermaid'

const isMermaid = (language: unknown) =>
  typeof language === 'string' && language.trim().toLowerCase() === 'mermaid'

type HastNode = {
  value?: string
  properties?: { className?: string[] }
  children?: HastNode[]
}
type HighlightSpan = { from: number; to: number; className: string }
type LowlightApi = {
  highlight: (language: string, value: string) => { value?: HastNode[]; children?: HastNode[] }
  listLanguages: () => string[]
  registered?: (aliasOrLanguage: string) => boolean
}

function collectSpans(
  nodes: HastNode[],
  inherited: string[],
  offset: { pos: number },
  spans: HighlightSpan[],
) {
  for (const node of nodes) {
    const classes = node.properties?.className?.length
      ? [...inherited, ...node.properties.className]
      : inherited
    if (node.children) {
      collectSpans(node.children, classes, offset, spans)
    } else if (node.value) {
      const from = offset.pos
      const to = from + node.value.length
      offset.pos = to
      if (classes.length) spans.push({ from, to, className: classes.join(' ') })
    }
  }
}

function createIncrementalLowlightPlugin({
  name,
  lowlight,
  defaultLanguage,
}: {
  name: string
  lowlight: LowlightApi
  defaultLanguage: string | null
}) {
  const key = new PluginKey<DecorationSet>('lowlight')
  const registeredCache = new Map<string, boolean>()
  const knownLanguages = new Set<string>(lowlight.listLanguages())
  const spanCache = new WeakMap<PMNode, readonly HighlightSpan[]>()

  const isRegistered = (language: string) => {
    const cached = registeredCache.get(language)
    if (cached !== undefined) return cached
    const ok = knownLanguages.has(language) || Boolean(lowlight.registered?.(language))
    registeredCache.set(language, ok)
    return ok
  }

  const blockDecorations = (node: PMNode, pos: number, out: Decoration[]) => {
    let spans = spanCache.get(node)
    if (!spans) {
      const raw = node.attrs.language || defaultLanguage
      const language = typeof raw === 'string' ? raw.trim().toLowerCase() : ''
      if (!language || language === 'plaintext' || language === 'mermaid' || !isRegistered(language)) {
        spans = []
      } else {
        const result = lowlight.highlight(language, node.textContent)
        const parsed: HighlightSpan[] = []
        collectSpans(result.value ?? result.children ?? [], [], { pos: 0 }, parsed)
        spans = parsed
      }
      spanCache.set(node, spans)
    }
    const base = pos + 1
    for (const span of spans) {
      out.push(Decoration.inline(base + span.from, base + span.to, { class: span.className }))
    }
  }

  const buildAll = (doc: PMNode) => {
    const decorations: Decoration[] = []
    doc.descendants((node, pos) => {
      if (node.type.name === name) {
        blockDecorations(node, pos, decorations)
        return false
      }
      return !node.isTextblock
    })
    return DecorationSet.create(doc, decorations)
  }

  return new Plugin({
    key,
    state: {
      init: (_, { doc }) => buildAll(doc),
      apply: (tr, previous) => {
        if (!tr.docChanged) return previous
        let set = previous.map(tr.mapping, tr.doc)
        const docSize = tr.doc.content.size
        const ranges: { from: number; to: number }[] = []
        const record = (rawFrom: number, rawTo: number) => {
          let from = Math.max(0, Math.min(rawFrom, docSize))
          let to = Math.max(from, Math.min(rawTo, docSize))
          const $from = tr.doc.resolve(from)
          for (let d = $from.depth; d > 0; d--) {
            if ($from.node(d).type.name === name) {
              from = Math.min(from, $from.before(d))
              to = Math.max(to, $from.after(d))
              break
            }
          }
          const $to = tr.doc.resolve(to)
          for (let d = $to.depth; d > 0; d--) {
            if ($to.node(d).type.name === name) {
              from = Math.min(from, $to.before(d))
              to = Math.max(to, $to.after(d))
              break
            }
          }
          ranges.push({ from, to })
        }

        tr.steps.forEach((step, index) => {
          const rest = tr.mapping.slice(index + 1)
          let mappedAny = false
          step.getMap().forEach((_oldStart, _oldEnd, newStart, newEnd) => {
            mappedAny = true
            record(rest.map(newStart, -1), rest.map(newEnd, 1))
          })
          if (!mappedAny && 'pos' in step && typeof (step as { pos?: unknown }).pos === 'number') {
            const pos = (step as { pos: number }).pos
            record(rest.map(pos, -1), rest.map(pos + 1, 1))
          }
        })

        if (!ranges.length) return set
        ranges.sort((a, b) => a.from - b.from)
        const merged: { from: number; to: number }[] = []
        for (const range of ranges) {
          const last = merged.at(-1)
          if (last && range.from <= last.to) last.to = Math.max(last.to, range.to)
          else merged.push(range)
        }

        const touched = new Map<number, PMNode>()
        for (const { from, to } of merged) {
          const stale = set.find(from, to)
          if (stale.length) set = set.remove(stale)
          tr.doc.nodesBetween(from, to, (node, pos) => {
            if (node.type.name === name) {
              touched.set(pos, node)
              return false
            }
            return !node.isTextblock
          })
        }

        if (!touched.size) return set
        const additions: Decoration[] = []
        for (const [pos, node] of touched) blockDecorations(node, pos, additions)
        return additions.length ? set.add(tr.doc, additions) : set
      },
    },
    props: {
      decorations(state) {
        return key.getState(state)
      },
    },
  })
}

export const CodeBlock = CodeBlockLowlight.extend({
  addProseMirrorPlugins() {
    const lowlight = this.options.lowlight as LowlightApi | undefined
    if (!lowlight || typeof lowlight.highlight !== 'function') return []
    return [
      createIncrementalLowlightPlugin({
        name: this.name,
        lowlight,
        defaultLanguage: this.options.defaultLanguage ?? null,
      }),
    ]
  },
  addNodeView() {
    return ({ node, editor }) => {
      let current = node
      const diagram = isMermaid(node.attrs.language)
      const pre = document.createElement('pre')
      const code = document.createElement('code')
      const actions = document.createElement('div')
      actions.className = 'code-block-actions'
      actions.contentEditable = 'false'
      const langBadge = document.createElement('span')
      langBadge.className = 'code-block-lang'
      const copyBtn = document.createElement('button')
      copyBtn.type = 'button'
      copyBtn.className = 'code-block-copy'
      copyBtn.setAttribute('aria-label', 'Copy code')
      copyBtn.textContent = 'Copy'
      let copyTimer: ReturnType<typeof setTimeout> | undefined
      const onCopy = (event: MouseEvent) => {
        event.preventDefault()
        event.stopPropagation()
        const text = current.textContent
        const markCopied = () => {
          copyBtn.textContent = 'Copied'
          copyBtn.dataset.copied = 'true'
          clearTimeout(copyTimer)
          copyTimer = setTimeout(() => {
            copyBtn.textContent = 'Copy'
            delete copyBtn.dataset.copied
          }, 1500)
        }
        const clip = navigator.clipboard
        if (clip?.writeText) void clip.writeText(text).then(markCopied, () => {})
      }
      copyBtn.addEventListener('click', onCopy)
      actions.append(langBadge, copyBtn)
      pre.append(code, actions)

      const languageClass = () => {
        const lang = typeof current.attrs.language === 'string' ? current.attrs.language.trim() : ''
        code.className = lang ? `${this.options.languageClassPrefix}${lang}` : ''
        langBadge.textContent = lang && lang.toLowerCase() !== 'plaintext' ? lang : ''
        langBadge.hidden = !langBadge.textContent
      }
      languageClass()
      if (!diagram)
        return {
          dom: pre,
          contentDOM: code,
          update(next) {
            if (next.type !== current.type || isMermaid(next.attrs.language)) return false
            current = next
            languageClass()
            return true
          },
          stopEvent(event) {
            return event.target instanceof Node && actions.contains(event.target)
          },
          ignoreMutation(mutation) {
            return mutation.type !== 'selection' && actions.contains(mutation.target)
          },
          destroy() {
            clearTimeout(copyTimer)
            copyBtn.removeEventListener('click', onCopy)
          },
        }

      const dom = document.createElement('div')
      dom.className = 'mermaid-block'
      const preview = document.createElement('div')
      preview.className = 'mermaid-preview'
      preview.contentEditable = 'false'
      preview.setAttribute('role', 'figure')
      preview.setAttribute('aria-label', 'Mermaid diagram')
      dom.append(pre, preview)
      let alive = true
      let version = 0
      let timer: ReturnType<typeof setTimeout>
      let appearance = ''
      const appearanceKey = () => {
        const style = getComputedStyle(editor.view.dom)
        return [
          style.fontFamily,
          ...['--text', '--bg-code', '--text-3', '--link'].map((token) =>
            style.getPropertyValue(token),
          ),
          editor.view.dom.closest('[data-theme]')?.getAttribute('data-theme'),
        ].join('\n')
      }
      const message = (text: string, error = false) => {
        const status = document.createElement('span')
        status.setAttribute('role', 'status')
        status.textContent = text
        preview.replaceChildren(status)
        preview.classList.toggle('mermaid-error', error)
      }
      const observer = new MutationObserver(() => {
        if (appearance !== appearanceKey()) schedule()
      })
      const schedule = () => {
        clearTimeout(timer)
        const request = ++version
        const source = current.textContent
        preview.setAttribute('aria-busy', String(!!source.trim()))
        if (!source.trim() || !preview.querySelector('svg'))
          message(
            source.trim() ? 'Rendering diagram…' : 'Write Mermaid code above to see a diagram.',
          )
        timer = setTimeout(async () => {
          appearance = appearanceKey()
          observer.disconnect()
          // Editor sessions can start detached and later move between hosts.
          for (
            let parent: HTMLElement | null = editor.view.dom;
            parent;
            parent = parent.parentElement
          )
            observer.observe(parent, {
              attributes: true,
              attributeFilter: ['data-theme', 'data-ui', 'data-tint', 'data-surface', 'style'],
            })
          if (!source.trim()) return
          try {
            const svg = await renderMermaid(source, editor.view.dom)
            if (alive && request === version) {
              preview.innerHTML = svg
              preview.classList.remove('mermaid-error')
            }
          } catch (error) {
            if (alive && request === version)
              message(
                `Unable to render diagram.\n${error instanceof Error ? error.message : String(error)}`,
                true,
              )
          } finally {
            if (alive && request === version) preview.setAttribute('aria-busy', 'false')
          }
        }, 200)
      }
      schedule()
      return {
        dom,
        contentDOM: code,
        update(next) {
          if (next.type !== current.type || !isMermaid(next.attrs.language)) return false
          const changed = next.textContent !== current.textContent
          current = next
          languageClass()
          if (changed) schedule()
          return true
        },
        stopEvent(event) {
          return event.target instanceof Node && actions.contains(event.target)
        },
        ignoreMutation(mutation) {
          return (
            mutation.type !== 'selection' &&
            (preview.contains(mutation.target) || actions.contains(mutation.target))
          )
        },
        destroy() {
          alive = false
          version++
          clearTimeout(timer)
          clearTimeout(copyTimer)
          copyBtn.removeEventListener('click', onCopy)
          observer.disconnect()
        },
      }
    }
  },
})
