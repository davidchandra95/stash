import type { CSSProperties } from 'react'
import type { Appearance } from './model'
import { fontFamily } from './fonts'
import { headingStyleVariables } from './headingStyles'

/** The writing typography every editor surface reads, from the user's appearance settings. */
export function appearanceVariables(appearance: Appearance) {
  return {
    '--title-font': fontFamily(appearance.titleFont),
    '--note-font': fontFamily(appearance.noteFont),
    '--code-font': fontFamily(appearance.codeFont),
    '--note-size': `${appearance.size}px`,
    '--writing-width': `${appearance.width}%`,
    '--line-spacing': appearance.lineSpacing,
    '--paragraph-spacing': `${appearance.paragraphSpacing}px`,
    '--list-item-spacing': `${appearance.listItemSpacing}px`,
    '--editor-bottom-space': `${appearance.editorBottomSpace}px`,
    ...headingStyleVariables(appearance.headingStyles, appearance.noteFont),
  } as CSSProperties
}
