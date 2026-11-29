package io.github.lingshf.pianocoach.score

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import pianocoach.score.ExpectedEvent
import pianocoach.score.ExpectedEventBuilder
import pianocoach.score.HandSelection
import pianocoach.score.PageLayout
import pianocoach.score.ScoreImport
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.Executors
import java.util.zip.ZipInputStream

/** A bundled score ([asset] in the APK) or one the user imported ([asset] in app storage). */
data class ScoreInfo(val asset: String, val title: String, val imported: Boolean = false)

/** A loaded score: everything Practice and Playback need, independent of layout. Open for test scores. */
open class LoadedScore(
    val info: ScoreInfo,
    val timemap: List<ExpectedEventBuilder.TimemapEntry>,
    val mei: ExpectedEventBuilder.MeiIndex,
    val pitches: Map<String, Int>,
) {
    open fun events(hands: HandSelection): List<ExpectedEvent> =
        ExpectedEventBuilder.build(timemap, mei, hands) { pitches[it] }

    open val measures: IntRange
        get() = mei.notes.values.minOf { it.measureNumber }..mei.notes.values.maxOf { it.measureNumber }

    /** Quarters in each measure of the whole score (tempo-mode count-in, R6.3). */
    val measureQuarters: Map<Int, Double> by lazy { ExpectedEventBuilder.measureQuarters(timemap, mei) }
}

/** One engraved page; [svg] comes straight from Verovio, [layout] says where its systems and measures are. */
data class ScorePage(val svg: String, val layout: PageLayout = PageLayout.EMPTY) {
    companion object {
        /** Engraved pages with their layouts; a page that cannot be followed fails the engraving, saying which. */
        fun of(svgs: List<String>): List<ScorePage> =
            svgs.mapIndexed { i, svg ->
                val layout =
                    try {
                        PageLayout.parse(svg)
                    } catch (e: IllegalArgumentException) {
                        throw IllegalStateException("Could not lay out page ${i + 1} of the score: ${e.message}", e)
                    }
                ScorePage(svg, layout)
            }
    }
}

/** What the app needs from the Score context; [ScoreEngine] is the Verovio implementation. */
interface ScoreBackend {
    suspend fun listScores(): List<ScoreInfo>

    suspend fun load(info: ScoreInfo): LoadedScore

    /**
     * Checks and copies a user's MusicXML or MXL file into app storage (AN9); [displayName] gives
     * the file name the user picked. Both lambdas may block (a document provider can be remote), so
     * they are called off the main thread. Throws [pianocoach.score.ScoreImportException] if it is
     * not a score.
     */
    suspend fun importScore(
        displayName: () -> String,
        open: () -> InputStream,
    ): ScoreInfo

    /**
     * Removes an imported score; bundled scores stay and a copy that is already gone is fine.
     * Throws if the copy is still there afterwards.
     */
    suspend fun deleteScore(info: ScoreInfo)

    /** Lays out [score] for a viewport of [widthDp] x [heightDp]. */
    suspend fun render(
        score: LoadedScore,
        widthDp: Int,
        heightDp: Int,
        scale: Int,
    ): List<ScorePage>
}

/**
 * Score context on Android: bundled or imported MusicXML → Verovio → expected events and SVG pages.
 * All toolkit calls run on one dedicated thread because Verovio is not thread-safe.
 */
class ScoreEngine(private val context: Context) : ScoreBackend {
    private val thread = Executors.newSingleThreadExecutor { r -> Thread(r, "verovio") }.asCoroutineDispatcher()
    private var toolkit: VerovioToolkit? = null

    /** The score the toolkit holds now; only touched on [thread]. */
    private var current: LoadedScore? = null

    /** User scores: app-private storage only, never the repo or a build artifact. */
    private val importDir = File(context.filesDir, IMPORT_DIR)
    private val importLock = Mutex()

    override suspend fun listScores(): List<ScoreInfo> =
        withContext(Dispatchers.IO) {
            val bundled =
                context.assets
                    .list(SCORES_DIR)
                    .orEmpty()
                    .filter { it.endsWith(".musicxml") }
                    .sorted()
                    .map { name -> ScoreInfo(name, titleOf(readBundled(name)) ?: name.removeSuffix(".musicxml")) }
            val imported =
                importLock.withLock {
                    importDir
                        .listFiles { f -> f.isFile && f.name.endsWith(".${ScoreImport.EXTENSION}") }
                        .orEmpty()
                        .map { f -> ScoreInfo(f.name, titleOf(f.readText()) ?: f.nameWithoutExtension, imported = true) }
                        .sortedWith(compareBy({ it.title.lowercase() }, { it.asset.removeSuffix(".${ScoreImport.EXTENSION}").lowercase() }))
                }
            bundled + imported
        }

    override suspend fun importScore(
        displayName: () -> String,
        open: () -> InputStream,
    ): ScoreInfo =
        withContext(Dispatchers.IO) {
            val displayName = displayName()
            val xml = ScoreImport.musicXml(open().use { ScoreImport.readBounded(it) })
            importLock.withLock {
                importDir.mkdirs()
                val name = ScoreImport.storedName(displayName, importDir.list().orEmpty().toSet())
                val target = File(importDir, name)
                val partial = File(importDir, "$name.partial")
                try {
                    partial.writeText(xml)
                    check(partial.renameTo(target)) { "Could not save $name" }
                } finally {
                    partial.delete()
                }
                ScoreInfo(name, ScoreImport.title(xml) ?: target.nameWithoutExtension, imported = true)
            }
        }

    override suspend fun deleteScore(info: ScoreInfo) {
        if (!info.imported) return
        withContext(Dispatchers.IO) {
            importLock.withLock {
                val file = importedFile(info)
                if (!file.delete() && file.exists()) throw IOException("the stored copy could not be removed")
            }
        }
    }

    private fun readBundled(name: String): String =
        context.assets
            .open("$SCORES_DIR/$name")
            .bufferedReader()
            .use { it.readText() }

    /** Only a plain name inside [importDir]; never a path that leaves it. */
    private fun importedFile(info: ScoreInfo): File {
        val file = File(importDir, info.asset)
        require(file.parentFile == importDir && info.asset.endsWith(".${ScoreImport.EXTENSION}") && !info.asset.contains('/') && !info.asset.contains('\\')) {
            "Bad score ${info.asset}"
        }
        return file
    }

    override suspend fun load(info: ScoreInfo): LoadedScore =
        withContext(thread) {
            val tk = loadInto(info)
            val timemap = ExpectedEventBuilder.parseTimemap(tk.renderToTimemap(TIMEMAP_OPTIONS))
            val mei = ExpectedEventBuilder.parseMei(tk.getMei())
            val pitches =
                timemap.asSequence().flatMap { it.on }.distinct().associateWith { id ->
                    Json
                        .parseToJsonElement(tk.getMidiValuesForElement(id))
                        .jsonObject
                        .getValue("pitch")
                        .jsonPrimitive.int
                }
            LoadedScore(info, timemap, mei, pitches).also { current = it }
        }

    private fun loadInto(info: ScoreInfo): VerovioToolkit {
        val tk = toolkit()
        current = null
        val xml = if (info.imported) importedFile(info).readText() else readBundled(info.asset)
        tk.setOptions("""{"xmlIdSeed": 1}""")
        check(tk.loadData(xml)) { "Verovio could not load ${info.asset}" }
        return tk
    }

    override suspend fun render(
        score: LoadedScore,
        widthDp: Int,
        heightDp: Int,
        scale: Int,
    ): List<ScorePage> =
        withContext(thread) {
            // A newer load may have replaced the toolkit's score; the seeded ids stay the same on reload.
            val tk = if (current === score) toolkit() else loadInto(score.info).also { current = score }
            val options =
                """{"scale": $scale, "pageWidth": ${widthDp * 100 / scale}, "pageHeight": ${heightDp * 100 / scale},
            |"adjustPageHeight": true, "breaks": "auto", "header": "none", "footer": "none", "svgViewBox": true,
            |"pageMarginLeft": 20, "pageMarginRight": 20, "pageMarginTop": 20, "pageMarginBottom": 20}
                """.trimMargin()
            tk.setOptions(options)
            tk.redoLayout("{}")
            ScorePage.of((1..tk.pageCount).map { tk.renderToSvg(it) })
        }

    private fun toolkit(): VerovioToolkit = toolkit ?: VerovioToolkit(unpackResources().absolutePath).also { toolkit = it }

    /** Verovio reads its fonts from a directory, so the bundled data is copied out of the APK once. */
    private fun unpackResources(): File {
        val dir = File(context.filesDir, "verovio-$VEROVIO_VERSION")
        val marker = File(dir, ".complete")
        if (marker.exists()) return dir
        dir.deleteRecursively()
        dir.mkdirs()
        val root = dir.canonicalFile
        ZipInputStream(context.assets.open(DATA_ZIP).buffered()).use { zip ->
            while (true) {
                val entry = zip.nextEntry ?: break
                val out = File(dir, entry.name).canonicalFile
                require(out.path.startsWith(root.path + File.separator)) { "Bad entry ${entry.name}" }
                if (entry.isDirectory) {
                    out.mkdirs()
                } else {
                    out.parentFile?.mkdirs()
                    out.outputStream().use { zip.copyTo(it) }
                }
            }
        }
        marker.writeText("ok")
        return dir
    }

    companion object {
        const val VEROVIO_VERSION = "6.4.1"
        private const val SCORES_DIR = "scores"
        private const val IMPORT_DIR = "imported"
        private const val DATA_ZIP = "verovio-data.zip"
        private const val TIMEMAP_OPTIONS = """{"includeMeasures": true, "includeRests": false}"""

        fun titleOf(musicXml: String): String? =
            Regex("<(work-title|movement-title)>([^<]+)</")
                .find(musicXml)
                ?.groupValues
                ?.get(2)
                ?.trim()
    }
}
