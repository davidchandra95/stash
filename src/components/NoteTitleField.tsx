import { useCallback, useLayoutEffect, useRef, type Ref } from 'react'

function isAtLastLine(el: HTMLTextAreaElement) {
  if (el.selectionStart !== el.selectionEnd) return false
  if (el.selectionEnd >= el.value.length) return true
  const lineHeight = parseFloat(getComputedStyle(el).lineHeight) || 0
  if (!lineHeight || el.scrollHeight <= lineHeight * 1.5) return true
  return false
}

export interface NoteTitleFieldProps {
  inputRef?: Ref<HTMLTextAreaElement>
  value: string
  readOnly?: boolean
  spellCheck?: boolean
  invalid?: boolean
  onChange: (value: string) => void
  onBlur?: () => void
  onEnterEditor: () => void
  canEnterEditor?: boolean
}

export default function NoteTitleField({
  inputRef,
  value,
  readOnly = false,
  spellCheck = true,
  invalid = false,
  onChange,
  onBlur,
  onEnterEditor,
  canEnterEditor = true,
}: NoteTitleFieldProps) {
  const innerRef = useRef<HTMLTextAreaElement | null>(null)

  const setRef = useCallback(
    (node: HTMLTextAreaElement | null) => {
      innerRef.current = node
      if (typeof inputRef === 'function') inputRef(node)
      else if (inputRef && 'current' in inputRef)
        (inputRef as { current: HTMLTextAreaElement | null }).current = node
    },
    [inputRef],
  )

  useLayoutEffect(() => {
    const el = innerRef.current
    if (!el) return
    const resize = () => {
      el.style.height = '0'
      el.style.height = `${el.scrollHeight}px`
    }
    resize()
    if (typeof ResizeObserver === 'undefined') return
    const observer = new ResizeObserver(resize)
    observer.observe(el)
    return () => observer.disconnect()
  }, [value])

  return (
    <div className="note-title-wrap">
      <div className="note-title-highlights" aria-hidden="true" />
      <textarea
        ref={setRef}
        rows={1}
        className="note-title"
        aria-label="Note title"
        placeholder="Untitled"
        spellCheck={spellCheck}
        value={value}
        readOnly={readOnly}
        aria-invalid={invalid || undefined}
        onChange={(event) => onChange(event.target.value.replace(/[\r\n]+/g, ' '))}
        onBlur={onBlur}
        onKeyDown={(event) => {
          if (event.nativeEvent.isComposing || !canEnterEditor) return
          if (event.key === 'Enter') {
            event.preventDefault()
            onEnterEditor()
            return
          }
          if (event.key === 'ArrowDown' && isAtLastLine(event.currentTarget)) {
            event.preventDefault()
            onEnterEditor()
          }
        }}
      />
    </div>
  )
}
