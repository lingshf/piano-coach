package io.github.lingshf.pianocoach.score

import android.content.Context
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import pianocoach.score.ExpectedEvent
import pianocoach.score.ExpectedEventBuilder
import pianocoach.score.HandSelection
import java.io.File
import java.util.concurrent.Executors
import java.util.zip.ZipInputStream

data class ScoreInfo(val asset: String, val title: String)

/** A loaded score: everything Practice and Playback need, independent of layout. */
class LoadedScore(
    val info: ScoreInfo,
    val timemap: List<ExpectedEventBuilder.TimemapEntry>,
    val mei: ExpectedEventBuilder.MeiIndex,
    val pitches: Map<String, Int>,
) {
    fun events(hands: HandSelection): List<ExpectedEvent> =
        ExpectedEventBuilder.build(timemap, mei, hands) { pitches[it] }

    val measures: IntRange
        get() = mei.notes.values.minOf { it.measureNumber }..mei.notes.values.maxOf { it.measureNumber }
}

/** One engraved page; [svg] comes straight from Verovio. */
data class ScorePage(val svg: String)

/** What the app needs from the Score context; [ScoreEngine] is the Verovio implementation. */
interface ScoreBackend {
    suspend fun listScores(): List<ScoreInfo>

    suspend fun load(info: ScoreInfo): LoadedScore

    /** Lays out [score] for a viewport of [widthDp] x [heightDp]. */
    suspend fun render(
        score: LoadedScore,
        widthDp: Int,
        heightDp: Int,
        scale: Int,
    ): List<ScorePage>

    /** 0-based page index of a note of [score] in its last layout, or -1. */
    suspend fun pageOf(
        score: LoadedScore,
        noteId: String,
    ): Int
}

/**
 * Score context on Android: bundled MusicXML → Verovio → expected events and SVG pages.
 * All toolkit calls run on one dedicated thread because Verovio is not thread-safe.
 */
class ScoreEngine(private val context: Context) : ScoreBackend {
    private val thread = Executors.newSingleThreadExecutor { r -> Thread(r, "verovio") }.asCoroutineDispatcher()
    private var toolkit: VerovioToolkit? = null

    /** The score the toolkit holds now; only touched on [thread]. */
    private var current: LoadedScore? = null

    override suspend fun listScores(): List<ScoreInfo> =
        withContext(thread) {
            val names =
                context.assets
                    .list(SCORES_DIR)
                    .orEmpty()
                    .filter { it.endsWith(".musicxml") }
                    .sorted()
            names.map { name ->
                val xml =
                    context.assets
                        .open("$SCORES_DIR/$name")
                        .bufferedReader()
                        .use { it.readText() }
                ScoreInfo(name, titleOf(xml) ?: name.removeSuffix(".musicxml"))
            }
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
        val xml =
            context.assets
                .open("$SCORES_DIR/${info.asset}")
                .bufferedReader()
                .use { it.readText() }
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
            (1..tk.pageCount).map { ScorePage(tk.renderToSvg(it)) }
        }

    override suspend fun pageOf(
        score: LoadedScore,
        noteId: String,
    ): Int = withContext(thread) { if (current === score) toolkit().pageWithElement(noteId) - 1 else -1 }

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
