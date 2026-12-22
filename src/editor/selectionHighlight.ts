import { Extension } from '@tiptap/core'
import { AllSelection, Plugin, PluginKey, Selection, TextSelection } from '@tiptap/pm/state'
import { Decoration, DecorationSet } from '@tiptap/pm/view'

const selectionHighlightKey = new PluginKey<{ defer: boolean }>('selectionHighlight')

function paintsInlineSelection(selection: Selection) {
  return (
    !selection.empty && (selection instanceof TextSelection || selection instanceof AllSelection)
  )
}

export const SelectionHighlight = Extension.create({
  name: 'selectionHighlight',
  addProseMirrorPlugins() {
    return [
      new Plugin({
        key: selectionHighlightKey,
        state: {
          init: () => ({ defer: false }),
          apply(tr, value) {
            const defer = tr.getMeta(selectionHighlightKey)
            if (typeof defer === 'boolean') return { defer }
            if (tr.docChanged && value.defer) return { defer: false }
            return value
          },
        },
        view(view) {
          const document = view.dom.ownerDocument
          const win = document.defaultView
          let releaseTimer: number | null = null
          const cancelRelease = () => {
            if (releaseTimer === null) return
            win?.clearTimeout(releaseTimer)
            releaseTimer = null
          }
          const setDefer = (defer: boolean) => {
            if (view.isDestroyed) return
            if ((selectionHighlightKey.getState(view.state)?.defer ?? false) === defer) return
            view.dispatch(
              view.state.tr
                .setMeta(selectionHighlightKey, defer)
                .setMeta('addToHistory', false)
                .setMeta('skipTrailingNode', true),
            )
          }
          const removeReleaseListeners = () => {
            win?.removeEventListener('mouseup', finishDoubleClick, true)
            win?.removeEventListener('blur', finishDoubleClick)
            document.removeEventListener('dragstart', finishDoubleClick, true)
            document.removeEventListener('pointercancel', finishDoubleClick, true)
          }
          const finishDoubleClick = () => {
            removeReleaseListeners()
            cancelRelease()
            // Wait a turn so the browser's pending selectionchange from the
            // double-click (or final drag move) reaches ProseMirror before we
            // re-enable the inline decoration layer.
            if (win) {
              releaseTimer = win.setTimeout(() => {
                releaseTimer = null
                setDefer(false)
              }, 0)
            } else {
              setDefer(false)
            }
          }
          const onMouseDown = (event: MouseEvent) => {
            // Defer inline selection decorations during a native double-click
            // gesture. Splitting the text node to insert a highlight <span>
            // forces ProseMirror to re-apply the DOM selection while the button
            // is still down, which drops the browser's word-selection mode so
            // even 1px of pointer jitter shrinks the selection to the left half
            // of the word.
            if (
              event.button !== 0 ||
              event.detail !== 2 ||
              event.metaKey ||
              event.ctrlKey ||
              event.altKey ||
              event.shiftKey ||
              !view.editable ||
              view.composing
            )
              return
            cancelRelease()
            setDefer(true)
            win?.addEventListener('mouseup', finishDoubleClick, true)
            win?.addEventListener('blur', finishDoubleClick)
            document.addEventListener('dragstart', finishDoubleClick, true)
            document.addEventListener('pointercancel', finishDoubleClick, true)
          }
          const clearOrphanedSelection = () => {
            // ProseMirror ignores a missing DOM range. Do not leave its old
            // selection decorations painted after the browser clears that range.
            // Blurred toolbar inputs still need the saved formatting target.
            if (
              view.hasFocus() &&
              document.hasFocus() &&
              !view.composing &&
              paintsInlineSelection(view.state.selection) &&
              document.getSelection()?.rangeCount === 0
            ) {
              view.dispatch(view.state.tr.setSelection(Selection.near(view.state.selection.$head)))
            }
          }
          view.dom.addEventListener('mousedown', onMouseDown, true)
          document.addEventListener('selectionchange', clearOrphanedSelection)
          return {
            destroy() {
              cancelRelease()
              view.dom.removeEventListener('mousedown', onMouseDown, true)
              removeReleaseListeners()
              document.removeEventListener('selectionchange', clearOrphanedSelection)
            },
          }
        },
        props: {
          handleKeyDown(view, event) {
            if (
              event.key !== 'Escape' ||
              event.defaultPrevented ||
              event.isComposing ||
              view.composing ||
              event.metaKey ||
              event.ctrlKey ||
              event.altKey ||
              event.shiftKey ||
              !paintsInlineSelection(view.state.selection)
            )
              return false
            view.dispatch(view.state.tr.setSelection(Selection.near(view.state.selection.$head)))
            return true
          },
          attributes(state): Record<string, string> {
            const defer = selectionHighlightKey.getState(state)?.defer ?? false
            return {
              ...(defer ? {} : { 'data-selection-layer': 'true' }),
              ...(!defer && paintsInlineSelection(state.selection)
                ? { 'data-selection-highlight': 'true' }
                : {}),
            }
          },
          decorations(state) {
            if (selectionHighlightKey.getState(state)?.defer) return null
            const { selection } = state
            if (!paintsInlineSelection(selection)) return null
            return DecorationSet.create(state.doc, [
              Decoration.inline(selection.from, selection.to, {
                class: 'selection-highlight',
              }),
            ])
          },
        },
      }),
    ]
  },
})
