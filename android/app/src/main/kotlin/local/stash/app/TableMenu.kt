package local.stash.app

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import local.stash.document.*
import local.stash.editor.NoteView
import local.stash.editor.tableColor

private enum class TablePage { MAIN, OPTIONS, COLOR, WIDTH }
private val backgrounds = listOf(
    "None" to null, "Red" to "#dc726033", "Orange" to "#e8a84140", "Yellow" to "#e3d84a45",
    "Green" to "#64ae7040", "Blue" to "#5b9cd440", "Purple" to "#a885cc40",
)

@Composable
internal fun TableMenu(note: NoteView, edit: (Transaction.() -> Boolean) -> Unit) {
    var page by remember { mutableStateOf<TablePage?>(null) }
    Box {
        BarButton(R.drawable.ic_table, "Edit table", isOn = true) { page = TablePage.MAIN }
        val current = page ?: return@Box
        val editor = note.editor
        val options = editor.ask { tableOptions() } ?: return@Box
        val selecting = editor.state.selection.kind == Selection.Kind.CELLS
        fun change(command: Transaction.() -> Boolean) {
            page = null
            edit {
                if (!command()) return@edit false
                finishCellSelection()
                true
            }
        }
        fun back() {
            page = when (current) {
                TablePage.WIDTH -> TablePage.OPTIONS
                TablePage.COLOR -> if (selecting) TablePage.MAIN else TablePage.OPTIONS
                TablePage.OPTIONS -> TablePage.MAIN
                TablePage.MAIN -> null
            }
        }
        // Start every page at its top, even if the previous page was scrolled above a short keyboard.
        key(current) {
            Menu({ page = null }, keepKeyboard = true) {
                if (current != TablePage.MAIN) MenuItem("Back", R.drawable.ic_arrow_left) { back() }
                when (current) {
                    TablePage.MAIN -> {
                        if (selecting) {
                            if (editor.ask { canMergeCells }) MenuItem("Merge cells", R.drawable.ic_table) { change { mergeCells() } }
                            MenuItem("Cell color", R.drawable.ic_palette) { page = TablePage.COLOR }
                            MenuItem("Copy", R.drawable.ic_copy) {
                                page = null
                                note.home()?.onTextContextMenuItem(android.R.id.copy)
                            }
                            MenuItem("Clear contents", R.drawable.ic_minus) { change { clearCells() } }
                        } else {
                            MenuItem("Row below", R.drawable.ic_plus) { change { addRowAndEnter() } }
                            MenuItem("Column after", R.drawable.ic_plus) { change { addColumnAndEnter(after = true) } }
                            MenuItem("Select cells", R.drawable.ic_layout_grid) {
                                page = null
                                edit { selectCellsTo() }
                            }
                        }
                        if (editor.ask { canSplitCell }) MenuItem("Split cell", R.drawable.ic_table) { change { splitCell() } }
                        MenuItem("Table options", R.drawable.ic_ellipsis) { page = TablePage.OPTIONS }
                        Line()
                        if (options.canRemoveRow) MenuItem("Remove row", R.drawable.ic_minus) { change { deleteRow() } }
                        if (options.canRemoveColumn) MenuItem("Remove column", R.drawable.ic_minus) { change { deleteColumn() } }
                        MenuItem("Remove table", R.drawable.ic_trash, isDanger = true) { change { deleteTable() } }
                    }
                    TablePage.OPTIONS -> {
                        if (!selecting) {
                            MenuItem("Cell color", R.drawable.ic_palette) { page = TablePage.COLOR }
                            MenuItem("Column width", R.drawable.ic_columns_2) { page = TablePage.WIDTH }
                        }
                        MenuItem("Header row", isChosen = options.headerRow) { change { toggleHeader(HeaderPart.ROW) } }
                        MenuItem("Header column", isChosen = options.headerColumn) { change { toggleHeader(HeaderPart.COLUMN) } }
                        MenuItem("Header cell", isChosen = options.headerCell) { change { toggleHeader(HeaderPart.CELL) } }
                        Line()
                        MenuItem("Row above", R.drawable.ic_plus) { change { addRowAndEnter(after = false) } }
                        MenuItem("Column before", R.drawable.ic_plus) { change { addColumnAndEnter(after = false) } }
                        MenuItem("Paste") {
                            page = null
                            note.home()?.onTextContextMenuItem(android.R.id.paste)
                        }
                    }
                    TablePage.COLOR -> for ((label, value) in backgrounds) {
                        MenuItem(label, isChosen = options.color == value, thumb = {
                            Box(Modifier.size(20.dp).background(if (value == null) LocalStashColors.current.line
                                else Color(tableColor(value)), CircleShape))
                        }) { change { setCellColor(value) } }
                    }
                    TablePage.WIDTH -> {
                        for ((label, width) in listOf("Narrow" to 92, "Default" to 0, "Wide" to 200, "Extra wide" to 280)) {
                            MenuItem(label, isChosen = (options.width ?: 0) == width, detail = (if (width == 0) 130 else width).toString()) {
                                change { resizeColumn(width) }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
internal fun RowScope.CellActions(open: OpenNote, note: NoteView, edit: (Transaction.() -> Boolean) -> Unit) {
    open.version
    val count = note.editor.state.selection.selectedCells.size
    val canMerge = note.editor.ask { canMergeCells }
    BarButton(R.drawable.ic_check, "Finish selecting cells") { edit { finishCellSelection() } }
    TableMenu(note, edit)
    Row(Modifier.weight(1f).horizontalScroll(rememberScrollState()), verticalAlignment = Alignment.CenterVertically) {
        if (canMerge) BasicText("Merge cells",
            Modifier.focusProperties { canFocus = false }.clip(RoundedCornerShape(12.dp)).background(Color(0x2EFFFFFF))
                .clickable(role = Role.Button) { edit { mergeCells() && finishCellSelection() } }.padding(12.dp),
            StashType.button.copy(color = Color.White))
        else BasicText(if (count == 1) "Tap another cell" else "$count cells selected",
            Modifier.padding(horizontal = 8.dp), StashType.small.copy(color = Color.White))
        BarButton(R.drawable.ic_copy, "Copy cells") { note.home()?.onTextContextMenuItem(android.R.id.copy) }
        BarButton(R.drawable.ic_undo_2, "Undo", isEnabled = note.editor.canUndo) { note.undo() }
        BarButton(R.drawable.ic_redo_2, "Redo", isEnabled = note.editor.canRedo) { note.redo() }
    }
}
