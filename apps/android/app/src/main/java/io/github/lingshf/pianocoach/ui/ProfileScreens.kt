package io.github.lingshf.pianocoach.ui

import android.provider.Settings
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import io.github.lingshf.pianocoach.score.ScoreInfo
import pianocoach.practice.HistoryEntry
import pianocoach.practice.PracticeDays
import pianocoach.practice.PracticeHistory
import pianocoach.practice.PracticeReport
import pianocoach.practice.Stars
import pianocoach.profile.Profile
import pianocoach.profile.ProfileMode
import pianocoach.profile.Profiles
import pianocoach.score.HandSelection
import pianocoach.score.LibraryCatalog
import java.time.LocalDate
import java.time.ZoneId

/** Kid-mode sizes and colours (docs/ux.md): 56 dp targets, orange hints, never red. */
object KidStyle {
    val Target = 56.dp
    val Hint = Color(0xFFE07A10)
    val Good = Color(0xFF2E7D32)
    val Star = Color(0xFFF9A825)
}

/** True when the system asks for no animations (Settings › Accessibility › Remove animations). */
@Composable
fun reduceMotion(): Boolean {
    val context = LocalContext.current
    return remember(context) {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }
}

fun pictureOf(profile: Profile) = Profiles.PICTURES[profile.picture] ?: "🙂"

/** [count] of three stars; with [animate] they pop in one after another. */
@Composable
fun StarsRow(
    count: Int,
    modifier: Modifier = Modifier,
    size: Int = 20,
    animate: Boolean = false,
) {
    Row(modifier.semantics { contentDescription = "$count of 3 stars" }.testTag("stars-$count")) {
        for (i in 0 until 3) {
            val filled = i < count
            val scale = remember { Animatable(if (animate && filled) 0f else 1f) }
            if (animate && filled) {
                LaunchedEffect(Unit) {
                    kotlinx.coroutines.delay(250L * i)
                    scale.animateTo(1f, tween(300))
                }
            }
            Text(
                if (filled) "★" else "☆",
                color = if (filled) KidStyle.Star else Color.Gray,
                fontSize = size.sp,
                modifier = Modifier.scale(scale.value),
            )
        }
    }
}

/** The top row: who is practising, Switch (no gate, D11) and the Parent area (behind the gate). */
@Composable
fun ProfileBar(
    profile: Profile,
    onSwitch: () -> Unit,
    onParent: () -> Unit,
    modifier: Modifier = Modifier,
    onHome: (() -> Unit)? = null,
) {
    val kid = profile.mode == ProfileMode.KID
    val target = if (kid) Modifier.heightIn(min = KidStyle.Target) else Modifier
    Row(modifier, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(pictureOf(profile), fontSize = if (kid) 32.sp else 22.sp)
        Text(
            profile.nickname,
            style = if (kid) MaterialTheme.typography.titleLarge else MaterialTheme.typography.titleMedium,
            modifier = Modifier.testTag("activeProfile"),
        )
        Spacer(Modifier.weight(1f))
        onHome?.let { OutlinedButton(onClick = it, modifier = target.testTag("kidHomeButton")) { Text("🏠 Home") } }
        OutlinedButton(onClick = onSwitch, modifier = target.testTag("switchProfile")) { Text("👥 Switch") }
        TextButton(onClick = onParent, modifier = target.testTag("openParentArea")) { Text("Parent area") }
    }
}

/** Big pictures with nicknames; shown at start with two or more profiles and after Switch (D11). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ProfilePicker(
    state: ProfilesState,
    onPick: (String) -> Unit,
    onParent: () -> Unit,
) {
    Column(
        Modifier.fillMaxSize().padding(24.dp).testTag("profilePicker"),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(24.dp),
    ) {
        Text("Who is playing?", style = MaterialTheme.typography.headlineMedium)
        when {
            state.loading -> CircularProgressIndicator()
            state.list == null -> Text(state.error ?: "The profiles could not be read. Restart the app to try again.")
            else ->
                FlowRow(horizontalArrangement = Arrangement.spacedBy(20.dp, Alignment.CenterHorizontally), verticalArrangement = Arrangement.spacedBy(20.dp)) {
                    state.list.profiles.forEach { p ->
                        Card(
                            Modifier
                                .width(160.dp)
                                .clickable { onPick(p.id) }
                                .testTag("pickProfile-${p.nickname}"),
                        ) {
                            Column(Modifier.fillMaxWidth().padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                                Text(pictureOf(p), fontSize = 64.sp)
                                Text(p.nickname, style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
                            }
                        }
                    }
                }
        }
        TextButton(onClick = onParent, modifier = Modifier.heightIn(min = KidStyle.Target).testTag("openParentArea")) { Text("Parent area") }
    }
}

/** The parent gate (D11): the sum of two two-digit numbers; a wrong answer gets a new question. */
@Composable
fun ParentGateDialog(
    state: ProfilesState,
    onAnswer: (String) -> Unit,
    onCancel: () -> Unit,
) {
    val gate = state.gate ?: return
    var answer by remember(gate) { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onCancel,
        modifier = Modifier.testTag("parentGate"),
        title = { Text("For grown-ups") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("What is ${gate.a} + ${gate.b}?", modifier = Modifier.testTag("gateQuestion"))
                OutlinedTextField(
                    answer,
                    { answer = it.filter(Char::isDigit).take(3) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    modifier = Modifier.testTag("gateAnswer"),
                )
                if (state.gateFailed) Text("Not quite. Here is a new question.", color = KidStyle.Hint)
            }
        },
        confirmButton = { TextButton(onClick = { onAnswer(answer) }, modifier = Modifier.testTag("gateOk")) { Text("OK") } },
        dismissButton = { TextButton(onClick = onCancel) { Text("Cancel") } },
    )
}

/** Adding, editing and deleting profiles, import and MIDI device setup (D11); opened through the gate. */
@Composable
fun ParentArea(
    state: ProfilesState,
    onAdd: (String, String, ProfileMode) -> Boolean,
    onUpdate: (String, String, String, ProfileMode) -> Boolean,
    onDelete: (String) -> Boolean,
    onDismissError: () -> Unit,
    onClose: () -> Unit,
    extras: @Composable () -> Unit,
) {
    val list = state.list ?: return
    var editing by remember { mutableStateOf<Profile?>(null) }
    var adding by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf<Profile?>(null) }
    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.fillMaxSize().testTag("parentArea")) {
            Column(Modifier.padding(16.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Parent area", style = MaterialTheme.typography.headlineSmall, modifier = Modifier.weight(1f))
                    TextButton(onClick = onClose, modifier = Modifier.testTag("closeParentArea")) { Text("Close") }
                }
                Text("Profiles (${list.profiles.size} of ${Profiles.MAX})", style = MaterialTheme.typography.titleMedium)
                Text(
                    "Profiles stay on this device. Use a nickname and a picture, never a real name or photo.",
                    style = MaterialTheme.typography.bodySmall,
                )
                list.profiles.forEach { p ->
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(pictureOf(p), fontSize = 28.sp)
                        Column(Modifier.weight(1f)) {
                            Text(p.nickname)
                            Text(if (p.mode == ProfileMode.KID) "Kid mode" else "Adult mode", style = MaterialTheme.typography.bodySmall)
                        }
                        TextButton(onClick = { editing = p }, modifier = Modifier.testTag("editProfile-${p.nickname}")) { Text("Edit") }
                        TextButton(
                            onClick = { deleting = p },
                            enabled = list.profiles.size > 1,
                            modifier = Modifier.testTag("deleteProfile-${p.nickname}"),
                        ) { Text("Delete") }
                    }
                }
                if (list.profiles.size < Profiles.MAX) {
                    Button(onClick = { adding = true }, modifier = Modifier.testTag("addProfile")) { Text("Add a profile") }
                }
                state.error?.let {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(it, color = KidStyle.Hint, modifier = Modifier.weight(1f).testTag("profileError"))
                        TextButton(onClick = onDismissError) { Text("OK") }
                    }
                }
                HorizontalDivider()
                extras()
            }
        }
    }
    if (adding) {
        ProfileEditor(null, onSave = { n, pic, m -> onAdd(n, pic, m).also { if (it) adding = false } }, onCancel = { adding = false })
    }
    editing?.let { p ->
        ProfileEditor(p, onSave = { n, pic, m -> onUpdate(p.id, n, pic, m).also { if (it) editing = null } }, onCancel = { editing = null })
    }
    deleting?.let { p ->
        AlertDialog(
            onDismissRequest = { deleting = null },
            modifier = Modifier.testTag("confirmDeleteProfile"),
            title = { Text("Delete ${p.nickname}?") },
            text = { Text("This deletes ${p.nickname}'s profile and all of their practice history and stars on this device. It cannot be undone.") },
            confirmButton = {
                TextButton(onClick = {
                    onDelete(p.id)
                    deleting = null
                }, modifier = Modifier.testTag("confirmDelete")) { Text("Delete") }
            },
            dismissButton = { TextButton(onClick = { deleting = null }) { Text("Keep") } },
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ProfileEditor(
    profile: Profile?,
    onSave: (String, String, ProfileMode) -> Boolean,
    onCancel: () -> Unit,
) {
    var nickname by remember { mutableStateOf(profile?.nickname ?: "") }
    var picture by remember { mutableStateOf(profile?.picture ?: Profiles.PICTURES.keys.first()) }
    var mode by remember { mutableStateOf(profile?.mode ?: ProfileMode.KID) }
    AlertDialog(
        onDismissRequest = onCancel,
        modifier = Modifier.testTag("profileEditor"),
        title = { Text(if (profile == null) "New profile" else "Edit ${profile.nickname}") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(
                    nickname,
                    { nickname = it },
                    label = { Text("Nickname") },
                    singleLine = true,
                    modifier = Modifier.testTag("nickname"),
                )
                FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    Profiles.PICTURES.forEach { (key, emoji) ->
                        Box(
                            Modifier
                                .size(48.dp)
                                .background(if (key == picture) MaterialTheme.colorScheme.primaryContainer else Color.Transparent, RoundedCornerShape(8.dp))
                                .clickable { picture = key }
                                .semantics { contentDescription = key }
                                .testTag("picture-$key"),
                            contentAlignment = Alignment.Center,
                        ) { Text(emoji, fontSize = 28.sp) }
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(mode == ProfileMode.KID, { mode = ProfileMode.KID }, { Text("Kid mode") }, Modifier.testTag("modeKid"))
                    FilterChip(mode == ProfileMode.ADULT, { mode = ProfileMode.ADULT }, { Text("Adult mode") }, Modifier.testTag("modeAdult"))
                }
            }
        },
        confirmButton = { TextButton(onClick = { onSave(nickname, picture, mode) }, modifier = Modifier.testTag("saveProfile")) { Text("Save") } },
        dismissButton = { TextButton(onClick = onCancel) { Text("Cancel") } },
    )
}

/** Kid home (docs/ux.md): Continue, the shelf with best stars, this week's stickers and today's goal. */
@Composable
fun KidHome(
    profile: Profile,
    scores: List<ScoreInfo>,
    history: List<HistoryEntry>,
    current: ScoreInfo?,
    onOpen: (ScoreInfo) -> Unit,
    modifier: Modifier = Modifier,
    today: LocalDate = LocalDate.now(),
    zone: ZoneId = ZoneId.systemDefault(),
    catalog: LibraryCatalog? = null,
) {
    val last = history.firstOrNull()?.let { e -> scores.firstOrNull { AppCore.historyId(it) == e.scoreId } } ?: current ?: scores.firstOrNull()
    val scroll = rememberScrollState()
    // Opens at the highest level with a starred piece; the first level is already in view (docs/ux.md).
    val start = remember(profile.id, catalog != null) { kidStartLevel(scores, catalog, history)?.takeIf { it != catalog?.levels?.firstOrNull()?.level } }
    var startY by remember(profile.id) { mutableStateOf<Int?>(null) }
    var scrolled by remember(profile.id) { mutableStateOf(false) }
    LaunchedEffect(startY) {
        startY?.takeIf { !scrolled }?.let {
            scroll.scrollTo(it)
            scrolled = true
        }
    }
    Column(modifier.verticalScroll(scroll).testTag("kidHome"), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        last?.let { s ->
            Card(
                Modifier
                    .fillMaxWidth()
                    .heightIn(min = 96.dp)
                    .clickable { onOpen(s) }
                    .testTag("continue"),
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.primaryContainer),
            ) {
                Row(Modifier.padding(20.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("▶", fontSize = 40.sp)
                    Column(Modifier.padding(start = 16.dp)) {
                        Text("Continue", style = MaterialTheme.typography.headlineSmall)
                        Text(s.title, style = MaterialTheme.typography.titleMedium)
                    }
                }
            }
        }
        val week = PracticeDays.week(history, today, zone)
        val goalMs = Profiles.dailyGoalMinutes(profile.mode) * 60_000L
        val doneMs = PracticeDays.practisedMs(history, today, zone)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.testTag("weekStickers")) {
            Text("This week", style = MaterialTheme.typography.titleMedium)
            listOf("M", "T", "W", "T", "F", "S", "S").forEachIndexed { i, d ->
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(if (week[i]) "🌟" else "·", fontSize = 24.sp)
                    Text(d, style = MaterialTheme.typography.bodySmall)
                }
            }
        }
        Column(Modifier.testTag("dailyGoal")) {
            Text(
                "Today: ${doneMs / 60_000} of ${goalMs / 60_000} minutes" + if (doneMs >= goalMs) " — goal done!" else "",
                style = MaterialTheme.typography.titleMedium,
            )
            LinearProgressIndicator(
                progress = { (doneMs.toFloat() / goalMs).coerceIn(0f, 1f) },
                modifier = Modifier.fillMaxWidth().height(12.dp),
                color = KidStyle.Good,
            )
        }
        KidShelves(scores, catalog, history, onOpen) { level ->
            if (level != null && level == start) Modifier.onGloballyPositioned { startY = it.positionInParent().y.toInt() } else Modifier
        }
    }
}

/** Kid practice controls: at most three groups, hand icons and animal speeds (docs/ux.md). */
@Composable
fun KidPracticeControls(
    hands: HandSelection,
    demoTempo: Double,
    demoPlaying: Boolean,
    onHands: (HandSelection) -> Unit,
    onSpeed: (Double) -> Unit,
    onDemo: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf(HandSelection.LEFT to "🤚 Left", HandSelection.BOTH to "🙌 Both", HandSelection.RIGHT to "✋ Right").forEach { (h, label) ->
                FilterChip(hands == h, { onHands(h) }, { Text(label, fontSize = 18.sp) }, Modifier.sizeIn(minHeight = KidStyle.Target).testTag("kidHands-$h"))
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf(0.5 to "🐢 Slow", 0.75 to "🐇 Faster", 1.0 to "▶ Normal").forEach { (speed, label) ->
                FilterChip(
                    demoTempo == speed,
                    { onSpeed(speed) },
                    { Text(label, fontSize = 18.sp) },
                    Modifier.sizeIn(minHeight = KidStyle.Target).testTag("kidSpeed-$speed"),
                )
            }
        }
        Button(onClick = onDemo, modifier = Modifier.heightIn(min = KidStyle.Target).testTag("demo")) {
            Text(if (demoPlaying) "⏹ Stop" else "🔊 Listen", fontSize = 18.sp)
        }
    }
}

/** The finished practice in kid mode: its stars (animated unless reduce-motion is on) and whether they beat the best. */
@Composable
fun KidResultDialog(
    report: PracticeReport,
    bestBefore: Int?,
    onAgain: () -> Unit,
    onHome: () -> Unit,
) {
    val stars = Stars.of(report)
    val animate = !reduceMotion()
    AlertDialog(
        onDismissRequest = onHome,
        modifier = Modifier.testTag("report"),
        title = { Text("Well played!", style = MaterialTheme.typography.headlineMedium) },
        text = {
            Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.fillMaxWidth()) {
                StarsRow(stars, size = 56, animate = animate)
                if (bestBefore != null && stars > bestBefore) {
                    Text("New best!", color = KidStyle.Good, style = MaterialTheme.typography.titleLarge, modifier = Modifier.testTag("newBest"))
                }
            }
        },
        confirmButton = { Button(onClick = onAgain, modifier = Modifier.heightIn(min = KidStyle.Target)) { Text("🔁 Again") } },
        dismissButton = { OutlinedButton(onClick = onHome, modifier = Modifier.heightIn(min = KidStyle.Target).testTag("resultHome")) { Text("🏠 Home") } },
    )
}
