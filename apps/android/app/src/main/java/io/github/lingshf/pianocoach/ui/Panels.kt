package io.github.lingshf.pianocoach.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import io.github.lingshf.pianocoach.input.ConnectionState
import io.github.lingshf.pianocoach.input.MidiSource
import io.github.lingshf.pianocoach.input.SourceKind
import io.github.lingshf.pianocoach.practice.PracticeView
import io.github.lingshf.pianocoach.practice.TempoView
import io.github.lingshf.pianocoach.score.ScoreInfo
import pianocoach.practice.NoteResult
import pianocoach.practice.PracticeReport
import pianocoach.practice.Section
import pianocoach.practice.Stars
import pianocoach.practice.TempoGrade
import pianocoach.practice.TempoReport
import pianocoach.practice.TempoResult
import pianocoach.score.HandSelection

private val noteNames = arrayOf("C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B")

fun noteName(pitch: Int): String = noteNames[pitch.mod(12)] + (pitch / 12 - 1)

private fun beatText(beat: Double) = if (beat % 1.0 == 0.0) beat.toInt().toString() else beat.toString()

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun PracticeControls(
    state: AppUiState,
    view: PracticeView?,
    onScore: (ScoreInfo) -> Unit,
    onImport: () -> Unit,
    onDelete: (ScoreInfo) -> Unit,
    onDismissImportError: () -> Unit,
    onHands: (HandSelection) -> Unit,
    onSection: (Section?) -> Unit,
    onGoal: (Int) -> Unit,
    onDemo: () -> Unit,
    onTempo: (Double) -> Unit,
    onPause: () -> Unit,
    onRestart: () -> Unit,
    onReport: () -> Unit,
    modifier: Modifier = Modifier,
    tempoView: TempoView? = null,
    onMode: (PracticeMode) -> Unit = {},
    onTempoPercent: (Int) -> Unit = {},
    onMetronome: (Boolean) -> Unit = {},
    onStartTempo: () -> Unit = {},
) {
    val tempoMode = state.mode == PracticeMode.TEMPO
    Column(modifier, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        var open by remember { mutableStateOf(false) }
        var confirmDelete by remember { mutableStateOf<ScoreInfo?>(null) }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.Center) {
            Box {
                OutlinedButton(onClick = { open = true }, modifier = Modifier.testTag("scorePicker")) {
                    Text(state.selected?.title ?: "Choose a score")
                }
                DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
                    state.scores.forEach { s ->
                        DropdownMenuItem(text = { Text(if (s.imported) "${s.title} (imported)" else s.title) }, onClick = {
                            open = false
                            onScore(s)
                        })
                    }
                }
            }
            TextButton(onClick = onImport, enabled = !state.importing, modifier = Modifier.testTag("importScore")) {
                Text(if (state.importing) "Importing…" else "Import score")
            }
            state.selected?.takeIf { it.imported }?.let { s ->
                TextButton(onClick = { confirmDelete = s }, modifier = Modifier.testTag("deleteScore")) { Text("Remove") }
            }
        }
        state.importError?.let { message ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(message, color = Color(0xFFC62828), modifier = Modifier.weight(1f).testTag("importError"))
                TextButton(onClick = onDismissImportError) { Text("OK") }
            }
        }
        confirmDelete?.let { s ->
            AlertDialog(
                onDismissRequest = { confirmDelete = null },
                title = { Text("Remove ${s.title}?") },
                text = { Text("The imported copy is deleted from this app. The original file is not changed.") },
                confirmButton = {
                    TextButton(onClick = {
                        confirmDelete = null
                        onDelete(s)
                    }) { Text("Remove") }
                },
                dismissButton = { TextButton(onClick = { confirmDelete = null }) { Text("Cancel") } },
            )
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            HandSelection.entries.forEach { h ->
                FilterChip(
                    selected = state.hands == h,
                    onClick = { onHands(h) },
                    label = {
                        Text(
                            when (h) {
                                HandSelection.RIGHT -> "Right hand"
                                HandSelection.LEFT -> "Left hand"
                                HandSelection.BOTH -> "Both hands"
                            },
                        )
                    },
                )
            }
        }
        state.measures?.let { all ->
            val sec = state.section ?: Section(all.first, all.last)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalArrangement = Arrangement.Center) {
                Text("Measures", Modifier.align(Alignment.CenterVertically))
                // With repeats or jumps a section follows performance order (R8.10), so its end may be numbered lower.
                val anyOrder = state.performanceOrder
                Stepper("from", sec.from, if (anyOrder) all else all.first..sec.to) { onSection(Section(it, sec.to).orWhole(all)) }
                state.repeats[sec.from]?.let { passes ->
                    Stepper("pass", sec.fromOccurrence, 1..passes) { onSection(Section(sec.from, sec.to, it).orWhole(all)) }
                }
                Stepper("to", sec.to, if (anyOrder) all else sec.from..all.last) { onSection(Section(sec.from, it, sec.fromOccurrence).orWhole(all)) }
                if (!tempoMode) Stepper("goal", state.goal, 1..20, onChange = onGoal)
            }
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.Center) {
            FilterChip(selected = !tempoMode, onClick = { onMode(PracticeMode.WAIT) }, label = { Text("Wait mode") }, modifier = Modifier.testTag("mode-wait"))
            FilterChip(
                selected = tempoMode,
                onClick = { onMode(PracticeMode.TEMPO) },
                label = { Text("Tempo mode") },
                modifier = Modifier.testTag("mode-tempo"),
            )
        }
        if (tempoMode) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.Center) {
                Stepper("speed %", state.tempoPercent, 50..120, step = 5, onChange = onTempoPercent)
                FilterChip(
                    selected = state.metronome,
                    onClick = { onMetronome(!state.metronome) },
                    label = { Text("Metronome") },
                    modifier = Modifier.testTag("metronome"),
                )
                Button(
                    onClick = onStartTempo,
                    enabled = tempoView != null && !tempoView.started && !state.demoPlaying,
                    modifier = Modifier.testTag("tempoStart"),
                ) { Text("Start") }
            }
        }
        val paused = if (tempoMode) tempoView?.paused == true else view?.paused == true
        val canPause =
            !state.demoPlaying &&
                if (tempoMode) tempoView != null && tempoView.started && !tempoView.finished else view != null && !view.finished
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Button(onClick = onDemo, modifier = Modifier.testTag("demo")) { Text(if (state.demoPlaying) "Stop demo" else "Play demo") }
            Stepper("tempo %", (state.demoTempo * 100).toInt(), 25..200, step = 25) { onTempo(it / 100.0) }
            OutlinedButton(onClick = onPause, enabled = canPause) {
                Text(if (paused) "Resume" else "Pause")
            }
            OutlinedButton(onClick = onRestart, modifier = Modifier.testTag("restart")) { Text("Restart") }
            OutlinedButton(
                onClick = onReport,
                enabled = if (tempoMode) tempoView != null else view != null,
                modifier = Modifier.testTag("reportButton"),
            ) { Text("Report") }
        }
    }
}

private fun Section.orWhole(all: IntRange): Section? = if (from == all.first && to == all.last && fromOccurrence == 1) null else this

@Composable
private fun Stepper(label: String, value: Int, range: IntRange, step: Int = 1, onChange: (Int) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = MaterialTheme.typography.labelMedium)
        TextButton(onClick = { onChange((value - step).coerceIn(range)) }, enabled = value - step >= range.first) { Text("−") }
        Text("$value", Modifier.testTag("stepper-$label"))
        TextButton(onClick = { onChange((value + step).coerceIn(range)) }, enabled = value + step <= range.last) { Text("+") }
    }
}

@Composable
fun PracticeStatus(view: PracticeView?, demoPlaying: Boolean, modifier: Modifier = Modifier, demoOnPiano: Boolean = false) {
    Row(modifier.testTag("status"), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
        if (view == null) {
            Text("Loading…")
            return@Row
        }
        val e = view.current
        Text("Pass ${view.passNumber}")
        Text("Clean streak ${view.streak}/${view.goal}")
        Text("Note ${view.cursor + 1}/${view.totalEvents} · m.${e.measure} b.${beatText(e.beat)}")
        val (text, color) =
            when {
                demoPlaying -> (if (demoOnPiano) "Demo playing on the piano" else "Demo playing") to Color(0xFFE07A10)
                view.goalReached -> "Goal reached!" to Color(0xFF2E7D32)
                view.finished -> "Finished" to Color.Gray
                view.paused -> "Paused" to Color.Gray
                view.lastResult == NoteResult.WRONG -> "Wrong note ${view.lastPlayed?.let(::noteName) ?: ""}" to Color(0xFFC62828)
                view.lastResult == NoteResult.PASS_COMPLETED -> "Pass complete" to Color(0xFF2E7D32)
                else -> "Play ${e.pitches.joinToString(" ") { noteName(it) }}" to Color(0xFF1E63D6)
            }
        Text(text, color = color, style = MaterialTheme.typography.titleMedium, modifier = Modifier.testTag("feedback"))
    }
}

/** Wait-mode status in kid mode: an orange "Try again", a green "Yes!" flash; never "wrong" (docs/ux.md). */
@Composable
fun KidStatus(view: PracticeView?, demoPlaying: Boolean, modifier: Modifier = Modifier) {
    val e = view?.current
    val (text, color) =
        when {
            view == null || e == null -> "Loading…" to Color.Gray
            demoPlaying -> "Listen…" to KidStyle.Hint
            view.goalReached -> "You did it!" to KidStyle.Good
            view.lastResult == NoteResult.WRONG -> "Try again" to KidStyle.Hint
            view.lastResult == NoteResult.MATCH || view.lastResult == NoteResult.PASS_COMPLETED -> "Yes!" to KidStyle.Good
            else -> "Play ${e.pitches.joinToString(" ") { noteName(it) }}" to Color(0xFF1E63D6)
        }
    val flash = color == KidStyle.Good
    Row(
        modifier
            .background(if (flash) KidStyle.Good.copy(alpha = 0.15f) else Color.Transparent, RoundedCornerShape(8.dp))
            .padding(8.dp)
            .testTag("status"),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(text, color = color, style = MaterialTheme.typography.headlineSmall, modifier = Modifier.testTag("feedback"))
    }
}

@Composable
fun TempoStatus(view: TempoView?, demoPlaying: Boolean, modifier: Modifier = Modifier, demoOnPiano: Boolean = false) {
    Row(modifier.testTag("status"), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
        if (view == null) {
            Text("Loading…")
            return@Row
        }
        Text("${"%.0f".format(view.bpm)} BPM (${view.tempoPercent}%)")
        val e = view.nextEvent
        if (e != null) Text("Note ${view.next!! + 1}/${view.totalEvents} · m.${e.measure} b.${beatText(e.beat)}")
        val (text, color) =
            when {
                demoPlaying -> (if (demoOnPiano) "Demo playing on the piano" else "Demo playing") to Color(0xFFE07A10)
                view.finished -> "Finished" to Color.Gray
                !view.started -> "Press Start: ${view.countInBeats} count-in clicks, then play along" to Color(0xFF1E63D6)
                view.paused -> "Paused" to Color.Gray
                view.countingIn -> "Count-in ${(view.songMs / view.beatMs).toInt() + 1}/${view.countInBeats}" to Color(0xFF1E63D6)
                view.lastResult == TempoResult.WRONG -> "Wrong note ${view.lastPlayed?.let(::noteName) ?: ""}" to Color(0xFFC62828)
                view.lastResult == TempoResult.ON_TIME -> "On time" to Color(0xFF2E7D32)
                view.lastResult == TempoResult.EARLY -> "Early" to Color(0xFFE07A10)
                view.lastResult == TempoResult.LATE -> "Late" to Color(0xFFE07A10)
                view.lastGrade?.grade == TempoGrade.MISSED -> "Missed" to Color(0xFFC62828)
                e != null -> "Play ${e.pitches.joinToString(" ") { noteName(it) }}" to Color(0xFF1E63D6)
                else -> "" to Color.Unspecified
            }
        Text(text, color = color, style = MaterialTheme.typography.titleMedium, modifier = Modifier.testTag("feedback"))
    }
}

@Composable
fun TempoReportDialog(report: TempoReport, onRestart: () -> Unit, onDismiss: () -> Unit, bestBefore: Int? = null) {
    AlertDialog(
        onDismissRequest = onDismiss,
        modifier = Modifier.testTag("tempoReport"),
        title = { Text(if (report.finished) "Tempo run finished" else "Tempo report") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                val stars = Stars.of(report)
                StarsRow(stars, size = 32, animate = !reduceMotion())
                if (bestBefore != null && stars > bestBefore) Text("New best for this piece!", color = KidStyle.Good, modifier = Modifier.testTag("newBest"))
                val t = report.timing
                Text(
                    "On time ${t.onTime} · early ${t.early} · late ${t.late} · missed ${t.missed}",
                    modifier = Modifier.testTag("timingCounts"),
                )
                Text(
                    "Mean offset ${"%+.0f".format(t.meanOffsetMs)} ms · mean |offset| ${"%.0f".format(t.meanAbsOffsetMs)} ms",
                    modifier = Modifier.testTag("timingMeans"),
                )
                Text("Accuracy ${"%.0f".format(report.accuracy * 100)}% (${report.firstTryEvents}/${report.completedEvents} without a wrong note)")
                Text("Wrong notes ${report.wrongNoteCount} · played ${report.completedEvents}/${report.totalEvents} notes")
                if (report.grades.isNotEmpty()) {
                    HorizontalDivider()
                    Text("Notes", style = MaterialTheme.typography.titleSmall)
                    report.grades.take(100).forEach { g ->
                        val label =
                            when (g.grade) {
                                TempoGrade.ON_TIME -> "on time"
                                TempoGrade.EARLY -> "early"
                                TempoGrade.LATE -> "late"
                                TempoGrade.MISSED -> "missed"
                            }
                        Text(
                            "m.${g.measure} b.${beatText(g.beat)}: $label" + (g.offsetMs?.let { " (${"%+.0f".format(it)} ms)" } ?: ""),
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                }
                if (report.measureErrors.isNotEmpty()) {
                    HorizontalDivider()
                    Text("Wrong notes by measure", style = MaterialTheme.typography.titleSmall)
                    report.measureErrors.forEach { Text("Measure ${it.measure}: ${it.errors}") }
                }
            }
        },
        confirmButton = { TextButton(onClick = onRestart) { Text("Play again") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Close") } },
    )
}

@Composable
fun InputSourcePanel(
    sources: List<MidiSource>,
    state: ConnectionState,
    scanning: Boolean,
    scanError: String?,
    midiAvailable: Boolean,
    onConnect: (MidiSource) -> Unit,
    onDisconnect: () -> Unit,
    onScan: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Card(modifier, colors = CardDefaults.cardColors()) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text("Input", style = MaterialTheme.typography.titleSmall)
            val status =
                when (state) {
                    ConnectionState.None -> "On-screen keyboard only. Pick a MIDI device to use your piano."
                    is ConnectionState.Connecting -> "Connecting to ${state.name}…"
                    is ConnectionState.Connected -> "Connected: ${state.name}"
                    is ConnectionState.Lost -> "${state.name} was disconnected. Pick it again to reconnect."
                    is ConnectionState.Failed -> "Could not connect to ${state.name}: ${state.reason}"
                }
            Text(
                status,
                color = if (state is ConnectionState.Lost || state is ConnectionState.Failed) Color(0xFFC62828) else Color.Unspecified,
                modifier = Modifier.testTag("inputStatus"),
            )
            if (!midiAvailable) {
                Text("This device has no MIDI support.")
                return@Column
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(onClick = onScan, enabled = !scanning) { Text(if (scanning) "Scanning…" else "Find Bluetooth MIDI") }
                if (state is ConnectionState.Connected || state is ConnectionState.Connecting) {
                    OutlinedButton(onClick = onDisconnect) { Text("Disconnect") }
                }
            }
            scanError?.let { Text(it, color = Color(0xFFC62828), modifier = Modifier.testTag("scanError")) }
            if (sources.isEmpty()) Text("No MIDI devices found. Connect USB or tap Find Bluetooth MIDI.", style = MaterialTheme.typography.bodySmall)
            LazyColumn(Modifier.heightIn(max = 180.dp).testTag("device-list")) {
                items(sources, key = { it.key }) { s ->
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            when (s.kind) {
                                SourceKind.USB -> "USB"
                                SourceKind.BLUETOOTH -> "BT"
                                SourceKind.OTHER -> "MIDI"
                            },
                            style = MaterialTheme.typography.labelSmall,
                            modifier = Modifier.width(40.dp),
                        )
                        Text(s.name, Modifier.weight(1f))
                        TextButton(onClick = { onConnect(s) }, modifier = Modifier.testTag("use-${s.key}")) { Text("Use") }
                    }
                }
            }
        }
    }
}

@Composable
fun ReportDialog(report: PracticeReport, onRestart: () -> Unit, onDismiss: () -> Unit, bestBefore: Int? = null) {
    AlertDialog(
        onDismissRequest = onDismiss,
        modifier = Modifier.testTag("report"),
        title = {
            Text(
                if (report.goalReached) {
                    "Goal reached"
                } else if (report.finished) {
                    "Practice finished"
                } else {
                    "Practice report"
                },
            )
        },
        text = {
            Column {
                val stars = Stars.of(report)
                StarsRow(stars, size = 32, animate = !reduceMotion())
                if (bestBefore != null && stars > bestBefore) Text("New best for this piece!", color = KidStyle.Good, modifier = Modifier.testTag("newBest"))
                ReportBody(report)
            }
        },
        confirmButton = { TextButton(onClick = onRestart) { Text("Practise again") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Close") } },
    )
}

@Composable
fun ReportBody(report: PracticeReport) {
    Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text("Accuracy ${"%.0f".format(report.accuracy * 100)}% (${report.firstTryEvents}/${report.completedEvents} first try)")
        Text("Wrong notes ${report.wrongNoteCount} · passes ${report.passes.size} · clean streak ${report.streak}")
        Text("Practice time ${report.elapsedMs / 60000}:${"%02d".format(report.elapsedMs / 1000 % 60)}")
        if (report.measureErrors.isNotEmpty()) {
            HorizontalDivider()
            Text("Mistakes by measure", style = MaterialTheme.typography.titleSmall)
            report.measureErrors.forEach { Text("Measure ${it.measure}: ${it.errors}") }
            HorizontalDivider()
            Text("Wrong notes", style = MaterialTheme.typography.titleSmall)
            report.wrongNotes.take(50).forEach { w ->
                Text(
                    "Pass ${w.pass}, m.${w.measure} b.${beatText(
                        w.beat,
                    )}: played ${noteName(w.played)}, expected ${w.expected.joinToString(" ") { noteName(it) }}",
                    style = MaterialTheme.typography.bodySmall,
                )
            }
        }
        Spacer(Modifier.width(1.dp))
    }
}
