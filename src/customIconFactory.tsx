import { forwardRef, type ReactNode } from 'react'
import type { LucideIcon, LucideProps } from 'lucide-react'

export type AppIconProps = LucideProps & {
  /** Renders an active/filled variant for icons that define one. */
  filled?: boolean
}

export type AppIconComponent = LucideIcon &
  React.ForwardRefExoticComponent<AppIconProps & React.RefAttributes<SVGSVGElement>>

export type RenderGlyph = (ctx: { color: string; filled: boolean }) => ReactNode

/**
 * Factory for original, optical-grid (24x24) UI SVG icons.
 *
 * Keeps full compatibility with LucideProps, `.ui-icon` CSS stroke-width/size rules,
 * and `nativeMenuIcon` (which passes `{ size: 48, color: '#000000' }` outside CSS).
 */
export function customIcon(displayName: string, renderGlyph: RenderGlyph): AppIconComponent {
  const Component = forwardRef<SVGSVGElement, AppIconProps>(function CustomIcon(
    {
      size,
      color = 'currentColor',
      strokeWidth,
      absoluteStrokeWidth,
      className,
      filled = false,
      children,
      ...props
    },
    ref,
  ) {
    const dimension = size ?? 24
    // Explicit sizes of 24px or more belong to illustrations; UI icons share CSS sizing.
    const uiIcon = size === undefined || (typeof size === 'number' && size < 24)
    const iconClassName = [uiIcon && 'ui-icon', className].filter(Boolean).join(' ')
    const baseStroke = strokeWidth ?? 1.75
    const resolvedStrokeWidth = absoluteStrokeWidth
      ? (Number(baseStroke) * 24) / Number(dimension)
      : baseStroke

    return (
      <svg
        ref={ref}
        xmlns="http://www.w3.org/2000/svg"
        width={dimension}
        height={dimension}
        viewBox="0 0 24 24"
        fill="none"
        stroke={color}
        strokeWidth={resolvedStrokeWidth}
        strokeLinecap="round"
        strokeLinejoin="round"
        className={iconClassName || undefined}
        {...props}
      >
        {renderGlyph({ color, filled })}
        {children}
      </svg>
    )
  })
  Component.displayName = displayName
  return Component as AppIconComponent
}
