package io.github.lingshf.pianocoach.ui

import pianocoach.score.PageLayout

/** A vertical extent in px from the top of the score column. */
data class Span(val top: Float, val bottom: Float)

/** Where the score view scrolls to follow the music (AN15); pages are stacked at [widthPx] wide. */
object ScoreFollow {
    /** Room above and below a system's staff lines for stems, ledger lines and dynamics, per system height. */
    const val SYSTEM_PAD = 0.4f

    /** The system holding [measureId] and the one after it (the same on the last), or null if it is not engraved. */
    fun spans(
        pages: List<PageLayout>,
        measureId: String,
        widthPx: Float,
    ): Pair<Span, Span>? {
        val all = ArrayList<Span>()
        var current = -1
        var pageTop = 0f
        for (page in pages) {
            val height = widthPx / page.aspect
            for (s in page.systems) {
                if (measureId in s.measures) current = all.size
                val pad = s.box.height * SYSTEM_PAD * height
                all += Span(pageTop + s.box.top * height - pad, pageTop + s.box.bottom * height + pad)
            }
            pageTop += height
        }
        if (current < 0) return null
        return all[current] to (all.getOrNull(current + 1) ?: all[current])
    }

    /**
     * The scroll position that brings [current] and [next] into a [viewport] px high view scrolled to
     * [scroll], or null when both are already in view. The current system goes to the top, so a
     * whole new system turns in at once and the music never creeps line by line.
     */
    fun target(
        scroll: Int,
        viewport: Int,
        current: Span,
        next: Span,
    ): Int? {
        val top = current.top.coerceAtLeast(0f)
        if (top >= scroll && next.bottom <= scroll + viewport) return null
        return top.toInt()
    }
}
