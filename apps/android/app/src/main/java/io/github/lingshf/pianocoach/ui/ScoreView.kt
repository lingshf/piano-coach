package io.github.lingshf.pianocoach.ui

import android.graphics.Picture
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.platform.testTag
import com.caverock.androidsvg.RenderOptions
import com.caverock.androidsvg.SVG
import io.github.lingshf.pianocoach.score.ScorePage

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

@Composable
fun ScoreView(
    pages: List<ScorePage>,
    css: String,
    currentPage: Int,
    onViewport: (widthDp: Int, heightDp: Int) -> Unit,
    modifier: Modifier = Modifier,
) {
    BoxWithConstraints(modifier.background(Color.White).testTag("score")) {
        val w = maxWidth.value.toInt()
        val h = maxHeight.value.toInt()
        LaunchedEffect(w, h) { if (w > 0 && h > 0) onViewport(w, h) }
        val list = rememberLazyListState()
        LaunchedEffect(currentPage, pages.size) {
            if (currentPage in pages.indices) list.animateScrollToItem(currentPage)
        }
        LazyColumn(Modifier.fillMaxSize(), state = list) {
            itemsIndexed(pages) { _, page -> SvgPage(page.svg, css) }
        }
    }
}

@Composable
private fun SvgPage(svgText: String, css: String) {
    val svg = remember(svgText) { runCatching { SVG.getFromString(svgText) }.getOrNull() } ?: return
    val ratio =
        remember(svg) {
            val w = svg.documentWidth.takeIf { it > 0 } ?: svg.documentViewBox?.width() ?: 1f
            val h = svg.documentHeight.takeIf { it > 0 } ?: svg.documentViewBox?.height() ?: 1f
            w / h
        }
    val picture: Picture = remember(svg, css) { svg.renderToPicture(RenderOptions().css(css)) }
    Box(Modifier.fillMaxWidth().aspectRatio(ratio)) {
        Canvas(Modifier.fillMaxSize()) {
            drawIntoCanvas { canvas ->
                val c = canvas.nativeCanvas
                c.save()
                c.scale(size.width / picture.width, size.height / picture.height)
                c.drawPicture(picture)
                c.restore()
            }
        }
    }
}

/** Verovio scale for the screen: larger notation on tablets. */
fun verovioScaleFor(widthDp: Int): Int = if (widthDp >= 840) 55 else 42
