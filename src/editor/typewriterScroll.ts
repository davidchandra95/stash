import { Extension, type Editor } from '@tiptap/core'
import { Plugin, PluginKey } from '@tiptap/pm/state'

const enabledByEditor = new WeakMap<Editor, boolean>()
export const typewriterScrollKey = new PluginKey('typewriterScroll')

/** Comfortable vertical anchor inside the scroll pane (45% from top). */
export const TYPEWRITER_ANCHOR_RATIO = 0.45
const DEADZONE_PX = 4

export function setTypewriterScroll(editor: Editor, enabled: boolean) {
  enabledByEditor.set(editor, enabled)
}

export function isTypewriterScrollEnabled(editor: Editor) {
  return !!enabledByEditor.get(editor)
}

export function centerCaretInScrollPane(editor: Editor) {
  if (editor.isDestroyed || !editor.isFocused) return
  const { selection } = editor.state
  if (!selection.empty) return
  const scroll = editor.view.dom.closest<HTMLElement>('.note-scroll')
  if (!scroll || scroll.clientHeight <= 0) return
  let coords: { top: number; bottom: number }
  try {
    coords = editor.view.coordsAtPos(selection.head)
  } catch {
    return
  }
  const rect = scroll.getBoundingClientRect()
  const caretMid = (coords.top + coords.bottom) / 2
  const targetY = rect.top + rect.height * TYPEWRITER_ANCHOR_RATIO
  const delta = caretMid - targetY
  if (Math.abs(delta) <= DEADZONE_PX) return
  scroll.scrollTop = Math.max(0, scroll.scrollTop + delta)
}

/**
 * Optional typewriter scrolling: keeps the active line near vertical center while typing or
 * navigating by keyboard. Pointer clicks and drags are ignored so the document never jumps
 * underneath the cursor.
 */
export const TypewriterScroll = Extension.create({
  name: 'typewriterScroll',
  addProseMirrorPlugins() {
    const editor = this.editor
    let pointerDown = false
    let frame = 0

    const schedule = () => {
      if (frame) return
      frame = requestAnimationFrame(() => {
        frame = 0
        if (!enabledByEditor.get(editor) || pointerDown) return
        centerCaretInScrollPane(editor)
      })
    }

    return [
      new Plugin({
        key: typewriterScrollKey,
        view(view) {
          const dom = view.dom
          const onPointerDown = () => {
            pointerDown = true
          }
          const onPointerUp = () => {
            pointerDown = false
          }
          dom.addEventListener('pointerdown', onPointerDown)
          window.addEventListener('pointerup', onPointerUp)
          window.addEventListener('pointercancel', onPointerUp)
          return {
            update(_view, prevState) {
              if (!enabledByEditor.get(editor) || pointerDown) return
              if (
                prevState.doc === view.state.doc &&
                prevState.selection.eq(view.state.selection)
              )
                return
              schedule()
            },
            destroy() {
              if (frame) cancelAnimationFrame(frame)
              frame = 0
              dom.removeEventListener('pointerdown', onPointerDown)
              window.removeEventListener('pointerup', onPointerUp)
              window.removeEventListener('pointercancel', onPointerUp)
            },
          }
        },
      }),
    ]
  },
})
