package local.stash.storage

import java.io.File
import java.util.UUID
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive

data class PdfFile(
    val id: String, val name: String, val fingerprint: String, val available: Boolean,
    val page: Int, val zoom: Float, val x: Float, val y: Float,
)

class PdfLibrary internal constructor(private val file: LibraryFile) {
    private fun read(record: JsonElement): PdfFile {
        val position = record["reading"]
        return PdfFile(record.id, record.text("name"), record.text("fingerprint"), !record["unavailable"].bool,
            position["page"].long?.toInt() ?: 1, position["zoom"].double?.toFloat() ?: 1f,
            position["x"].double?.toFloat() ?: 0f, position["y"].double?.toFloat() ?: 0f)
    }

    suspend fun list(): List<PdfFile> = file.call("list_pdfs").list.map(::read)
    suspend fun add(source: File) = read(file.call("import_pdf", JsonPrimitive(source.absolutePath)))

    // PdfRenderer needs a seekable descriptor. Only expose the managed copy inside this library.
    fun source(pdf: PdfFile): File = File(file.folder, "pdfs/${UUID.fromString(pdf.id)}.pdf")

    suspend fun save(pdf: PdfFile) {
        val reading = jsonOf("page" to pdf.page, "zoom" to pdf.zoom, "x" to pdf.x, "y" to pdf.y)
        file.call("save_pdf_reading", jsonOf("id" to pdf.id, "reading" to reading))
    }
}
