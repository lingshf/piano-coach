package io.github.lingshf.pianocoach.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import io.github.lingshf.pianocoach.input.FakePiano
import io.github.lingshf.pianocoach.input.MidiInput
import pianocoach.practice.NoteResult
import pianocoach.practice.TempoResult
import pianocoach.profile.ProfileMode

/** Root screen bound to the app's [AppViewModel]. */
@Composable
fun PianoCoachApp(
    vm: AppViewModel,
    requestBluetooth: (onGranted: () -> Unit) -> Unit,
) {
    val importer = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> uri?.let(vm::importScore) }
    PianoCoachScreen(
        vm.core,
        vm.midi,
        vm.fakePiano,
        onImport = { importer.launch(ScoreImportTypes) },
        onScan = { requestBluetooth { vm.scanBluetooth() } },
    )
}

/**
 * The practice screen. Tablet-first: a side panel at ≥ 840 dp, stacked controls on phones.
 * [fakePiano] (debug builds and tests) adds a panel that plays the simulated piano.
 */
@Composable
fun PianoCoachScreen(
    core: AppCore,
    midi: MidiInput,
    fakePiano: FakePiano?,
    onImport: () -> Unit,
    onScan: () -> Unit,
) {
    val state by core.ui.collectAsState()
    val profiles by core.profiles.collectAsState()
    val active = profiles.list?.active
    val kid = active?.mode == ProfileMode.KID
    // Kid mode opens on its home; a song card opens practice (docs/ux.md).
    var kidHome by rememberSaveable(active?.id) { mutableStateOf(true) }
    val view by core.practice.view.collectAsState()
    val tempoView by core.tempo.view.collectAsState()
    val tempoMode = state.mode == PracticeMode.TEMPO
    val sources by midi.sources.collectAsState()
    val connection by midi.state.collectAsState()
    val scanning by midi.scanning.collectAsState()
    val scanError by midi.scanError.collectAsState()

    val current = if (tempoMode) tempoView?.nextEvent?.takeIf { tempoView?.started == true } else view?.current
    val matchedPitches = if (tempoMode) tempoView?.matchedPitches.orEmpty() else view?.matchedPitches.orEmpty()
    val currentIds = if (state.demoPlaying) emptyList() else current?.noteIds.orEmpty()
    val matchedIds = currentIds.filter { state.pitches[it] in matchedPitches }
    val highlight =
        remember(currentIds, matchedIds, state.demoHighlight) {
            Highlight(currentIds - matchedIds.toSet(), matchedIds, state.demoHighlight)
        }
    val allPitches = remember(state.pitches) { state.pitches.values.toSet() }
    val demoPitches = state.demoHighlight.mapNotNull { state.pitches[it] }.toSet()
    val wrong =
        if (state.demoPlaying) {
            null
        } else if (tempoMode) {
            tempoView?.takeIf { it.lastResult == TempoResult.WRONG }?.lastPlayed
        } else {
            view?.takeIf { it.lastResult == NoteResult.WRONG }?.lastPlayed
        }

    val context = LocalContext.current
    val licenseDocs = remember(context) { LicenseDocs(context.assets) }
    var showLicenses by rememberSaveable { mutableStateOf(false) }
    if (showLicenses) {
        val credits = remember(state.scores) { state.scores.mapNotNull { it.piece?.attribution ?: it.attribution }.distinct() }
        LicensesScreen(licenseDocs, onClose = { showLicenses = false }, credits = credits)
    }
    val history by core.history.collectAsState()
    var showHistory by rememberSaveable { mutableStateOf(false) }
    var showLibrary by rememberSaveable { mutableStateOf(false) }
    if (showLibrary && !kid) {
        LibraryScreen(
            state.scores,
            state.library,
            state.libraryFilter,
            history,
            state.selected,
            onFilter = core::setLibraryFilter,
            onOpen = core::selectScore,
            onClose = { showLibrary = false },
        )
    }
    val selected = state.selected
    if (showHistory && selected != null) {
        val scoreId = AppCore.historyId(selected)
        HistoryScreen(
            selected.title,
            scoreId,
            history,
            state.historyError,
            onDelete = core::deleteHistoryEntry,
            onClearAll = { core.clearHistory(scoreId) },
            onDismissError = core::dismissHistoryError,
            onClose = { showHistory = false },
        )
    }

    val inputPanel = @Composable { m: Modifier ->
        InputSourcePanel(
            sources,
            connection,
            scanning,
            scanError,
            midi.available,
            onConnect = midi::connect,
            onDisconnect = midi::disconnect,
            onScan = onScan,
            modifier = m,
        )
    }

    MaterialTheme {
        Surface(Modifier.fillMaxSize()) {
            if (active == null) {
                Box(Modifier.safeDrawingPadding()) { ProfilePicker(profiles, onPick = core::selectProfile, onParent = core::askParentGate) }
            } else {
                BoxWithConstraints(Modifier.safeDrawingPadding()) {
                    val wide = maxWidth >= 840.dp
                    val widthDp = maxWidth.value.toInt()
                    val scoreHeight = maxHeight * 0.45f
                    val keyboardRange = keyboardRangeFor(allPitches, if (wide) 4 else 2)
                    val controls = @Composable { m: Modifier ->
                        if (kid) {
                            KidPracticeControls(
                                state.hands,
                                state.demoTempo,
                                state.demoPlaying,
                                onHands = core::setHands,
                                onSpeed = core::setDemoTempo,
                                onDemo = core::toggleDemo,
                                modifier = m,
                            )
                        } else {
                            PracticeControls(
                                state,
                                view,
                                onLibrary = { showLibrary = true },
                                onImport = onImport,
                                onDelete = core::deleteScore,
                                onDismissImportError = core::dismissImportError,
                                onHands = core::setHands,
                                onSection = core::setSection,
                                onGoal = core::setGoal,
                                onDemo = core::toggleDemo,
                                onTempo = core::setDemoTempo,
                                onPause = core::togglePause,
                                onRestart = core::restartPractice,
                                onReport = core::showReport,
                                modifier = m,
                                tempoView = tempoView,
                                onMode = core::setMode,
                                onTempoPercent = core::setTempoPercent,
                                onMetronome = core::setMetronome,
                                onStartTempo = core::startTempo,
                            )
                        }
                    }
                    // Kid profiles set up the piano in the parent area (D11).
                    val input = @Composable { m: Modifier -> if (!kid) inputPanel(m) }
                    val fake = @Composable { m: Modifier ->
                        fakePiano?.let { FakePianoPanel(it, core, m) }
                    }
                    val about = @Composable {
                        if (!kid) {
                            Row {
                                TextButton(onClick = { showHistory = true }, enabled = selected != null, modifier = Modifier.testTag("openHistory")) {
                                    Text("Practice history")
                                }
                                TextButton(onClick = { showLicenses = true }, modifier = Modifier.testTag("openLicenses")) { Text("Licenses") }
                            }
                        }
                    }
                    val score = @Composable { m: Modifier ->
                        Box(m) {
                            ScoreView(
                                state.pages,
                                state.engraving,
                                highlight,
                                state.followMeasure,
                                state.following,
                                onUserScroll = core::pauseFollow,
                                onFollow = core::resumeFollow,
                                onViewport = { w, h -> core.setViewport(w, h, verovioScaleFor(widthDp)) },
                                modifier = Modifier.fillMaxSize(),
                                onPageError = core::pageFailed,
                                zoom = state.zoom,
                                onZoom = core::setZoom,
                                kid = kid,
                            )
                            if (state.loading) CircularProgressIndicator(Modifier.align(Alignment.Center))
                            selected?.attribution?.let {
                                Text(
                                    it,
                                    style = MaterialTheme.typography.bodySmall,
                                    modifier =
                                        Modifier
                                            .align(Alignment.BottomStart)
                                            .background(MaterialTheme.colorScheme.surface.copy(alpha = 0.85f))
                                            .padding(4.dp)
                                            .testTag("attribution"),
                                )
                            }
                        }
                    }
                    Column(Modifier.fillMaxSize()) {
                        ProfileBar(
                            active,
                            onSwitch = core::showProfilePicker,
                            onParent = core::askParentGate,
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 4.dp),
                            onHome =
                                if (kid && !kidHome) {
                                    {
                                        if (state.demoPlaying) core.toggleDemo()
                                        kidHome = true
                                    }
                                } else {
                                    null
                                },
                        )
                        if (kid && kidHome) {
                            KidHome(
                                active,
                                state.scores,
                                history,
                                selected,
                                onOpen = {
                                    core.selectScore(it)
                                    kidHome = false
                                },
                                modifier = Modifier.weight(1f).padding(16.dp),
                                catalog = state.library,
                            )
                        } else {
                            if (wide) {
                                Row(Modifier.weight(1f)) {
                                    score(Modifier.weight(1f).fillMaxHeight())
                                    Column(
                                        Modifier
                                            .width(360.dp)
                                            .fillMaxHeight()
                                            .verticalScroll(rememberScrollState())
                                            .padding(12.dp),
                                        verticalArrangement = Arrangement.spacedBy(12.dp),
                                    ) {
                                        controls(Modifier.fillMaxWidth())
                                        input(Modifier.fillMaxWidth())
                                        fake(Modifier.fillMaxWidth())
                                        about()
                                    }
                                }
                            } else {
                                Column(
                                    Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(8.dp),
                                    verticalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    score(Modifier.fillMaxWidth().height(scoreHeight))
                                    controls(Modifier.fillMaxWidth())
                                    input(Modifier.fillMaxWidth())
                                    fake(Modifier.fillMaxWidth())
                                    about()
                                }
                            }
                            state.audioError?.let { Text(it, color = Color(0xFFC62828), modifier = Modifier.padding(horizontal = 12.dp)) }
                            state.pianoError?.let {
                                Text(
                                    it,
                                    color = Color(0xFFC62828),
                                    modifier = Modifier.padding(horizontal = 12.dp).testTag("piano-error"),
                                )
                            }
                            state.pianoStuckNotes?.let {
                                Row(Modifier.padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Text(it, color = Color(0xFFC62828), modifier = Modifier.weight(1f).testTag("piano-stuck-notes"))
                                    TextButton(onClick = core::dismissStuckNotes, modifier = Modifier.testTag("piano-stuck-dismiss")) { Text("Dismiss") }
                                }
                            }
                            state.error?.let { Text(it, color = Color(0xFFC62828), modifier = Modifier.padding(horizontal = 12.dp)) }
                            if (kid) {
                                KidStatus(view, state.demoPlaying, Modifier.padding(horizontal = 12.dp, vertical = 6.dp))
                            } else if (tempoMode) {
                                TempoStatus(tempoView, state.demoPlaying, Modifier.padding(horizontal = 12.dp, vertical = 6.dp), state.demoOnPiano)
                            } else {
                                PracticeStatus(view, state.demoPlaying, Modifier.padding(horizontal = 12.dp, vertical = 6.dp), state.demoOnPiano)
                            }
                            PianoKeyboard(
                                range = keyboardRange,
                                expected = if (state.demoPlaying) demoPitches else current?.pitches?.toSet().orEmpty(),
                                matched = matchedPitches,
                                wrong = wrong,
                                onKey = core::onScreenKey,
                                modifier =
                                    Modifier.fillMaxWidth().height(
                                        if (kid) {
                                            KidKeys.Height
                                        } else if (wide) {
                                            180.dp
                                        } else {
                                            130.dp
                                        },
                                    ),
                                wrongColor = if (kid) KidStyle.Hint else WrongKey,
                                kid = kid,
                            )
                        }
                    }
                }
            }
            ParentGateDialog(profiles, onAnswer = { core.answerParentGate(it) }, onCancel = core::cancelParentGate)
            if (profiles.parentOpen) {
                ParentArea(
                    profiles,
                    onAdd = core::addProfile,
                    onUpdate = core::updateProfile,
                    onDelete = core::deleteProfile,
                    onDismissError = core::dismissProfileError,
                    onClose = core::closeParentArea,
                ) {
                    Text("Songs", style = MaterialTheme.typography.titleMedium)
                    OutlinedButton(onClick = onImport, modifier = Modifier.testTag("parentImport")) { Text("Import MusicXML") }
                    state.importError?.let { Text(it, color = KidStyle.Hint) }
                    Text("Piano", style = MaterialTheme.typography.titleMedium)
                    inputPanel(Modifier.fillMaxWidth())
                    TextButton(onClick = { showLicenses = true }) { Text("Licenses and music credits") }
                }
            }
            state.report?.let { r ->
                if (kid) {
                    KidResultDialog(r, state.bestBefore, onAgain = core::restartPractice, onHome = {
                        core.dismissReport()
                        kidHome = true
                    })
                } else {
                    ReportDialog(r, onRestart = core::restartPractice, onDismiss = core::dismissReport, bestBefore = state.bestBefore)
                }
            }
            state.tempoReport?.let { r ->
                TempoReportDialog(r, onRestart = core::restartPractice, onDismiss = core::dismissReport, bestBefore = state.bestBefore)
            }
        }
    }
}

/** MIME types the system picker may report for MusicXML and MXL files. */
private val ScoreImportTypes =
    arrayOf(
        "application/vnd.recordare.musicxml+xml",
        "application/vnd.recordare.musicxml",
        "application/xml",
        "text/xml",
        "application/zip",
        "application/octet-stream",
    )
