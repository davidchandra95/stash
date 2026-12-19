import { checkboxAriaChecked, checkboxGlyph, nextCheckboxState } from './checkbox'
import { createSymmetricImageNodeView } from './imageResize'
import { Color } from '@tiptap/extension-text-style'
import { Extension, Node, mergeAttributes } from '@tiptap/core'
import Image from '@tiptap/extension-image'
export const InlineCheckbox = Node.create({
  name: 'inlineCheckbox',
  inline: true,
  group: 'inline',
  atom: true,
  addAttributes() {
    return {
      checked: {
        default: false,
        parseHTML: (e) => e.getAttribute('data-checked') === 'true',
        renderHTML: (a) => ({ 'data-checked': String(a.checked) }),
      },
      doing: {
        default: false,
        parseHTML: (e) =>
          e.getAttribute('data-doing') === 'true' && e.getAttribute('data-checked') !== 'true',
        renderHTML: (a) => (a.doing && !a.checked ? { 'data-doing': 'true' } : {}),
      },
    }
  },
  parseHTML() {
    return [{ tag: 'span[data-type="inlineCheckbox"]' }]
  },
  renderHTML({ HTMLAttributes }) {
    return [
      'span',
      mergeAttributes(HTMLAttributes, { 'data-type': 'inlineCheckbox' }),
      HTMLAttributes['data-checked'] === 'true'
        ? '☑'
        : HTMLAttributes['data-doing'] === 'true'
          ? '◐'
          : '☐',
    ]
  },
  addNodeView() {
    return ({ node, editor, getPos }) => {
      const dom = document.createElement('button')
      dom.type = 'button'
      dom.className = 'inline-checkbox'
      dom.contentEditable = 'false'
      dom.append(checkboxGlyph())
      dom.setAttribute('role', 'checkbox')
      dom.setAttribute('aria-label', 'Inline checkbox')
      const update = (next: typeof node) => {
        if (next.type.name !== 'inlineCheckbox') return false
        node = next
        dom.dataset.checked = String(node.attrs.checked)
        const isDoing = Boolean(node.attrs.doing) && !node.attrs.checked
        if (isDoing) dom.dataset.doing = 'true'
        else delete dom.dataset.doing
        dom.setAttribute(
          'aria-checked',
          checkboxAriaChecked({ checked: Boolean(node.attrs.checked), doing: isDoing }),
        )
        return true
      }
      dom.onmousedown = (e) => e.preventDefault()
      dom.onclick = (e) => {
        const pos = getPos()
        if (editor.isEditable && typeof pos === 'number')
          editor.view.dispatch(
            editor.state.tr.setNodeMarkup(pos, undefined, {
              ...node.attrs,
              ...nextCheckboxState(
                { checked: Boolean(node.attrs.checked), doing: Boolean(node.attrs.doing) },
                e.shiftKey,
              ),
            }),
          )
      }
      update(node)
      return { dom, update }
    }
  },
})
export const ContainerColors = Extension.create({
  name: 'containerColors',
  addGlobalAttributes() {
    return [
      {
        types: ['blockquote', 'tableCell', 'tableHeader'],
        attributes: {
          backgroundColor: {
            default: null,
            parseHTML: (e) => e.style.backgroundColor || null,
            renderHTML: (a) =>
              a.backgroundColor ? { style: `background-color: ${a.backgroundColor}` } : {},
          },
        },
      },
    ]
  },
})
export const SessionImage = Image.configure({
  inline: true,
  allowBase64: true,
  resize: { enabled: true, minWidth: 32, minHeight: 24, alwaysPreserveAspectRatio: true },
}).extend({
  addNodeView() {
    if (!this.options.resize || !this.options.resize.enabled || typeof document === 'undefined')
      return null
    const minWidth = this.options.resize.minWidth ?? 32
    const minHeight = this.options.resize.minHeight ?? 24
    return ({ node, getPos, HTMLAttributes, editor }) =>
      createSymmetricImageNodeView({
        node,
        editor,
        getPos,
        HTMLAttributes,
        extensionHTMLAttributes: this.options.HTMLAttributes,
        name: this.name,
        minWidth,
        minHeight,
      })
  },
})

// Keep the chosen color in the document; adapt its screen presentation in dark mode.
export const ReadableColor = Color.extend({
  addGlobalAttributes() {
    return [
      {
        types: ['textStyle'],
        attributes: {
          color: {
            default: null,
            parseHTML: (e) => e.style.getPropertyValue('--ink') || e.style.color || null,
            renderHTML: (a) => (a.color ? { style: `color: ${a.color}; --ink: ${a.color}` } : {}),
          },
        },
      },
    ]
  },
})
