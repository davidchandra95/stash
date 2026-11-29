import { CircleCheck, CirclePause, CirclePlay, CircleX, type IconComponent } from './icons'
import type { NoteStatus } from './model'

/** One glyph per status, shared by the sidebar, note list, editor chip and menus. */
export const noteStatusIcons: Record<NoteStatus, IconComponent> = {
  active: CirclePlay,
  onHold: CirclePause,
  completed: CircleCheck,
  dropped: CircleX,
}
