package io.github.lingshf.pianocoach.score

/** A built-in song taken unedited from PDMX (AN17); the licences are those in fixtures/complex/SOURCES.md. */
data class BundledScore(
    val asset: String,
    val title: String,
    val work: String,
    val license: String,
) {
    /** The in-app credit: work · from PDMX / MuseScore.com · licence (fixtures/complex/SOURCES.md). */
    val attribution get() = "$work · from PDMX / MuseScore.com · $license"
}

object BundledScores {
    val all =
        listOf(
            BundledScore("fur-elise-woo59.musicxml", "Für Elise (Beethoven)", "Beethoven, Bagatelle in A minor WoO 59 \"Für Elise\"", "CC0 1.0"),
            BundledScore(
                "chopin-nocturne-op9-no2.musicxml",
                "Nocturne Op. 9 No. 2 (Chopin)",
                "Chopin, Nocturne in E-flat major Op. 9 No. 2",
                "Public Domain Mark 1.0",
            ),
            BundledScore("satie-gymnopedie-1.musicxml", "Gymnopédie No. 1 (Satie)", "Satie, Gymnopédie No. 1 (1888)", "CC0 1.0"),
        )

    fun byAsset(asset: String) = all.firstOrNull { it.asset == asset }
}
