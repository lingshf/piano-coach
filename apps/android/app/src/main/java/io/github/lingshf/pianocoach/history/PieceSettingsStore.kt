package io.github.lingshf.pianocoach.history

import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import pianocoach.practice.PieceSettings
import pianocoach.practice.PieceSettingsFile
import java.io.File
import java.io.IOException

/** One profile's practice settings of every piece, by history id (AN31, R10.8, R14.7). Local only. */
interface PieceSettingsStore {
    /** Empty if none are saved yet. Throws [UnreadableHistoryException] if the saved settings cannot be read. */
    suspend fun load(): Map<String, PieceSettings>

    suspend fun save(pieces: Map<String, PieceSettings>)
}

/** Keeps nothing on disk; for tests. */
class MemoryPieceSettingsStore(
    var pieces: Map<String, PieceSettings> = emptyMap(),
) : PieceSettingsStore {
    override suspend fun load() = pieces

    override suspend fun save(pieces: Map<String, PieceSettings>) {
        this.pieces = pieces
    }
}

/**
 * `settings-<id>.json`, written like the history: a temporary file replaces the old one, and a file
 * that cannot be read is moved aside (`.unreadable…`), never overwritten silently.
 */
class FilePieceSettingsStore(
    private val file: File,
    private val io: CoroutineDispatcher = Dispatchers.IO,
) : PieceSettingsStore {
    override suspend fun load(): Map<String, PieceSettings> =
        withContext(io) {
            if (!file.exists()) return@withContext emptyMap()
            try {
                PieceSettingsFile.decode(file.readText())
            } catch (e: IllegalArgumentException) {
                val aside =
                    generateSequence(0) { it + 1 }
                        .map { File(file.path + if (it == 0) ".unreadable" else ".unreadable-$it") }
                        .first { !it.exists() }
                if (!file.renameTo(aside)) throw UnreadableHistoryException("The practice settings could not be read", false, e)
                throw UnreadableHistoryException("The practice settings could not be read; they were kept as ${aside.name} and new ones started", true, e)
            }
        }

    override suspend fun save(pieces: Map<String, PieceSettings>) =
        withContext(io) {
            file.parentFile?.mkdirs()
            val tmp = File(file.path + ".tmp")
            tmp.writeText(PieceSettingsFile.encode(pieces))
            if (!tmp.renameTo(file) && !(file.delete() && tmp.renameTo(file))) {
                tmp.delete()
                throw IOException("Could not save the practice settings")
            }
        }
}
