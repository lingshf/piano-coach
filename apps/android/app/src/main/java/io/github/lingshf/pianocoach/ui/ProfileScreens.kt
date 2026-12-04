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
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import pianocoach.profile.Profile
import pianocoach.profile.Profiles

/** Shared colours: orange hints, green success, gold stars. */
object Palette {
    val Hint = Color(0xFFE07A10)
    val Good = Color(0xFF2E7D32)
    val Star = Color(0xFFF9A825)
}

/** Overrides the system's reduce-motion setting (tests); null follows the system. */
val LocalReduceMotion = compositionLocalOf<Boolean?> { null }

/** True when the system asks for no animations (Settings › Accessibility › Remove animations). */
@Composable
fun reduceMotion(): Boolean {
    LocalReduceMotion.current?.let { return it }
    val context = LocalContext.current
    return remember(context) {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }
}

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
                color = if (filled) Palette.Star else Color.Gray,
                fontSize = size.sp,
                modifier = Modifier.scale(scale.value),
            )
        }
    }
}

/** Profiles with their initials; shown at start with two or more profiles and after Switch (D11). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ProfilePicker(
    state: ProfilesState,
    onPick: (String) -> Unit,
    onManage: () -> Unit,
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
                                Avatar(p, 72.dp)
                                Text(p.nickname, style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
                            }
                        }
                    }
                }
        }
        TextButton(onClick = onManage, modifier = Modifier.testTag("manageProfiles")) { Text("Manage profiles") }
    }
}

/** Adding, renaming and deleting profiles (D11); each keeps its own history and stars. */
@Composable
fun ProfilesDialog(
    state: ProfilesState,
    onAdd: (String, String) -> Boolean,
    onUpdate: (String, String, String) -> Boolean,
    onDelete: (String) -> Boolean,
    onDismissError: () -> Unit,
    onClose: () -> Unit,
) {
    val list = state.list ?: return
    var editing by remember { mutableStateOf<Profile?>(null) }
    var adding by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf<Profile?>(null) }
    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.fillMaxSize().testTag("profilesDialog")) {
            Column(Modifier.padding(16.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Profiles (${list.profiles.size} of ${Profiles.MAX})", style = MaterialTheme.typography.headlineSmall, modifier = Modifier.weight(1f))
                    TextButton(onClick = onClose, modifier = Modifier.testTag("closeProfiles")) { Text("Close") }
                }
                Text(
                    "Profiles stay on this device. Use a nickname, never a real name.",
                    style = MaterialTheme.typography.bodySmall,
                )
                list.profiles.forEach { p ->
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Avatar(p, 32.dp)
                        Text(p.nickname, Modifier.weight(1f))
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
                        Text(it, color = Palette.Hint, modifier = Modifier.weight(1f).testTag("profileError"))
                        TextButton(onClick = onDismissError) { Text("OK") }
                    }
                }
            }
        }
    }
    if (adding) {
        ProfileEditor(null, onSave = { n, pic -> onAdd(n, pic).also { if (it) adding = false } }, onCancel = { adding = false })
    }
    editing?.let { p ->
        ProfileEditor(p, onSave = { n, pic -> onUpdate(p.id, n, pic).also { if (it) editing = null } }, onCancel = { editing = null })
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
    onSave: (String, String) -> Boolean,
    onCancel: () -> Unit,
) {
    var nickname by remember { mutableStateOf(profile?.nickname ?: "") }
    var picture by remember { mutableStateOf(profile?.picture ?: Profiles.PICTURES.keys.first()) }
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
                    // The stored keys stay as they were; each now picks a colour for the initials.
                    Profiles.PICTURES.keys.forEachIndexed { i, key ->
                        Box(
                            Modifier
                                .size(48.dp)
                                .background(if (key == picture) MaterialTheme.colorScheme.primaryContainer else Color.Transparent, RoundedCornerShape(8.dp))
                                .clickable { picture = key }
                                .semantics { contentDescription = "Colour ${i + 1}" }
                                .testTag("picture-$key"),
                            contentAlignment = Alignment.Center,
                        ) { Avatar(nickname.ifBlank { "?" }, key, 36.dp) }
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = { onSave(nickname, picture) }, modifier = Modifier.testTag("saveProfile")) { Text("Save") } },
        dismissButton = { TextButton(onClick = onCancel) { Text("Cancel") } },
    )
}
