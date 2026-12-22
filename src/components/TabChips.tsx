import { useRef, type HTMLAttributes, type ReactNode } from 'react'
import { useChipIndicator } from '../motion'

const defaultSelector =
  ":scope > button:is([aria-selected='true'], [aria-pressed='true'], [aria-checked='true'], [data-state='on'])"

/**
 * Floating chip-tabs with a smooth sliding indicator pill behind the active button.
 * Keeps button font-weight constant across states so labels never shift width on switch.
 */
export default function TabChips({
  activeKey,
  activeSelector = defaultSelector,
  className,
  children,
  ...props
}: {
  activeKey: unknown
  activeSelector?: string
  children: ReactNode
} & HTMLAttributes<HTMLDivElement>) {
  const ref = useRef<HTMLDivElement>(null)
  const { measured, indicatorStyle } = useChipIndicator(ref, activeSelector, [activeKey])
  return (
    <div
      ref={ref}
      className={className ? `tab-chips ${className}` : 'tab-chips'}
      data-measured={measured ? '' : undefined}
      {...props}
    >
      <span
        className="tab-chip-indicator"
        aria-hidden="true"
        data-chip-indicator="true"
        style={indicatorStyle}
      />
      {children}
    </div>
  )
}
