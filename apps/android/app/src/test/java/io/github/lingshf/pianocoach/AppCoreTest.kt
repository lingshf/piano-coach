package io.github.lingshf.pianocoach

import io.github.lingshf.pianocoach.playback.Synth
import io.github.lingshf.pianocoach.score.LoadedScore
import io.github.lingshf.pianocoach.score.ScoreBackend
import io.github.lingshf.pianocoach.score.ScoreInfo
import io.github.lingshf.pianocoach.score.ScorePage
import io.github.lingshf.pianocoach.ui.AppCore
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import pianocoach.input.KeyEvent
import pianocoach.practice.Section
import pianocoach.score.ExpectedEventBuilder
import pianocoach.score.HandSelection
import pianocoach.score.ScoreImport
import java.io.File
import java.io.InputStream

/** AppCore orchestration with a fake Score backend and synth: no Verovio, audio or device. */
@OptIn(ExperimentalCoroutinesApi::class)
class AppCoreTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")

    private fun score(name: String) =
        LoadedScore(
            ScoreInfo("$name.musicxml", name),
            ExpectedEventBuilder.parseTimemap(File(fixtures, "verovio/$name.timemap.json").readText()),
            ExpectedEventBuilder.parseMei(File(fixtures, "verovio/$name.mei").readText()),
            ExpectedEventBuilder.parsePitchMap(File(fixtures, "verovio/$name.pitches.json").readText()),
        )

    private val cMajor = score("c-major-scale")
    private val twinkle = score("twinkle")

    /** Loads and renders complete only when the test says so, in any order. */
    private class FakeBackend(val scores: List<LoadedScore>) : ScoreBackend {
        val loads = mutableListOf<Pair<String, CompletableDeferred<LoadedScore>>>()
        val renders = mutableListOf<Pair<Int, CompletableDeferred<List<ScorePage>>>>()

        val imported = mutableListOf<ScoreInfo>()

        override suspend fun listScores() = scores.map { it.info } + imported

        var deleteFails = false

        override suspend fun importScore(
            displayName: () -> String,
            open: () -> InputStream,
        ): ScoreInfo {
            val xml = ScoreImport.musicXml(open().use { ScoreImport.readBounded(it) })
            val name = ScoreImport.storedName(displayName(), imported.map { it.asset }.toSet())
            return ScoreInfo(name, ScoreImport.title(xml) ?: name, imported = true).also { imported += it }
        }

        override suspend fun deleteScore(info: ScoreInfo) {
            if (deleteFails) throw java.io.IOException("the stored copy could not be removed")
            imported.remove(info)
        }

        override suspend fun load(info: ScoreInfo) = CompletableDeferred<LoadedScore>().also { loads += info.asset to it }.await()

        override suspend fun render(
            score: LoadedScore,
            widthDp: Int,
            heightDp: Int,
            scale: Int,
        ): List<ScorePage> = CompletableDeferred<List<ScorePage>>().also { renders += widthDp to it }.await()

        override suspend fun pageOf(
            score: LoadedScore,
            noteId: String,
        ) = 0

        fun pending(asset: String) = loads.last { it.first == asset }.second

        fun finishLoad(score: LoadedScore) = pending(score.info.asset).complete(score)
    }

    private class FakeSynth(var error: String? = null) : Synth {
        val on = mutableListOf<Int>()

        override fun start() = error

        override fun stop() {}

        override fun noteOn(
            pitch: Int,
            velocity: Int,
        ) {
            on += pitch
        }

        override fun noteOff(pitch: Int) {}

        override fun allNotesOff() {}
    }

    private class Harness(
        scope: TestScope,
        val backend: FakeBackend,
        val synth: FakeSynth = FakeSynth(),
    ) {
        val keys = MutableSharedFlow<KeyEvent>(extraBufferCapacity = 64)
        val core = AppCore(scope.backgroundScope, backend, synth, keys, clockMs = { 1000 })

        fun expected() =
            core.practice.view.value!!
                .current.pitches

        fun play(pitch: Int) = check(keys.tryEmit(KeyEvent.Played(pitch, 90, 1000)))
    }

    private fun TestScope.harness(
        vararg scores: LoadedScore,
        synth: FakeSynth = FakeSynth(),
    ): Harness {
        val h = Harness(this, FakeBackend(scores.toList()), synth)
        runCurrent()
        return h
    }

    @Test
    fun keysAreNeverGradedDuringTheDemoAndRebuildsStopIt() =
        runTest(UnconfinedTestDispatcher()) {
            val h = harness(cMajor)
            h.backend.finishLoad(cMajor)
            runCurrent()

            for (rebuild in listOf<() -> Unit>(
                { h.core.restartPractice() },
                { h.core.setHands(HandSelection.RIGHT) },
                { h.core.setSection(Section(1, 2)) },
                { h.core.setGoal(4) },
            )) {
                h.core.toggleDemo()
                assertTrue(h.core.ui.value.demoPlaying)
                h.expected().forEach { h.play(it) }
                h.expected().forEach { h.core.onScreenKey(it, down = true) }
                assertEquals(
                    "no key graded during the demo",
                    0,
                    h.core.practice.view.value!!
                        .cursor,
                )

                rebuild()
                assertFalse("a rebuild stops the demo", h.core.ui.value.demoPlaying)
                assertFalse(
                    "the new practice runs",
                    h.core.practice.view.value!!
                        .paused,
                )
                runCurrent()
                assertFalse("the stopped demo does not come back", h.core.ui.value.demoPlaying)
                h.expected().forEach { h.play(it) }
                assertEquals(
                    "keys are graded again",
                    1,
                    h.core.practice.view.value!!
                        .cursor,
                )
                h.core.restartPractice()
            }
        }

    @Test
    fun aDemoThatEndsOnItsOwnResumesPractice() =
        runTest(UnconfinedTestDispatcher()) {
            val h = harness(cMajor)
            h.backend.finishLoad(cMajor)
            runCurrent()
            h.core.setSection(Section(1, 1))
            h.core.toggleDemo()
            assertTrue(
                h.core.practice.view.value!!
                    .paused,
            )
            advanceTimeBy(60_000)
            runCurrent()
            assertFalse(h.core.ui.value.demoPlaying)
            assertFalse(
                h.core.practice.view.value!!
                    .paused,
            )
            assertTrue(h.synth.on.isNotEmpty())
        }

    @Test
    fun aStaleLoadNeverOverwritesTheNewSelection() =
        runTest(UnconfinedTestDispatcher()) {
            val h = harness(cMajor, twinkle)
            h.backend.finishLoad(cMajor)
            runCurrent()
            assertNotNull(h.core.practice.view.value)

            h.core.selectScore(twinkle.info)
            assertNull("the old practice stops while the new score loads", h.core.practice.view.value)
            h.core.toggleDemo()
            assertFalse("nothing to demo while loading", h.core.ui.value.demoPlaying)

            h.core.selectScore(cMajor.info)
            h.core.selectScore(twinkle.info)
            h.backend.finishLoad(twinkle)
            runCurrent()
            assertEquals(twinkle.pitches, h.core.ui.value.pitches)
            val twinkleFirst = h.expected()

            h.backend.pending(cMajor.info.asset).completeExceptionally(IllegalStateException("late failure"))
            runCurrent()
            assertEquals(twinkle.info, h.core.ui.value.selected)
            assertEquals(twinkle.pitches, h.core.ui.value.pitches)
            assertEquals(twinkleFirst, h.expected())
            assertNull("a stale failure is not shown", h.core.ui.value.error)
            assertFalse(h.core.ui.value.loading)
        }

    @Test
    fun onlyTheLatestRenderIsPublished() =
        runTest(UnconfinedTestDispatcher()) {
            val h = harness(cMajor)
            h.backend.finishLoad(cMajor)
            runCurrent()
            h.core.setViewport(800, 600, 40)
            h.core.setViewport(1200, 600, 40)
            val (w2, latest) = h.backend.renders.last()
            assertEquals(1200, w2)
            latest.complete(listOf(ScorePage("new")))
            h.backend.renders
                .first()
                .second
                .complete(listOf(ScorePage("old")))
            runCurrent()
            assertEquals(listOf(ScorePage("new")), h.core.ui.value.pages)

            h.core.setViewport(900, 600, 40)
            h.core.selectScore(cMajor.info)
            h.backend.renders
                .last()
                .second
                .complete(listOf(ScorePage("stale")))
            runCurrent()
            assertTrue(
                "a render for the previous selection is dropped",
                h.core.ui.value.pages
                    .isEmpty(),
            )
        }

    @Test
    fun theReportOpensWhenAOneEventSectionReachesItsGoal() =
        runTest(UnconfinedTestDispatcher()) {
            val h = harness(cMajor)
            h.backend.finishLoad(cMajor)
            runCurrent()
            h.core.setHands(HandSelection.LEFT)
            h.core.setSection(Section(1, 1))
            h.core.setGoal(2)
            val pitches = h.expected()
            assertEquals(
                "one expected event in the section",
                1,
                h.core.practice.view.value!!
                    .totalEvents,
            )
            pitches.forEach { h.play(it) }
            assertNull(h.core.ui.value.report)
            pitches.forEach { h.play(it) }
            assertTrue(
                h.core.practice.view.value!!
                    .finished,
            )
            assertEquals(
                0,
                h.core.practice.view.value!!
                    .cursor,
            )
            val report = h.core.ui.value.report
            assertNotNull("the finished report is shown", report)
            assertTrue(report!!.goalReached)
        }

    @Test
    fun missingAudioIsShownAndTheDemoDoesNotPretendToPlay() =
        runTest(UnconfinedTestDispatcher()) {
            val synth = FakeSynth(error = "no audio")
            val h = harness(cMajor, synth = synth)
            h.backend.finishLoad(cMajor)
            runCurrent()
            assertEquals("no audio", h.core.ui.value.audioError)
            h.core.toggleDemo()
            assertFalse(h.core.ui.value.demoPlaying)
            assertFalse(
                h.core.practice.view.value!!
                    .paused,
            )

            synth.error = null
            h.core.toggleDemo()
            assertTrue("audio is retried", h.core.ui.value.demoPlaying)
            assertNull(h.core.ui.value.audioError)
        }

    @Test
    fun importedScoreIsListedAndSelectedAndCanBeRemoved() =
        runTest(UnconfinedTestDispatcher()) {
            val h = harness(cMajor)
            h.backend.finishLoad(cMajor)
            runCurrent()

            val xml = "<score-partwise><work><work-title>My Song</work-title></work></score-partwise>"
            h.core.importScore({ "my song.xml" }) { xml.byteInputStream() }
            runCurrent()
            val mine = h.core.ui.value.selected!!
            assertTrue(mine.imported)
            assertEquals("My Song", mine.title)
            assertEquals(listOf(cMajor.info, mine), h.core.ui.value.scores)
            assertTrue("the imported score is loading", h.core.ui.value.loading)
            assertFalse(h.core.ui.value.importing)
            assertNull(h.core.ui.value.importError)

            h.core.deleteScore(cMajor.info)
            runCurrent()
            assertEquals("bundled scores cannot be removed", 2, h.core.ui.value.scores.size)

            h.backend.deleteFails = true
            h.core.deleteScore(mine)
            runCurrent()
            assertTrue(
                h.core.ui.value.importError!!
                    .contains("could not be removed"),
            )
            assertEquals("a failed removal keeps the list", listOf(cMajor.info, mine), h.core.ui.value.scores)
            assertEquals("and the selection", mine, h.core.ui.value.selected)

            h.backend.deleteFails = false
            h.core.deleteScore(mine)
            runCurrent()
            assertNull(h.core.ui.value.importError)
            assertEquals(listOf(cMajor.info), h.core.ui.value.scores)
            assertEquals("removing the selected score selects the first", cMajor.info, h.core.ui.value.selected)
        }

    @Test
    fun aRejectedImportShowsWhyAndKeepsTheCurrentScore() =
        runTest(UnconfinedTestDispatcher()) {
            val h = harness(cMajor)
            h.backend.finishLoad(cMajor)
            runCurrent()
            val before = h.core.practice.view.value

            h.core.importScore({ "notes.xml" }) { "<html></html>".byteInputStream() }
            runCurrent()
            assertEquals(cMajor.info, h.core.ui.value.selected)
            assertEquals(listOf(cMajor.info), h.core.ui.value.scores)
            assertTrue(
                h.core.ui.value.importError!!
                    .contains("not MusicXML"),
            )
            assertFalse(h.core.ui.value.importing)
            assertTrue("practice is untouched", before === h.core.practice.view.value)

            h.core.importScore({ "broken.xml" }) { throw java.io.IOException("permission revoked") }
            runCurrent()
            assertTrue(
                h.core.ui.value.importError!!
                    .contains("permission revoked"),
            )
            h.core.dismissImportError()
            assertNull(h.core.ui.value.importError)
        }
}
