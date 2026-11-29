package io.github.lingshf.pianocoach.ui

import android.graphics.Picture
import android.os.Handler
import android.os.Looper
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import com.caverock.androidsvg.RenderOptions
import com.caverock.androidsvg.SVG
import io.github.lingshf.pianocoach.score.ScorePage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.roundToInt

/** CSS that colours engraved notes by id; the ids come from Verovio (`xmlIdSeed: 1`). */
fun highlightCss(current: Collection<String>, matched: Collection<String>, demo: Collection<String>): String =
    buildString {
        // Verovio hides placeholders through an id-scoped rule that AndroidSVG does not apply.
        append(".placeholder { display: none; }\n")

        fun rule(ids: Collection<String>, color: String) {
            if (ids.isEmpty()) return
            append(ids.joinToString(", ") { "#$it, #$it *" })
            append(" { fill: $color; stroke: $color; color: $color; }\n")
        }
        rule(current, "#1E63D6")
        rule(matched, "#2E9E48")
        rule(demo, "#E07A10")
    }

/**
 * The coloured notes. Each page gets CSS for only the notes it engraves, so a highlight change
 * re-renders just the pages it touches rather than every page of a long score.
 */
data class Highlight(
    val current: Collection<String> = emptyList(),
    val matched: Collection<String> = emptyList(),
    val demo: Collection<String> = emptyList(),
) {
    fun cssFor(pageNoteIds: Set<String>): String =
        if (pageNoteIds.isEmpty()) {
            highlightCss(current, matched, demo)
        } else {
            highlightCss(current.filter { it in pageNoteIds }, matched.filter { it in pageNoteIds }, demo.filter { it in pageNoteIds })
        }
}

/**
 * The engraved pages, stacked. While [following], the view keeps the system of [measure] and the
 * next one in sight (AN15) and tints [measure]; dragging the score calls [onUserScroll], and the
 * follow button ([onFollow]) shows until following resumes. A page that cannot be drawn is
 * reported through [onPageError] rather than left blank.
 */
@Composable
fun ScoreView(
    pages: List<ScorePage>,
    engraving: Int,
    highlight: Highlight,
    measure: String?,
    following: Boolean,
    onUserScroll: () -> Unit,
    onFollow: () -> Unit,
    onViewport: (widthDp: Int, heightDp: Int) -> Unit,
    modifier: Modifier = Modifier,
    onPageError: (page: ScorePage, reason: String) -> Unit = { _, _ -> },
) {
    BoxWithConstraints(modifier.background(Color.White).testTag("score")) {
        val w = maxWidth.value.toInt()
        val h = maxHeight.value.toInt()
        LaunchedEffect(w, h) { if (w > 0 && h > 0) onViewport(w, h) }
        val scroll = rememberScrollState()
        val userScroll by rememberUpdatedState(onUserScroll)
        LaunchedEffect(scroll) {
            scroll.interactionSource.interactions.collect { if (it is DragInteraction.Start) userScroll() }
        }
        val widthPx = constraints.maxWidth.toFloat()
        val viewportPx = constraints.maxHeight
        val spans = remember(pages, measure, widthPx) { measure?.let { ScoreFollow.spans(pages.map { it.layout }, it, widthPx) } }
        LaunchedEffect(spans, following, viewportPx) {
            val (current, next) = spans ?: return@LaunchedEffect
            if (following) ScoreFollow.target(scroll.value, viewportPx, current, next)?.let { scroll.animateScrollTo(it) }
        }
        Column(Modifier.fillMaxSize().verticalScroll(scroll).testTag("score-scroll")) {
            pages.forEachIndexed { i, page ->
                val css = remember(page, highlight) { highlight.cssFor(page.layout.noteIds) }
                SvgPage(page, engraving, css, measure, onPageError, Modifier.testTag("score-page-$i"))
            }
        }
        if (!following) {
            Button(onClick = onFollow, modifier = Modifier.align(Alignment.BottomEnd).padding(8.dp).testTag("score-follow")) {
                Text("跟随 Follow")
            }
        }
    }
}

/**
 * Parses and draws engraved pages off the main thread, one at a time: AndroidSVG documents are not
 * thread-safe, and a page takes long enough to render that on the main thread it would delay the
 * demo's note commands. [pending] counts renders not yet shown, for tests that wait for the picture.
 */
const val PAGE_DRAWN = "drawn"
const val PAGE_DRAWING = "drawing"

object PageRenderer {
    @OptIn(ExperimentalCoroutinesApi::class)
    val dispatcher: CoroutineDispatcher = Dispatchers.Default.limitedParallelism(1)
    val pending = AtomicInteger(0)
    private val main = Handler(Looper.getMainLooper())

    /**
     * Runs [block] on [dispatcher] and resumes on the main looper, so a composition effect never
     * continues on a worker thread (the Compose test clock would run a frame there).
     */
    suspend fun <T> offMain(block: () -> T): T =
        suspendCancellableCoroutine { c ->
            val job =
                CoroutineScope(dispatcher).launch {
                    val result = runCatching(block)
                    main.post { c.resumeWith(result) }
                }
            c.invokeOnCancellation { job.cancel() }
        }
}

@Composable
private fun SvgPage(
    page: ScorePage,
    engraving: Int,
    css: String,
    measure: String?,
    onPageError: (page: ScorePage, reason: String) -> Unit,
    modifier: Modifier,
) {
    val pageError by rememberUpdatedState(onPageError)
    // Until a page is parsed, its layout gives the shape; the last picture stays until the next is ready.
    var svg by remember(page.svg, engraving) { mutableStateOf<SVG?>(null) }
    var picture by remember(page.svg, engraving) { mutableStateOf<Picture?>(null) }
    LaunchedEffect(page.svg, engraving) {
        PageRenderer.pending.incrementAndGet()
        try {
            svg = PageRenderer.offMain { SVG.getFromString(page.svg) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            pageError(page, "the page is not drawable SVG (${e.message ?: e.javaClass.simpleName})")
        } finally {
            PageRenderer.pending.decrementAndGet()
        }
    }
    LaunchedEffect(svg, css) {
        val doc = svg ?: return@LaunchedEffect
        PageRenderer.pending.incrementAndGet()
        try {
            // A newer highlight cancels this one; a cancelled render is never shown.
            picture = PageRenderer.offMain { render(doc, css) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            pageError(page, "the page could not be rendered (${e.message ?: e.javaClass.simpleName})")
        } finally {
            PageRenderer.pending.decrementAndGet()
        }
    }
    val ratio =
        svg?.let { size(it).let { (w, h) -> w / h } }
            ?: page.layout.aspect.takeIf { page.layout.systems.isNotEmpty() }
            ?: 1f
    val box = measure?.let { m -> page.layout.systems.firstNotNullOfOrNull { s -> s.measures[m]?.let { it to s.box.height } } }
    // Says whether the page shows notes yet, for tests and accessibility services.
    val drawn = picture != null
    BoxWithConstraints(modifier.fillMaxWidth().aspectRatio(ratio).semantics { stateDescription = if (drawn) PAGE_DRAWN else PAGE_DRAWING }) {
        box?.let { (b, systemHeight) ->
            // Behind the notes: a tint over the measure, a little above and below its staff lines.
            val pad = systemHeight * MEASURE_PAD
            Box(
                Modifier
                    .offset(maxWidth * b.left, maxHeight * (b.top - pad))
                    .size(maxWidth * (b.right - b.left), maxHeight * (b.height + 2 * pad))
                    .background(MeasureTint)
                    .testTag("score-measure"),
            )
        }
        Canvas(Modifier.fillMaxSize()) {
            val pic = picture ?: return@Canvas
            drawIntoCanvas { canvas ->
                val c = canvas.nativeCanvas
                c.save()
                c.scale(size.width / pic.width, size.height / pic.height)
                c.drawPicture(pic)
                c.restore()
            }
        }
    }
}

/** The document's own size: without one AndroidSVG squashes a viewBox-only SVG. */
private fun size(svg: SVG): Pair<Float, Float> {
    val w = svg.documentWidth.takeIf { it > 0 } ?: svg.documentViewBox?.width() ?: 1f
    val h = svg.documentHeight.takeIf { it > 0 } ?: svg.documentViewBox?.height() ?: 1f
    return w to h
}

private fun render(svg: SVG, css: String): Picture {
    val (w, h) = size(svg)
    return svg.renderToPicture(w.roundToInt().coerceAtLeast(1), h.roundToInt().coerceAtLeast(1), RenderOptions().css(css))
}

private const val MEASURE_PAD = 0.15f
private val MeasureTint = Color(0x331E63D6)

/** Verovio scale for the screen: larger notation on tablets. */
fun verovioScaleFor(widthDp: Int): Int = if (widthDp >= 840) 55 else 42
