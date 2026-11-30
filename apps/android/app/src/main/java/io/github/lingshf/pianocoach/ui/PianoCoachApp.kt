package io.github.lingshf.pianocoach.ui

import androidx.activity.compose.BackHandler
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.lingshf.pianocoach.input.ConnectionState
import io.github.lingshf.pianocoach.input.FakePiano
import io.github.lingshf.pianocoach.input.MidiInput
import io.github.lingshf.pianocoach.score.LibraryAssets
import io.github.lingshf.pianocoach.score.ScoreInfo
import pianocoach.practice.NoteResult
import pianocoach.practice.TempoResult

/** Root screen bound to the app's [AppViewModel]. */
@Composable
fun PianoCoachApp(
    vm: AppViewModel,
    requestBluetooth: (onGranted: () -> Unit) -> Unit,
) {
    val importer = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> uri?.let(vm::importScore) }
    val folderPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri -> uri?.let(vm::setPrivateFolder) }
    PianoCoachScreen(
        vm.core,
        vm.midi,
        vm.fakePiano,
        onImport = { importer.launch(ScoreImportTypes) },
        onScan = { requestBluetooth { vm.scanBluetooth() } },
        onPickPrivateFolder = { folderPicker.launch(null) },
        onRemovePrivateFolder = vm::removePrivateFolder,
    )
}

/**
 * The app: top-level screens in a navigation shell (docs/ux.md "Navigation") and the full-screen
 * practice screen. [fakePiano] (debug builds and tests) adds a panel that plays the simulated piano.
 */
@Composable
fun PianoCoachScreen(
    core: AppCore,
    midi: MidiInput,
    fakePiano: FakePiano?,
    onImport: () -> Unit,
    onScan: () -> Unit,
    onPickPrivateFolder: (() -> Unit)? = null,
    onRemovePrivateFolder: () -> Unit = { core.setPrivateFolder(null) },
) {
    val state by core.ui.collectAsState()
    val profiles by core.profiles.collectAsState()
    val active = profiles.list?.active
    val sources by midi.sources.collectAsState()
    val connection by midi.state.collectAsState()
    val scanning by midi.scanning.collectAsState()
    val scanError by midi.scanError.collectAsState()
    val history by core.history.collectAsState()

    val context = LocalContext.current
    val licenseDocs = remember(context) { LicenseDocs(context.assets) }
    var showLicenses by rememberSaveable { mutableStateOf(false) }
    var historyScore by rememberSaveable { mutableStateOf<String?>(null) }
    var historyTitle by rememberSaveable { mutableStateOf("") }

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
    val reconnect =
        when (val c = connection) {
            is ConnectionState.Lost -> sources.firstOrNull { it.name == c.name }
            is ConnectionState.Failed -> sources.firstOrNull { it.name == c.name }
            else -> null
        }?.let { s -> { midi.connect(s) } }
    val pianoPill = @Composable { compact: Boolean ->
        PianoPill(connection, reconnect, midi::disconnect, onSettings = { core.navigate(Screen.SETTINGS) }, compact = compact)
    }

    PianoCoachTheme {
        Surface(Modifier.fillMaxSize()) {
            if (active == null) {
                Box(Modifier.safeDrawingPadding()) { ProfilePicker(profiles, onPick = core::selectProfile, onManage = core::openProfiles) }
            } else {
                BackHandler(enabled = state.screen != Screen.HOME) { core.back() }
                BoxWithConstraints(Modifier.safeDrawingPadding()) {
                    val rail = maxWidth >= RailWidth
                    if (state.screen == Screen.PRACTICE) {
                        PracticeScreen(
                            core,
                            state,
                            fakePiano,
                            onImport = onImport,
                            input = inputPanel,
                            pianoPill = { pianoPill(!rail) },
                            onHistory = { info ->
                                historyScore = AppCore.historyId(info)
                                historyTitle = info.title
                            },
                            wide = maxWidth >= 840.dp,
                            widthDp = maxWidth.value.toInt(),
                            height = maxHeight,
                        )
                    } else if (state.screen == Screen.DETAIL) {
                        NavigationShell(state.detailBack, rail, core::navigate) { m ->
                            PieceDetailScreen(
                                core,
                                state,
                                history,
                                pianoPill = { pianoPill(!rail) },
                                onHistory = { info ->
                                    historyScore = AppCore.historyId(info)
                                    historyTitle = info.title
                                },
                                wide = maxWidth >= 840.dp,
                                modifier = m,
                            )
                        }
                    } else {
                        NavigationShell(state.screen, rail, core::navigate) { m ->
                            Column(m) {
                                val title =
                                    when (state.screen) {
                                        Screen.LIBRARY -> "Library"
                                        Screen.HISTORY -> "History"
                                        Screen.SETTINGS -> "Settings"
                                        else -> "Piano Coach"
                                    }
                                ScreenHeader(title) {
                                    TopActions(
                                        active,
                                        piano = { pianoPill(!rail) },
                                        onSwitchProfile = core::showProfilePicker,
                                        onSettings = { core.navigate(Screen.SETTINGS) }.takeIf { state.screen != Screen.SETTINGS },
                                    )
                                }
                                val body = Modifier.weight(1f).fillMaxWidth()
                                when (state.screen) {
                                    Screen.LIBRARY ->
                                        LibraryScreen(
                                            state.scores,
                                            state.library,
                                            state.libraryFilter,
                                            history,
                                            state.selected,
                                            onFilter = core::setLibraryFilter,
                                            onOpen = core::openPiece,
                                            onClose = {},
                                            privateFolder = state.privateFolder,
                                            onPickPrivateFolder = onPickPrivateFolder,
                                            onRemovePrivateFolder = onRemovePrivateFolder,
                                            asScreen = true,
                                            onImport = onImport,
                                            modifier = body,
                                        )
                                    Screen.HISTORY ->
                                        HistoryOverview(history, onOpen = { id, t ->
                                            historyScore = id
                                            historyTitle = t
                                        }, modifier = body)
                                    Screen.SETTINGS ->
                                        SettingsScreen(
                                            piano = { inputPanel(Modifier.fillMaxWidth()) },
                                            profiles = { ProfilesSettings(profiles, core::showProfilePicker, core::openProfiles) },
                                            onLicenses = { showLicenses = true },
                                            modifier = body,
                                            developer = fakePiano?.let { f -> { FakePianoPanel(f, core, Modifier.fillMaxWidth()) } },
                                        )
                                    else ->
                                        HomeScreen(
                                            state.scores,
                                            history,
                                            state.selected,
                                            onPractise = core::practise,
                                            onLibrary = { core.navigate(Screen.LIBRARY) },
                                            onOpen = core::openPiece,
                                            modifier = body,
                                        )
                                }
                            }
                        }
                    }
                }
            }
            state.editingDetails?.let { info ->
                ImportDetailsDialog(info, state.library, state.detailsError, onSave = core::saveDetails, onClose = core::closeDetails)
            }
            historyScore?.let { scoreId ->
                HistoryScreen(
                    historyTitle,
                    scoreId,
                    history,
                    state.historyError,
                    onDelete = core::deleteHistoryEntry,
                    onClearAll = { core.clearHistory(scoreId) },
                    onDismissError = core::dismissHistoryError,
                    onClose = { historyScore = null },
                )
            }
            if (showLicenses) {
                val credits = remember(state.scores) { state.scores.mapNotNull { it.piece?.attribution ?: it.attribution }.distinct() }
                LicensesScreen(licenseDocs, onClose = { showLicenses = false }, credits = credits)
            }
            if (profiles.managing) {
                ProfilesDialog(
                    profiles,
                    onAdd = core::addProfile,
                    onUpdate = core::updateProfile,
                    onDelete = core::deleteProfile,
                    onDismissError = core::dismissProfileError,
                    onClose = core::closeProfiles,
                )
            }
            state.report?.let { r ->
                ReportDialog(r, onRestart = core::restartPractice, onDismiss = core::dismissReport, bestBefore = state.bestBefore)
            }
            state.tempoReport?.let { r ->
                TempoReportDialog(r, onRestart = core::restartPractice, onDismiss = core::dismissReport, bestBefore = state.bestBefore)
            }
        }
    }
}

/** The full-screen practice screen: a top bar with Back, the score, its controls and the keyboard. */
@Composable
private fun PracticeScreen(
    core: AppCore,
    state: AppUiState,
    fakePiano: FakePiano?,
    onImport: () -> Unit,
    input: @Composable (Modifier) -> Unit,
    pianoPill: @Composable () -> Unit,
    onHistory: (ScoreInfo) -> Unit,
    wide: Boolean,
    widthDp: Int,
    height: Dp,
) {
    val view by core.practice.view.collectAsState()
    val tempoView by core.tempo.view.collectAsState()
    val tempoMode = state.mode == PracticeMode.TEMPO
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
    val selected = state.selected
    val scoreHeight = height * 0.45f
    val keyboardRange = keyboardRangeFor(allPitches, if (wide) 4 else 2)
    val controls = @Composable { m: Modifier ->
        PracticeControls(
            state,
            view,
            onLibrary = { core.navigate(Screen.LIBRARY) },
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
            onEditDetails = core::editDetails,
        )
    }
    val fake = @Composable { m: Modifier ->
        fakePiano?.let { FakePianoPanel(it, core, m) }
    }
    val about = @Composable {
        TextButton(onClick = { selected?.let(onHistory) }, enabled = selected != null, modifier = Modifier.testTag("openHistory")) {
            Text("Practice history")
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
    Column(Modifier.fillMaxSize().testTag("practiceScreen")) {
        Row(Modifier.fillMaxWidth().height(48.dp).padding(end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = core::back, modifier = Modifier.testTag("back")) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
            }
            Text(
                selected?.piece?.title?.inLanguage(LibraryAssets.chinese) ?: selected?.title.orEmpty(),
                style = MaterialTheme.typography.titleMedium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f).testTag("practiceTitle"),
            )
            pianoPill()
        }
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
        val errorColour = MaterialTheme.colorScheme.error
        state.audioError?.let { Text(it, color = errorColour, modifier = Modifier.padding(horizontal = 12.dp)) }
        state.pianoError?.let {
            Text(
                it,
                color = errorColour,
                modifier = Modifier.padding(horizontal = 12.dp).testTag("piano-error"),
            )
        }
        state.pianoStuckNotes?.let {
            Row(Modifier.padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(it, color = errorColour, modifier = Modifier.weight(1f).testTag("piano-stuck-notes"))
                TextButton(onClick = core::dismissStuckNotes, modifier = Modifier.testTag("piano-stuck-dismiss")) { Text("Dismiss") }
            }
        }
        state.error?.let { Text(it, color = errorColour, modifier = Modifier.padding(horizontal = 12.dp)) }
        if (tempoMode) {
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
            modifier = Modifier.fillMaxWidth().height(if (wide) 180.dp else 130.dp),
        )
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
