import { Fragment, useId, useRef, useState, type ReactNode } from 'react'
import { ChevronDown } from '../icons'
import MobilePopup, { PopupChoice } from './MobilePopup'

type Option<T> = { value: T; label: string; icon?: ReactNode; group?: string }

export function optionsFromLabels<T extends string>(labels: Record<T, string>): Option<T>[] {
  return (Object.keys(labels) as T[]).map((value) => ({ value, label: labels[value] }))
}

export type ChoiceProps<T> = {
  id?: string
  className?: string
  label: string
  value: T
  options: readonly Option<T>[]
  disabled?: boolean
  keepInput?: boolean
  onChange: (value: T) => void
}

/** Preserve number and null values without string conversion. */
export default function MobileSelect<T extends string | number | null>({
  id,
  className,
  label,
  value,
  options,
  disabled,
  keepInput,
  onChange,
}: ChoiceProps<T>) {
  const trigger = useRef<HTMLButtonElement>(null)
  const [open, setOpen] = useState(false)
  const description = useId()
  const selected = options.find((option) => option.value === value)
  return (
    <>
      <button
        id={id}
        className={className ? `mobile-select ${className}` : 'mobile-select'}
        type="button"
        aria-label={label}
        aria-describedby={description}
        aria-haspopup="dialog"
        aria-expanded={open}
        disabled={disabled || !options.length}
        ref={trigger}
        onMouseDown={keepInput ? (event) => event.preventDefault() : undefined}
        onClick={() => setOpen(true)}
      >
        <span id={description} className="truncate">
          {selected?.label ?? options[0]?.label}
        </span>
        <ChevronDown aria-hidden="true" />
      </button>
      {open && (
        <MobilePopup
          anchor={trigger}
          title={label}
          close={() => setOpen(false)}
          keepInput={keepInput}
        >
          <div className="mobile-sheet-actions">
            {options.map((option, index) => (
              <Fragment key={String(option.value)}>
                {option.group && option.group !== options[index - 1]?.group && (
                  <span className="mobile-select-group">{option.group}</span>
                )}
                <PopupChoice
                  selected={selected === option}
                  onClick={() => {
                    if (option !== selected) onChange(option.value)
                  }}
                >
                  {option.icon}
                  <span className="mobile-select-label">{option.label}</span>
                </PopupChoice>
              </Fragment>
            ))}
          </div>
        </MobilePopup>
      )}
    </>
  )
}
