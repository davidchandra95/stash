import { invoke, isTauri } from '@tauri-apps/api/core'
import { platform } from './platform'

export type TrayNavigateTarget =
  | { kind: 'show' }
  | { kind: 'settings' }
  | { kind: 'today' }
  | { kind: 'notes' }
  | { kind: 'habits' }
  | { kind: 'task'; id: string }
  | { kind: 'note'; id: string }

/** True when this page is the macOS/desktop menu bar popover (`?tray=1`). */
export function isTrayPopover(search = typeof location !== 'undefined' ? location.search : ''): boolean {
  return new URLSearchParams(search).get('tray') === '1'
}

/** True on desktop builds where the system menu bar icon is supported. */
export const supportsMenuBarIcon = () => isTauri() && !platform.mobile

export async function setTrayVisible(visible: boolean): Promise<void> {
  if (!supportsMenuBarIcon()) return
  await invoke('set_tray_visible', { visible })
}

export async function hideTrayPopover(): Promise<void> {
  if (!isTauri()) return
  await invoke('hide_tray_popover')
}

export async function trayOpenMain(target: TrayNavigateTarget): Promise<void> {
  if (!isTauri()) return
  await invoke('tray_open_main', { target })
}
