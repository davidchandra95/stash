import StarterKit from '@tiptap/starter-kit'
import { Extension, type Editor } from '@tiptap/core'
import { Plugin } from '@tiptap/pm/state'
import { isTauri } from '@tauri-apps/api/core'
import {
  bindingFor,
  eventBinding,
  legacyEditorKeys,
  platformBinding,
  shortcutCommands,
  type ShortcutOverrides,
} from '../shortcuts'
import { runCommand } from './commands'
export const editorShortcutOverrides = new WeakMap<Editor, ShortcutOverrides>()
export const KeyboardShortcuts = Extension.create({
  name: 'customKeyboardShortcuts',
  priority: 2000,
  addProseMirrorPlugins() {
    const editor = this.editor
    return [
      new Plugin({
        props: {
          handleKeyDown(_view, event) {
            if (!event.metaKey && !event.ctrlKey && !event.altKey) return false
            const mac = isTauri()
            const pressed = eventBinding(event, mac)
            if (!pressed) return false
            const overrides = editorShortcutOverrides.get(editor) ?? {}
            const matches = (binding: string | null) =>
              !!binding && pressed === platformBinding(binding, mac)
            const command = shortcutCommands.find(
              (c) => c.scope === 'editor' && matches(bindingFor(c.id, overrides)),
            )
            const oldBinding =
              shortcutCommands.some((c) => c.scope === 'editor' && matches(c.defaultKey)) ||
              legacyEditorKeys.some((key) => matches(key))
            if (!command && !oldBinding) return false
            if (
              !event.repeat &&
              !event.isComposing &&
              !editor.view.composing &&
              editor.isEditable &&
              !document.querySelector('[role="dialog"]:not([inert])')
            ) {
              if (command) runCommand(editor, command.id)
            }
            return true
          },
        },
      }),
    ]
  },
})

// StarterKit owns additional aliases (for example Mod-Shift-B). Remove them
// at their source so clearing a command cannot leave an undocumented alias.
export const ShortcutStarterKit = StarterKit.extend({
  addExtensions() {
    const managed = new Set(['bold', 'italic', 'underline', 'strike', 'heading', 'paragraph'])
    return (this.parent?.() ?? []).map((extension) =>
      managed.has(extension.name)
        ? extension.extend({ addKeyboardShortcuts: () => ({}) })
        : extension,
    )
  },
})
