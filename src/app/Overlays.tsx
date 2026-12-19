import { Suspense, lazy, useEffect, useRef, useState } from 'react'
import HabitDialog from '../habits/HabitDialog'
import { habitStore } from '../habits/store'
import NotebookConvertDialog from '../components/NotebookConvertDialog'
import NotebookDialog from '../components/NotebookDialog'
import {
  LiveAddToNotebooks as AddToNotebooksPopover,
  LiveFileConflictDialog as FileConflictDialog,
  LiveMoveNoteDialog as MoveNoteDialog,
  LiveNotebookDeleteDialog as NotebookDeleteDialog,
  LiveNoteInformation as NoteInformation,
  LiveNoteOrganization as NoteOrganization,
  LiveSyncConnection as SyncConnection,
  SaveFeedback,
} from '../storage/libraryReaders'
import { library as libraryStore } from '../storage/useLibrary'
import * as Dialog from '@radix-ui/react-dialog'
import { X } from '../icons'
import ProjectDialog from '../projects/ProjectDialog'
import FilterDialog from '../projects/FilterDialog'
import { filterView } from '../projects/filters'
import DeleteProjectDialog from '../projects/DeleteProjectDialog'
import { projectStore } from '../projects/store'
import { trackApp, useApp, useBlocked } from './context'
import { motion, useSlidingChildren } from '../motion'

const Settings = lazy(() => import('./Settings'))
const VersionHistory = lazy(() => import('../history/VersionHistory'))

/** Transient status at the bottom of the window: errors, undo and progress. */
function Notices() {
  const app = useApp()
  const blocked = useBlocked()
  const { notebookMove, actionError, drag, library } = app
  const stack = useRef<HTMLDivElement>(null)
  const [noticePaused, setNoticePaused] = useState(false)
  useSlidingChildren(stack, motion.notice)
  useEffect(() => {
    if (!app.projectNotice || noticePaused) return
    const timer = window.setTimeout(() => app.setProjectNotice(null), 6000)
    return () => window.clearTimeout(timer)
  }, [app.projectNotice, noticePaused])
  return (
    <div className="notices" ref={stack}>
      <SaveFeedback syncNow={app.syncNow} />
      {actionError && (
        <div className="notice" role="alert">
          <span>{actionError.message}</span>
          <button className="btn" onClick={actionError.retry}>
            Retry
          </button>
          <button className="btn" onClick={() => app.setActionError(null)}>
            Dismiss
          </button>
        </div>
      )}
      {drag.draggedId && (
        <div className="notice" role="status" aria-live="polite">
          <span>{drag.target?.hint ?? 'Drag to a notebook to move.'}</span>
        </div>
      )}
      {notebookMove.notice && (
        <div className="notice" role="status" aria-live="polite">
          <span>{notebookMove.notice.message}</span>
          {notebookMove.notice.change && (
            <button
              className="btn"
              disabled={notebookMove.busy || !!notebookMove.failure || blocked}
              onClick={notebookMove.undo}
            >
              Undo
            </button>
          )}
          <button
            className="icon-btn icon-btn-sm"
            aria-label="Dismiss move notice"
            onClick={notebookMove.dismiss}
          >
            <X aria-hidden="true" />
          </button>
        </div>
      )}
      {app.exportNotice && (
        <div className="notice" role={app.exportNotice.error ? 'alert' : 'status'} aria-live="polite">
          <span>{app.exportNotice.message}</span>
          <button className="btn" onClick={() => app.setExportNotice(null)}>
            Dismiss
          </button>
        </div>
      )}
      {app.habits.saveError && (
        <div className="notice" role="alert">
          <span>Couldn’t save the habit change. {app.habits.saveError}</span>
          <button className="btn" onClick={habitStore.clearSaveError}>
            Dismiss
          </button>
        </div>
      )}
      {app.projects.saveError && (
        <div className="notice" role="alert">
          <span>Couldn’t save the task change. {app.projects.saveError}</span>
          <button className="btn" onClick={projectStore.clearSaveError}>
            Dismiss
          </button>
        </div>
      )}
      {app.projectNotice && (
        <div
          className="notice is-toast"
          role="status"
          aria-live="polite"
          onPointerEnter={() => setNoticePaused(true)}
          onPointerLeave={() => setNoticePaused(false)}
          onFocus={() => setNoticePaused(true)}
          onBlur={() => setNoticePaused(false)}
        >
          <span className="notice-message">
            {app.projectNotice.message}
            {app.projectNotice.emphasis && (
              <>
                {' '}
                <span className="notice-emphasis">{app.projectNotice.emphasis}</span>
              </>
            )}
          </span>
          {app.projectNotice.undo && (
            <button
              className="btn notice-undo"
              disabled={blocked}
              onClick={() => {
                app.projectNotice?.undo?.()
                app.setProjectNotice(null)
              }}
            >
              Undo
            </button>
          )}
          <button
            className="icon-btn icon-btn-sm notice-close"
            aria-label="Dismiss notice"
            onClick={() => app.setProjectNotice(null)}
          >
            <X aria-hidden="true" />
          </button>
        </div>
      )}
      {notebookMove.busy && (
        <div className="notice" role="status">
          <span>Saving notebook change…</span>
        </div>
      )}
      {notebookMove.failure && (
        <div className="notice" role="alert">
          <span>{notebookMove.failure.message}</span>
          {notebookMove.failure.retry ? (
            <button
              className="btn"
              disabled={
                notebookMove.busy || library.syncing || library.converting || library.quitting
              }
              onClick={notebookMove.failure.retry}
            >
              Retry
            </button>
          ) : (
            <button className="btn" onClick={notebookMove.dismissFailure}>
              Dismiss
            </button>
          )}
        </div>
      )}
    </div>
  )
}

export default trackApp(function Overlays() {
  const app = useApp()
  const blocked = useBlocked()
  const [settingsEverOpened, setSettingsEverOpened] = useState(false)
  useEffect(() => {
    if (app.appearanceOpen) setSettingsEverOpened(true)
  }, [app.appearanceOpen])
  const showSettings = app.appearanceOpen || settingsEverOpened
  // Notes are read only when a note popover is open, so title edits do not re-render dialogs.
  const { notebooks, appearance, organization, addOrganization, noteContext, library } = app
  return (
    <>
      <Notices />
      <ProjectDialog
        open={!!app.projectEditing}
        project={app.projectEditing === 'new' ? undefined : (app.projectEditing ?? undefined)}
        notebooks={notebooks}
        onClose={() => app.setProjectEditing(null)}
        onCreated={(project) => app.openProject(project.id)}
      />
      {app.historyId && (
        <Suspense fallback={null}>
          <VersionHistory noteId={app.historyId} onClose={() => app.setHistoryId(null)} />
        </Suspense>
      )}
      <HabitDialog
        open={!!app.habitEditing}
        habit={app.habitEditing === 'new' ? undefined : (app.habitEditing ?? undefined)}
        onClose={() => app.setHabitEditing(null)}
        onCreated={(habit) => {
          app.openProject('habits')
          app.setSelectedHabitId(habit.id)
        }}
      />
      <FilterDialog
        open={!!app.filterEditing}
        filter={app.filterEditing === 'new' ? undefined : (app.filterEditing ?? undefined)}
        projects={app.projects.projects}
        tasks={app.projects.tasks}
        onClose={() => app.setFilterEditing(null)}
        onSave={(filter, created) => {
          app.saveFilter(filter)
          if (created) app.openProject(filterView(filter))
        }}
      />
      <DeleteProjectDialog
        project={app.projectToDelete}
        tasks={app.projects.tasks}
        onClose={() => app.setProjectToDelete(null)}
        notify={app.setProjectNotice}
      />
      {noteContext && (
        <div
          className="menu note-link-context"
          role="menu"
          style={{
            position: 'fixed',
            left: Math.min(noteContext.x, window.innerWidth - 210),
            top: Math.min(noteContext.y, window.innerHeight - 40),
          }}
        >
          <button
            autoFocus
            role="menuitem"
            className="menu-item"
            onClick={() => {
              app.workspace.open(noteContext.id, true)
              app.setNoteContext(null)
            }}
          >
            <span className="menu-text">Open in new tab</span>
          </button>
        </div>
      )}
      {addOrganization && app.notes.some((n) => n.id === addOrganization.id && !n.trashed) && (
        <AddToNotebooksPopover
          key={`add:${addOrganization.id}`}
          noteId={addOrganization.id}
          notebooks={notebooks}
          anchor={addOrganization.anchor}
          launcher={addOrganization.launcher}
          update={(patch) => app.updateNotebookMembership(addOrganization.id, patch)}
          createNotebook={(book) => app.setNotebooks((old) => [...old, book])}
          close={() => app.setAddOrganization(null)}
          disabled={blocked}
        />
      )}
      <Dialog.Root
        open={!!app.informationId}
        onOpenChange={(open) => !open && app.setInformationId(null)}
      >
        <Dialog.Portal>
          <Dialog.Overlay className="dialog-overlay" />
          <Dialog.Content className="dialog" aria-describedby={undefined}>
            <div className="dialog-header">
              <Dialog.Title className="dialog-title">Note information</Dialog.Title>
            </div>
            <div className="dialog-body">
              {app.informationId && (
                <NoteInformation
                  noteId={app.informationId}
                  open={(id, newTab) => {
                    app.setInformationId(null)
                    app.noteLinks.open(id, newTab)
                  }}
                />
              )}
            </div>
            <div className="dialog-footer">
              <button className="btn" onClick={() => app.setInformationId(null)}>
                Close
              </button>
            </div>
          </Dialog.Content>
        </Dialog.Portal>
      </Dialog.Root>
      {organization &&
        app.notes.some((n) => n.id === organization.id && !n.trashed && !n.source) && (
          <MoveNoteDialog
            key={`move:${organization.id}:${organization.destination ?? 'choose'}`}
            anchor={organization.anchor}
            launcher={organization.launcher}
            noteId={organization.id}
            notebooks={notebooks}
            view={organization.view}
            destination={organization.destination}
            move={app.notebookMove.move}
            createNotebook={(book) => app.setNotebooks((old) => [...old, book])}
            close={() => app.setOrganization(null)}
            disabled={
              blocked || !!app.busyNote || app.notebookMove.busy || !!app.notebookMove.failure
            }
          />
        )}
      {organization &&
        app.notes.some((n) => n.id === organization.id && !n.trashed && n.source) && (
          <NoteOrganization
            key={`move-file:${organization.id}`}
            anchor={organization.anchor}
            launcher={organization.launcher}
            noteId={organization.id}
            notebooks={notebooks}
            update={(patch) => app.updateNotebookMembership(organization.id, patch)}
            close={() => app.setOrganization(null)}
            disabled={blocked}
          />
        )}
      {showSettings && (
        <Suspense fallback={null}>
          <Settings
            onSync={app.syncNow}
            initialCategory={app.settingsCategory}
            syncSettings={app.appearanceOpen ? <SyncConnection /> : undefined}
            open={app.appearanceOpen}
            onOpenChange={app.setAppearanceOpen}
            value={appearance}
            onChange={app.setAppearance}
          />
        </Suspense>
      )}
      <NotebookDialog
        open={app.bookOpen}
        onOpenChange={(open) => {
          app.setBookOpen(open)
          if (!open) {
            app.setBookParent(undefined)
            app.setBookEditing(undefined)
          }
        }}
        parent={app.bookParent}
        notebook={app.bookEditing}
        onCreated={(id) => app.navigate(`book:${id}`)}
        onUpdated={(id, patch) => libraryStore.updateNotebook(id, patch)}
      />
      {app.bookToDelete && notebooks.some((book) => book.id === app.bookToDelete!.id) && (
        <NotebookDeleteDialog
          open
          notebook={app.bookToDelete}
          notebooks={notebooks}
          onConfirm={(options) => app.deleteNotebook(app.bookToDelete!, options)}
          onClose={() => app.setBookToDelete(null)}
        />
      )}
      {app.bookToConvert && (
        <NotebookConvertDialog
          notebook={app.bookToConvert}
          progress={library.conversionProgress}
          onConfirm={() => libraryStore.convertNotebook(app.bookToConvert!.id)}
          onClose={() => app.setBookToConvert(null)}
        />
      )}
      <FileConflictDialog
        noteId={app.conflictId}
        error={app.conflictId ? (library.conflicts[app.conflictId] ?? '') : ''}
        onClose={() => app.setConflictId(null)}
      />
    </>
  )
})
