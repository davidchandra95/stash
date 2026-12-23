import MobileSelect, { type ChoiceProps } from '../mobile/MobileSelect'
import { platform } from '../platform'

/** A short list in a shared form. Keep the native select on desktop. */
export default function ChoiceField<T extends number | string>({
  mobile = platform.mobile,
  ...props
}: ChoiceProps<T> & { mobile?: boolean }) {
  if (mobile) return <MobileSelect {...props} />
  const { id, label, className, disabled, value, options, onChange } = props
  return (
    <select
      id={id}
      aria-label={id ? undefined : label}
      className={className}
      disabled={disabled}
      value={value}
      onChange={(event) => {
        const option = options[event.currentTarget.selectedIndex]
        if (option) onChange(option.value)
      }}
    >
      {options.map((option) => (
        <option key={option.value} value={option.value}>
          {option.label}
        </option>
      ))}
    </select>
  )
}
