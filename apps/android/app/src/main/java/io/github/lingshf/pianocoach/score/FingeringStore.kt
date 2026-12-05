package io.github.lingshf.pianocoach.score

import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import pianocoach.score.FingerMarks
import pianocoach.score.FingeringDisplay
import java.io.File
import java.io.IOException

/** Where the user's fingers and whether fingering is shown are kept (docs/fingering.md). Local only. */
interface FingeringStore {
    /**
     * The saved marks; empty if there are none yet. Throws [UnreadableFingeringException] if they
     * cannot be read.
     */
    suspend fun readMarks(): FingerMarks

    suspend fun writeMarks(marks: FingerMarks)

    /** Which fingering is shown; [FingeringDisplay.KEY_NOTES] unless the user chose otherwise. */
    suspend fun readDisplay(): FingeringDisplay

    suspend fun writeDisplay(display: FingeringDisplay)
}

/** The saved fingering is not a fingering file. If [setAside], it was moved away and a new one may be written. */
class UnreadableFingeringException(
    message: String,
    val setAside: Boolean,
    cause: Throwable? = null,
) : IOException(message, cause)

/** Keeps nothing on disk; for tests. */
class MemoryFingeringStore(
    var marks: String? = null,
    var display: FingeringDisplay = FingeringDisplay.KEY_NOTES,
) : FingeringStore {
    override suspend fun readMarks(): FingerMarks =
        marks?.let {
            try {
                FingerMarks.decode(it)
            } catch (e: IllegalArgumentException) {
                throw UnreadableFingeringException("Your fingering could not be read", false, e)
            }
        } ?: FingerMarks.empty()

    override suspend fun writeMarks(marks: FingerMarks) {
        this.marks = marks.encode()
    }

    override suspend fun readDisplay() = display

    override suspend fun writeDisplay(display: FingeringDisplay) {
        this.display = display
    }
}

/**
 * `fingering.json` (the marks) and `display.json` (`{"fingering": "off" | "key" | "all"}`) in [dir]; the
 * earlier `{"fingering": false}` reads as off and `true` as key notes.
 * Writes replace the old file through a temporary one. Marks that cannot be read are moved aside to
 * `fingering.json.unreadable` (or `.unreadable-N`), never overwritten silently.
 */
class FileFingeringStore(
    private val dir: File,
    private val io: CoroutineDispatcher = Dispatchers.IO,
) : FingeringStore {
    private val marksFile get() = File(dir, "fingering.json")
    private val displayFile get() = File(dir, "display.json")

    override suspend fun readMarks(): FingerMarks =
        withContext(io) {
            val file = marksFile
            if (!file.exists()) return@withContext FingerMarks.empty()
            try {
                FingerMarks.decode(file.readText())
            } catch (e: IllegalArgumentException) {
                val aside =
                    generateSequence(0) { it + 1 }
                        .map { File(file.path + if (it == 0) ".unreadable" else ".unreadable-$it") }
                        .first { !it.exists() }
                if (!file.renameTo(aside)) throw UnreadableFingeringException("Your fingering could not be read", false, e)
                throw UnreadableFingeringException("Your fingering could not be read; it was kept as ${aside.name}", true, e)
            }
        }

    override suspend fun writeMarks(marks: FingerMarks) = withContext(io) { write(marksFile, marks.encode()) }

    override suspend fun readDisplay(): FingeringDisplay =
        withContext(io) {
            runCatching {
                val value = Json.parseToJsonElement(displayFile.readText()).jsonObject["fingering"]?.jsonPrimitive
                when {
                    value?.booleanOrNull == false -> FingeringDisplay.OFF
                    value?.isString == true -> DISPLAY_NAMES.entries.firstOrNull { it.value == value.contentOrNull }?.key
                    else -> null
                }
            }.getOrNull() ?: FingeringDisplay.KEY_NOTES
        }

    override suspend fun writeDisplay(display: FingeringDisplay) =
        withContext(io) { write(displayFile, JsonObject(mapOf("fingering" to JsonPrimitive(DISPLAY_NAMES.getValue(display)))).toString()) }

    private fun write(
        file: File,
        text: String,
    ) {
        dir.mkdirs()
        val tmp = File(file.path + ".tmp")
        tmp.writeText(text)
        // Some file systems do not replace an existing file on rename.
        if (!tmp.renameTo(file) && !(file.delete() && tmp.renameTo(file))) {
            tmp.delete()
            throw IOException("Could not save ${file.name}")
        }
    }
}

private val DISPLAY_NAMES = mapOf(FingeringDisplay.OFF to "off", FingeringDisplay.KEY_NOTES to "key", FingeringDisplay.ALL to "all")
