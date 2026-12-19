import { invoke, isTauri } from '@tauri-apps/api/core'
import { today, type Priority, type Project } from './model'
import { displayZone } from './schedule'

export interface DeepSeekKeyStatus {
  configured: boolean
  hint: string | null
}

export interface RambleProjectInput {
  id: string
  name: string
}

export interface RambleTaskDraft {
  /** Local UI key so cards keep stable identity while edited or removed. */
  id: string
  title: string
  description: string
  projectId: string | null
  dueDate: string | null
  dueTime: string | null
  priority: Priority
  tags: string[]
}

interface RawRambleTaskDraft {
  title: string
  description: string
  projectId: string | null
  dueDate: string | null
  dueTime: string | null
  priority: number
  tags: string[]
}

const weekdayFormatter = new Intl.DateTimeFormat('en-US', { weekday: 'long' })

export async function getDeepSeekKeyStatus(): Promise<DeepSeekKeyStatus> {
  if (!isTauri()) return { configured: false, hint: null }
  return invoke<DeepSeekKeyStatus>('deepseek_key_status')
}

export async function saveDeepSeekKey(apiKey: string): Promise<DeepSeekKeyStatus> {
  return invoke<DeepSeekKeyStatus>('save_deepseek_key', { apiKey })
}

export async function deleteDeepSeekKey(): Promise<void> {
  return invoke<void>('delete_deepseek_key')
}

export async function parseRambleTranscript(
  transcript: string,
  projects: Pick<Project, 'id' | 'name' | 'deletedAt'>[],
): Promise<RambleTaskDraft[]> {
  const now = new Date()
  const activeProjects: RambleProjectInput[] = projects
    .filter((p) => p.deletedAt === null)
    .map((p) => ({ id: p.id, name: p.name }))
  const raw = await invoke<RawRambleTaskDraft[]>('ramble_parse_tasks', {
    transcript,
    today: today(now),
    weekday: weekdayFormatter.format(now),
    timezone: displayZone(),
    projects: activeProjects,
  })
  return raw.map((item) => ({
    id: crypto.randomUUID(),
    title: item.title,
    description: item.description ?? '',
    projectId: item.projectId ?? null,
    dueDate: item.dueDate ?? null,
    dueTime: item.dueDate ? (item.dueTime ?? null) : null,
    priority: (Math.min(3, Math.max(0, item.priority ?? 0)) as Priority),
    tags: item.tags ?? [],
  }))
}
