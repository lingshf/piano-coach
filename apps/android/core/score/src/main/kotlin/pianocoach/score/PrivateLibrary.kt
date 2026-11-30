package pianocoach.score

/**
 * Pieces from the private `lingshf/scores` repo (docs/ux.md "Imported and private pieces"): read in
 * place from a local checkout the user picks, never copied into the app or its builds. The
 * checkout's `catalog.json` uses the library format (D12) with the same levels and tags as the
 * built-in catalog; each piece's `file` is relative to the checkout (as on Windows).
 */
object PrivateLibrary {
    const val CATALOG_FILE = "catalog.json"
    const val SOURCE = "private"

    /**
     * The private pieces of [catalogText] whose file [exists] (given as path segments inside the
     * checkout). Throws [IllegalArgumentException] when the catalog cannot be read, its levels or
     * tags differ from [shared], or a piece is not "private", reuses a built-in id or points
     * outside the checkout.
     */
    fun load(
        catalogText: String,
        shared: LibraryCatalog,
        exists: (List<String>) -> Boolean,
    ): List<LibraryPiece> {
        val catalog = LibraryCatalog.parse(catalogText)
        require(catalog.levels.map { it.level to it.name } == shared.levels.map { it.level to it.name } && vocabulary(catalog) == vocabulary(shared)) {
            "The private catalog's levels and tags must match the app's library."
        }
        val builtIn = shared.pieces.map { it.id }.toSet()
        val seen = HashSet<String>()
        return catalog.pieces.filter { piece ->
            val path = piece.file?.let(::segments)
            require(piece.source == SOURCE && piece.id !in builtIn && seen.add(piece.id) && path != null) {
                "Private piece ${piece.id} must be \"private\", have its own id and a file inside the checkout."
            }
            exists(path)
        }
    }

    /** A relative path's folders and name, or null if it is empty, absolute or leaves the checkout. */
    fun segments(file: String): List<String>? {
        if (file.isBlank() || file.startsWith('/') || file.contains('\\') || file.contains(':')) return null
        val parts = file.split('/').filter { it.isNotEmpty() && it != "." }
        return parts.takeIf { it.isNotEmpty() && ".." !in it }
    }

    private fun vocabulary(catalog: LibraryCatalog) = catalog.facets.flatMap { f -> f.values.keys.map { "${f.id}/$it" } }.toSet()
}
