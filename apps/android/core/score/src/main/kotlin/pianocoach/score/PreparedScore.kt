package pianocoach.score

/**
 * A score ready to load, from one parse of its MusicXML (AN35): the [drawn] score ([Fingering.decorate]),
 * its [performance] ([PerformanceScore.parse] of the drawn score) and the engraver's copy
 * ([RendererXml.prepare] of the drawn score). Each equals what the separate calls give.
 */
class PreparedScore(
    val drawn: String,
    val performance: PerformanceScore?,
    val engraved: String,
) {
    companion object {
        /** Throws [ScoreRejectedException] as [PerformanceScore.parse] does. */
        fun of(
            musicXml: String,
            marks: Map<Int, FingerMark>,
            display: FingeringDisplay,
        ): PreparedScore {
            val doc =
                try {
                    Fingering.parse(musicXml).also { Fingering.decorateDocument(it, marks, display) }
                } catch (_: Exception) {
                    // Drawn as it is, like a failed decorate.
                    return PreparedScore(musicXml, PerformanceScore.parse(musicXml), RendererXml.prepare(musicXml))
                }
            val drawn = Fingering.serialize(doc)
            val performance = PerformanceScore.parse(doc.documentElement)
            return PreparedScore(drawn, performance, RendererXml.prepare(doc, drawn))
        }
    }
}
