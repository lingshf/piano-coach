package io.github.lingshf.pianocoach.score

import android.content.ContentResolver
import android.net.Uri
import android.provider.DocumentsContract
import pianocoach.score.ScoreImport
import java.io.File

/** A checkout of the private scores repo (docs/ux.md), read in place: nothing is copied. */
interface ScoreFolder {
    val name: String

    /** The bytes of the file at [path] (folders, then its name), or null when it is not there. */
    fun read(path: List<String>): ByteArray?

    fun exists(path: List<String>): Boolean
}

/** A folder the user picked with the system folder picker (SAF); [tree] keeps a persisted read grant. */
class TreeFolder(private val resolver: ContentResolver, private val tree: Uri) : ScoreFolder {
    override val name: String
        get() = displayName(DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))) ?: "Private scores"

    override fun read(path: List<String>): ByteArray? = find(path)?.let { doc -> resolver.openInputStream(doc)?.use { ScoreImport.readBounded(it) } }

    override fun exists(path: List<String>) = find(path) != null

    /** Walks [path] one name at a time, so it never leaves the picked folder. */
    private fun find(path: List<String>): Uri? {
        var id = DocumentsContract.getTreeDocumentId(tree)
        for (segment in path) {
            id = child(id, segment) ?: return null
        }
        return DocumentsContract.buildDocumentUriUsingTree(tree, id)
    }

    private fun child(
        parent: String,
        name: String,
    ): String? {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parent)
        val columns = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME)
        resolver.query(children, columns, null, null, null)?.use { c ->
            while (c.moveToNext()) if (c.getString(1) == name) return c.getString(0)
        }
        return null
    }

    private fun displayName(doc: Uri): String? =
        runCatching {
            resolver.query(doc, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0) else null
            }
        }.getOrNull()
}

/** A plain directory (tests and the emulator journey). */
class DirFolder(private val root: File) : ScoreFolder {
    override val name: String get() = root.name

    override fun read(path: List<String>) = file(path).takeIf { it.isFile }?.readBytes()

    override fun exists(path: List<String>) = file(path).isFile

    private fun file(path: List<String>) = path.fold(root) { dir, name -> File(dir, name) }
}
