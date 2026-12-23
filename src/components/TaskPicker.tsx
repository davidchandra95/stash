import * as Popover from '@radix-ui/react-popover'
import { lazy, Suspense, useLayoutEffect, useMemo, useRef, useState } from 'react'
import type { Editor } from '@tiptap/core'
import type { Node } from '@tiptap/pm/model'
import type { Transaction } from '@tiptap/pm/state'
import { closeHistory } from '@tiptap/pm/history'
import type { TaskPickerRequest } from '../editor/taskPicker'
import { NewTaskForm } from '../projects/NewTask'
import type { Task } from '../projects/model'
import type { Appearance } from '../model'
import { defaultAppearance } from '../storage/library'
import { platform } from '../platform'

const MobileTaskPicker = lazy(() => import('../mobile/MobileTaskPicker'))

interface Target {
  range: TaskPickerRequest['range']
  text: string
  doc: Node
}

const inDateOptions = (target: EventTarget | null) =>
  target instanceof Element && !!target.closest('.smart-task-options, .smart-task-project-menu')

export default function TaskPicker({
  editor,
  readOnly = false,
  appearance,
  onAppearance,
}: {
  editor: Editor
  readOnly?: boolean
  appearance?: Appearance
  onAppearance?: (appearance: Appearance) => void
}) {
  const [open, setOpen] = useState(false)
  const [session, setSession] = useState(0)
  const content = useRef<HTMLDivElement>(null)
  const target = useRef<Target | null>(null)
  const optionsOpen = useRef(false)
  const blocked = useRef(readOnly)
  blocked.current = readOnly

  const close = (restore = false) => {
    target.current = null
    optionsOpen.current = false
    setOpen(false)
    if (restore && !editor.isDestroyed && !blocked.current) editor.view.focus()
  }

  const valid = (current: Target) =>
    !editor.isDestroyed &&
    !blocked.current &&
    editor.isEditable &&
    current.range.from >= 0 &&
    current.range.from <= current.range.to &&
    current.range.to <= editor.state.doc.content.size &&
    editor.state.doc.textBetween(current.range.from, current.range.to, '\n', '\ufffc') ===
      current.text

  useLayoutEffect(() => {
    const dom = editor.view.dom
    const show = (event: Event) => {
      if (blocked.current || !editor.isEditable) return
      const { range } = (event as CustomEvent<TaskPickerRequest>).detail
      target.current = {
        range,
        text: editor.state.doc.textBetween(range.from, range.to, '\n', '\ufffc'),
        doc: editor.state.doc,
      }
      optionsOpen.current = false
      setSession((count) => count + 1)
      setOpen(true)
    }
    const map = ({ transaction }: { transaction: Transaction }) => {
      const current = target.current
      if (!current) return
      if (current.doc !== transaction.doc) {
        if (current.doc !== transaction.before) {
          close()
          return
        }
        current.range = {
          from: transaction.mapping.map(current.range.from, 1),
          to: transaction.mapping.map(current.range.to, 1),
        }
        current.doc = transaction.doc
      }
      if (!valid(current)) close()
    }
    const dismiss = () => close()
    dom.addEventListener('writing-task-picker', show)
    dom.addEventListener('writing-deactivate', dismiss)
    dom.addEventListener('writing-dismiss', dismiss)
    editor.on('transaction', map)
    editor.on('destroy', dismiss)
    return () => {
      target.current = null
      dom.removeEventListener('writing-task-picker', show)
      dom.removeEventListener('writing-deactivate', dismiss)
      dom.removeEventListener('writing-dismiss', dismiss)
      editor.off('transaction', map)
      editor.off('destroy', dismiss)
    }
  }, [editor])

  useLayoutEffect(() => {
    close()
  }, [editor, readOnly])

  const virtualAnchor = useMemo(
    () => ({
      current: {
        contextElement: editor.view.dom,
        getBoundingClientRect: () => {
          const current = target.current
          if (!current || editor.isDestroyed) return new DOMRect()
          const rect = editor.view.coordsAtPos(current.range.from)
          return new DOMRect(rect.left, rect.top, rect.right - rect.left, rect.bottom - rect.top)
        },
      },
    }),
    [editor],
  )

  const insert = (task: Task) => {
    const current = target.current
    if (!current || !valid(current)) {
      close()
      return
    }
    close()
    editor.view.dispatch(closeHistory(editor.state.tr))
    editor
      .chain()
      .focus()
      .insertContentAt(current.range, [
        { type: 'taskReference', attrs: { taskId: task.id, fallbackTitle: task.title } },
        { type: 'text', text: ' ' },
      ])
      .run()
    editor.view.dispatch(closeHistory(editor.state.tr))
  }

  if (platform.mobile) {
    if (!open || readOnly) return null
    return (
      <Suspense fallback={null}>
        <MobileTaskPicker
          key={session}
          appearance={appearance ?? defaultAppearance}
          onAppearance={onAppearance ?? (() => {})}
          onCreated={insert}
          close={() => close(true)}
        />
      </Suspense>
    )
  }

  return (
    <Popover.Root
      open={open && !readOnly}
      modal={false}
      onOpenChange={(value) => {
        if (!value) close()
      }}
    >
      <Popover.Anchor virtualRef={virtualAnchor} />
      <Popover.Portal>
        <Popover.Content
          ref={content}
          className="popover task-picker"
          side="bottom"
          align="start"
          sideOffset={5}
          collisionPadding={8}
          aria-label="New task"
          onOpenAutoFocus={(event) => {
            event.preventDefault()
            content.current?.querySelector<HTMLInputElement>('.new-task-input')?.focus()
          }}
          onCloseAutoFocus={(event) => event.preventDefault()}
          onPointerDownOutside={(event) => {
            if (inDateOptions(event.target)) event.preventDefault()
          }}
          onFocusOutside={(event) => {
            if (inDateOptions(event.target)) event.preventDefault()
          }}
          onInteractOutside={(event) => {
            if (inDateOptions(event.target)) event.preventDefault()
          }}
          onEscapeKeyDown={(event) => {
            if (optionsOpen.current) {
              event.preventDefault()
              return
            }
            close(true)
          }}
        >
          <NewTaskForm
            key={session}
            projectId={null}
            disabled={readOnly}
            appearance={appearance ?? defaultAppearance}
            onAppearance={onAppearance ?? (() => {})}
            onCreated={insert}
            onCancel={() => close(true)}
            onOptionsOpenChange={(next) => {
              optionsOpen.current = next
            }}
          />
        </Popover.Content>
      </Popover.Portal>
    </Popover.Root>
  )
}
