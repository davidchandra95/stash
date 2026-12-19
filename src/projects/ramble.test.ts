import { beforeEach, describe, expect, it, vi } from 'vitest'
import { createRambleTasks } from './actions'
import { projectStore } from './store'

describe('createRambleTasks', () => {
  beforeEach(async () => {
    await projectStore.open()
  })

  it('creates multiple structured tasks in one batch and supports undo', () => {
    const notices: { message: string; undo?: () => void }[] = []
    const created = createRambleTasks(
      [
        {
          title: 'Send proposal',
          description: 'Include pricing table',
          projectId: null,
          dueDate: '2026-12-10',
          dueTime: '17:00',
          priority: 3,
          tags: ['client'],
        },
        {
          title: 'Buy milk',
          projectId: null,
          dueDate: null,
          dueTime: '09:00', // ignored when dueDate is null
          priority: 0,
        },
        {
          title: '   ', // blank rows are ignored
          projectId: null,
        },
      ],
      (notice) => {
        if (notice) notices.push(notice)
      },
    )

    expect(created).toHaveLength(2)
    expect(created[0].title).toBe('Send proposal')
    expect(created[0].dueDate).toBe('2026-12-10')
    expect(created[0].dueTime).toBe('17:00')
    expect(created[0].priority).toBe(3)
    expect(created[0].tags).toEqual(['client'])

    expect(created[1].title).toBe('Buy milk')
    expect(created[1].dueDate).toBeNull()
    expect(created[1].dueTime).toBeNull()
    expect(created[0].sort).toBeLessThan(created[1].sort)

    expect(notices).toHaveLength(1)
    expect(notices[0].message).toBe('Added 2 tasks')
    expect(notices[0].undo).toBeTypeOf('function')

    // Undo soft-deletes both created tasks.
    notices[0].undo?.()
    const snapshot = projectStore.getSnapshot()
    for (const task of created) {
      const stored = snapshot.tasks.find((t) => t.id === task.id)
      expect(stored?.deletedAt).not.toBeNull()
    }
  })

  it('does nothing when no non-empty tasks are passed', () => {
    const notify = vi.fn()
    expect(createRambleTasks([{ title: '  ', projectId: null }], notify)).toEqual([])
    expect(notify).not.toHaveBeenCalled()
  })
})
