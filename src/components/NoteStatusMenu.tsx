import { Fragment, useState } from 'react'
import * as Dropdown from '@radix-ui/react-dropdown-menu'
import { noteStatuses, type NoteStatus } from '../model'
import { noteStatusIcons } from '../noteStatus'
import { Plus, X } from '../icons'
import { usesNativeContextMenu } from '../nativeContextMenu'
import MenuActionContent from './MenuActionContent'
import NativeNoteMenuButton from './NativeNoteMenuButton'
import type { NoteAction } from './NoteContextMenu'

/** The status chip under the note title: shows the status, or offers to add one. */
export default function NoteStatusMenu({
  status,
  disabled,
  onChange,
  onError,
}: {
  status: NoteStatus | null | undefined
  disabled: boolean
  onChange: (status: NoteStatus | null) => void
  onError: (error: { message: string; retry: () => void }) => void
}) {
  const [open, setOpen] = useState(false)
  const current = noteStatuses.find((entry) => entry.id === status)
  const actions: NoteAction[] = [
    ...noteStatuses.map(({ id, label }) => ({
      label,
      icon: noteStatusIcons[id],
      checked: status === id,
      run: () => onChange(id),
    })),
    ...(current
      ? [{ label: 'Remove status', icon: X, separator: true, run: () => onChange(null) }]
      : []),
  ]
  const Icon = current ? noteStatusIcons[current.id] : Plus
  const content = (
    <>
      <Icon aria-hidden="true" className="ui-icon" />
      <span>{current?.label ?? 'Status'}</span>
    </>
  )
  const className = current ? 'chip note-status' : 'chip chip-add'
  const tone = current?.tone
  const label = current ? `Status: ${current.label}` : 'Set status'
  if (usesNativeContextMenu())
    return (
      <NativeNoteMenuButton
        className={className}
        data-tone={tone}
        label={label}
        actions={actions}
        disabled={disabled}
        onError={onError}
      >
        {content}
      </NativeNoteMenuButton>
    )
  return (
    <Dropdown.Root open={open} onOpenChange={setOpen}>
      <Dropdown.Trigger
        className={className}
        data-tone={tone}
        aria-label={label}
        disabled={disabled}
      >
        {content}
      </Dropdown.Trigger>
      <Dropdown.Portal>
        <Dropdown.Content className="menu" align="start" sideOffset={5} collisionPadding={8}>
          {actions.map((action) => (
            <Fragment key={action.label}>
              {action.separator && <Dropdown.Separator className="menu-separator" />}
              <Dropdown.Item className="menu-item" onSelect={() => action.run()}>
                <MenuActionContent
                  icon={action.icon}
                  label={action.label}
                  checked={action.checked}
                />
              </Dropdown.Item>
            </Fragment>
          ))}
        </Dropdown.Content>
      </Dropdown.Portal>
    </Dropdown.Root>
  )
}
