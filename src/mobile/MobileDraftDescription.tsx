import type { Ref } from 'react'

/** Always tappable under the title. Keep an empty draft visually quiet until focus. */
export default function MobileDraftDescription({
  value,
  onChange,
  disabled,
  saving,
  ref,
}: {
  value: string
  onChange: (value: string) => void
  disabled: boolean
  saving: boolean
  ref?: Ref<HTMLTextAreaElement>
}) {
  return (
    <textarea
      ref={ref}
      className="mobile-draft-description"
      aria-label="Description"
      placeholder="Description"
      rows={1}
      maxLength={10_000}
      disabled={disabled}
      value={value}
      onChange={(event) => {
        if (!saving) onChange(event.target.value)
      }}
    />
  )
}
