package io.github.lingshf.pianocoach.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import pianocoach.practice.NoteResult

/** Root screen. Tablet-first: a side panel at ≥ 840 dp, stacked controls on phones. */
@Composable
fun PianoCoachApp(
    vm: AppViewModel,
    requestBluetooth: (onGranted: () -> Unit) -> Unit,
) {
    val state by vm.ui.collectAsState()
    val view by vm.practice.view.collectAsState()
    val sources by vm.midi.sources.collectAsState()
    val connection by vm.midi.state.collectAsState()
    val importer = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> uri?.let(vm::importScore) }
    val scanning by vm.midi.scanning.collectAsState()
    val scanError by vm.midi.scanError.collectAsState()

    val current = view?.current
    val currentIds = if (state.demoPlaying) emptyList() else current?.noteIds.orEmpty()
    val matchedIds = currentIds.filter { state.pitches[it] in view?.matchedPitches.orEmpty() }
    val css =
        remember(currentIds, matchedIds, state.demoHighlight) {
            highlightCss(currentIds - matchedIds.toSet(), matchedIds, state.demoHighlight)
        }
    val allPitches = remember(state.pitches) { state.pitches.values.toSet() }
    val demoPitches = state.demoHighlight.mapNotNull { state.pitches[it] }.toSet()
    val wrong = view?.takeIf { it.lastResult == NoteResult.WRONG && !state.demoPlaying }?.lastPlayed

    val context = LocalContext.current
    val licenseDocs = remember(context) { LicenseDocs(context.assets) }
    var showLicenses by rememberSaveable { mutableStateOf(false) }
    if (showLicenses) LicensesScreen(licenseDocs, onClose = { showLicenses = false })

    MaterialTheme {
        Surface(Modifier.fillMaxSize()) {
            BoxWithConstraints(Modifier.safeDrawingPadding()) {
                val wide = maxWidth >= 840.dp
                val widthDp = maxWidth.value.toInt()
                val scoreHeight = maxHeight * 0.45f
                val keyboardRange = keyboardRangeFor(allPitches, if (wide) 4 else 2)
                val controls = @Composable { m: Modifier ->
                    PracticeControls(
                        state,
                        view,
                        onScore = vm::selectScore,
                        onImport = { importer.launch(ScoreImportTypes) },
                        onDelete = vm::deleteScore,
                        onDismissImportError = vm::dismissImportError,
                        onHands = vm::setHands,
                        onSection = vm::setSection,
                        onGoal = vm::setGoal,
                        onDemo = vm::toggleDemo,
                        onTempo = vm::setDemoTempo,
                        onPause = vm::togglePause,
                        onRestart = vm::restartPractice,
                        onReport = vm::showReport,
                        modifier = m,
                    )
                }
                val input = @Composable { m: Modifier ->
                    InputSourcePanel(
                        sources,
                        connection,
                        scanning,
                        scanError,
                        vm.midi.available,
                        onConnect = vm::connect,
                        onDisconnect = vm::disconnect,
                        onScan = { requestBluetooth { vm.scanBluetooth() } },
                        modifier = m,
                    )
                }
                val about = @Composable {
                    TextButton(onClick = { showLicenses = true }, modifier = Modifier.testTag("openLicenses")) { Text("Licenses") }
                }
                val score = @Composable { m: Modifier ->
                    Box(m) {
                        ScoreView(
                            state.pages,
                            css,
                            state.currentPage,
                            onViewport = { w, h -> vm.setViewport(w, h, verovioScaleFor(widthDp)) },
                            modifier = Modifier.fillMaxSize(),
                        )
                        if (state.loading) CircularProgressIndicator(Modifier.align(Alignment.Center))
                    }
                }
                Column(Modifier.fillMaxSize()) {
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
                                about()
                            }
                        }
                    } else {
                        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            score(Modifier.fillMaxWidth().height(scoreHeight))
                            controls(Modifier.fillMaxWidth())
                            input(Modifier.fillMaxWidth())
                            about()
                        }
                    }
                    state.audioError?.let { Text(it, color = Color(0xFFC62828), modifier = Modifier.padding(horizontal = 12.dp)) }
                    state.error?.let { Text(it, color = Color(0xFFC62828), modifier = Modifier.padding(horizontal = 12.dp)) }
                    PracticeStatus(view, state.demoPlaying, Modifier.padding(horizontal = 12.dp, vertical = 6.dp))
                    PianoKeyboard(
                        range = keyboardRange,
                        expected = if (state.demoPlaying) demoPitches else current?.pitches?.toSet().orEmpty(),
                        matched = view?.matchedPitches.orEmpty(),
                        wrong = wrong,
                        onKey = vm::onScreenKey,
                        modifier = Modifier.fillMaxWidth().height(if (wide) 180.dp else 130.dp),
                    )
                }
            }
            state.report?.let { r -> ReportDialog(r, onRestart = vm::restartPractice, onDismiss = vm::dismissReport) }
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
