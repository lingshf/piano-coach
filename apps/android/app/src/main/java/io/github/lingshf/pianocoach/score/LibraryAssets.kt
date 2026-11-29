package io.github.lingshf.pianocoach.score

import android.content.res.AssetManager
import pianocoach.score.LibraryCatalog
import pianocoach.score.LibraryPiece
import java.io.FileNotFoundException
import java.util.Locale

/**
 * The library catalog bundled as `library/catalog.json` (D12) and how its `file` paths map to the
 * flat `scores/` assets. Asset names are history ids, so the existing ones are kept.
 */
object LibraryAssets {
    const val CATALOG = "library/catalog.json"

    /** fixtures/scores already has the project's own short Für Elise; the PDMX one is renamed (AN17). */
    private val renamed = mapOf("complex/scores/fur-elise.musicxml" to "fur-elise-woo59.musicxml")

    /** Whether the app shows Chinese titles first (docs/ux.md: the app's language large). */
    val chinese get() = Locale.getDefault().language == Locale.CHINESE.language

    fun assetName(file: String) = renamed[file] ?: file.substringAfterLast('/')

    fun byAsset(catalog: LibraryCatalog): Map<String, LibraryPiece> =
        catalog.pieces.mapNotNull { p -> p.file?.let { assetName(it) to p } }.toMap()

    /** Pieces credited under the score: everything not arranged by the project itself. */
    fun isThirdParty(piece: LibraryPiece) = piece.licence != null && piece.licence != "Piano Coach arrangement"

    fun read(assets: AssetManager): LibraryCatalog? =
        try {
            assets.open(CATALOG).use { LibraryCatalog.parse(it.readBytes().decodeToString()) }
        } catch (_: FileNotFoundException) {
            null
        }
}
