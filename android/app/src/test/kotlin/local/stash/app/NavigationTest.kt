package local.stash.app

import java.time.Instant
import local.stash.model.LibraryState
import local.stash.model.Note
import local.stash.model.NoteScope
import local.stash.model.Notebook
import local.stash.model.Tint
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class NavigationTest {
    private val book = Notebook("book", "Trips", Tint.TEAL)
    private val first = Note("a", "Coast", updated = Instant.EPOCH)
    private val second = Note("b", "River", updated = Instant.EPOCH)
    private val library = LibraryState(notebooks = listOf(book), notes = listOf(first, second))
    private val session = NoteSession(Tab.Notes, NoteScope.InNotebook(book.id), true,
        listOf(Reading("a", 140), Reading("b", 850)))

    @Test fun switchingTabsKeepsIndependentProjectsSearchAndPdfShelf() {
        val tabs = TabHistory()
        tabs.current.search = true
        tabs.current.project = "home"
        tabs.select(Tab.Notes)
        assertNull(tabs.current.project)
        assertFalse(tabs.current.search)
        tabs.current.pdfs = true
        tabs.select(Tab.Tasks)
        tabs.current.project = "tasks"
        tabs.select(Tab.Home)
        assertEquals("home", tabs.current.project)
        assertEquals(true, tabs.current.search)
        tabs.select(Tab.Notes)
        assertEquals(true, tabs.current.pdfs)
        tabs.select(Tab.Tasks)
        assertEquals("tasks", tabs.current.project)
        tabs.select(Tab.Tasks)
        assertNull(tabs.current.project)
        tabs.select(Tab.Home, root = true)
        assertNull(tabs.current.project)
        assertFalse(tabs.current.search)
    }

    @Test fun deletingAProjectRemovesItAcrossTabsButPreservesTheSearchBelowIt() {
        val tabs = TabHistory()
        tabs.current.search = true
        tabs.current.project = "same"
        tabs.select(Tab.Tasks)
        tabs.current.project = "same"
        tabs.closeProject("same")
        assertNull(tabs.current.project)
        tabs.select(Tab.Home)
        assertNull(tabs.current.project)
        assertEquals(true, tabs.current.search)
    }

    @Test fun restoresThePathAndOffsetsWithoutCopyingTitles() {
        val saved = session.encode()
        assertFalse(saved.contains(first.title))
        assertFalse(saved.contains(second.title))
        assertEquals(session, NoteSession.read(saved, library))
        val quick = session.copy(place = NoteScope.QuickAccess)
        assertEquals(quick, NoteSession.read(quick.encode(), library))
    }

    @Test fun skipsMissingTrashedAndUnsupportedNotes() {
        val saved = session.encode()
        for (remaining in listOf(listOf(first), listOf(first, second.copy(isTrashed = true)), listOf(first, second.copy(isLinked = true)))) {
            val restored = NoteSession.read(saved, LibraryState(notes = remaining))
            assertEquals(listOf(Reading("a", 140)), restored?.path)
            assertEquals(NoteScope.All, restored?.place)
        }
        assertNull(NoteSession.read(saved, LibraryState()))
    }

    @Test fun badSavedStateCannotPreventLaunch() {
        for (bad in listOf("", "{", "[]", """{"path":"a"}""", """{"path":[null,{}]}""")) {
            assertNull(NoteSession.read(bad, library))
        }
        val saved = """{"tab":"unknown","path":[{"id":"a","y":-20}]}"""
        assertEquals(NoteSession(Tab.Home, NoteScope.All, false, listOf(Reading("a"))), NoteSession.read(saved, library))
    }

    @Test fun forwardAndBackFollowNavigationDepth() {
        val home = Page(Tab.Home)
        val settings = home.copy(settings = SettingsPage.MAIN)
        val appearance = home.copy(settings = SettingsPage.APPEARANCE)
        val search = home.copy(search = true)
        val note = search.copy(noteId = "a")
        val link = note.copy(noteId = "b", links = 1)
        for ((parent, child) in listOf(home to settings, settings to appearance, home to search, note to link)) {
            assertEquals(Motion.Forward, child.motionFrom(parent, false))
            assertEquals(Motion.Back, parent.motionFrom(child, false))
        }
        assertEquals(Motion.Cover, note.motionFrom(search, false))
        assertEquals(Motion.Cover, search.motionFrom(note, false))
        assertEquals(Motion.Forward, note.motionFrom(search, true))
    }

    @Test fun writingAndLinkedProjectsReturnToTheNote() {
        val note = Page(Tab.Notes, noteId = "a", links = 1)
        for (child in listOf(note.copy(settings = SettingsPage.WRITING), note.copy(linkedProject = "project"))) {
            assertEquals(Motion.Forward, child.motionFrom(note, false))
            assertEquals(Motion.Back, note.motionFrom(child, false))
        }
    }

    @Test fun openingAnExistingNoteAndReturningKeepTheCoverTransition() {
        val list = Page(Tab.Notes)
        val editor = list.copy(noteId = first.id)
        for (transition in listOf(editor.motionFrom(list, false), list.motionFrom(editor, false))) {
            assertEquals(Motion.Cover, transition)
            assertEquals(280, checkNotNull(transition).millis)
            assertEquals(0, transition.rise)
            assertEquals(0.3f, transition.startAlpha, 0f)
        }
    }

    @Test fun changingTabsTakesPrecedenceOverTheRestoredPage() {
        val tasks = Page(Tab.Tasks, projectId = "garden")
        val shelf = Page(Tab.Notes, pdf = "list")
        for ((from, to) in listOf(tasks to shelf, shelf to tasks)) {
            val tab = checkNotNull(to.motionFrom(from, false))
            assertEquals(4, tab.rise)
            assertEquals(300, tab.millis)
            val root = Page(to.tab)
            for (page in listOf(to.motionFrom(root, false), root.motionFrom(to, false))) {
                assertEquals(0, checkNotNull(page).rise)
                assertEquals(220, page.millis)
            }
        }
    }

    @Test fun tabOrderAndSamePageUpdates() {
        val home = Page(Tab.Home)
        val notes = Page(Tab.Notes)
        assertEquals(Motion.NextTab, notes.motionFrom(home, false))
        assertEquals(Motion.PreviousTab, home.motionFrom(notes, false))
        val note = notes.copy(noteId = "a")
        assertNull(note.motionFrom(note.copy(), false))
        assertNull(note.motionFrom(note.copy(), true))
        assertNull(home.motionFrom(home, false))
    }
}
