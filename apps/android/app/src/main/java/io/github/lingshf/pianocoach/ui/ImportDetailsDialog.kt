package io.github.lingshf.pianocoach.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilterChip
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import io.github.lingshf.pianocoach.score.ScoreInfo
import pianocoach.score.Bilingual
import pianocoach.score.ImportDetails
import pianocoach.score.LibraryCatalog

/**
 * The library details of an imported piece (docs/ux.md): both titles, composer, level and tags,
 * prefilled from the file. The level is an ordinary library filter; "未分级 Unrated" by default.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ImportDetailsDialog(
    info: ScoreInfo,
    catalog: LibraryCatalog?,
    error: String?,
    onSave: (ScoreInfo, ImportDetails) -> Unit,
    onClose: () -> Unit,
) {
    val start = info.details ?: ImportDetails(ImportDetails.split(info.title))
    var titleZh by rememberSaveable(info.asset) { mutableStateOf(start.title.zh) }
    var titleEn by rememberSaveable(info.asset) { mutableStateOf(start.title.en) }
    var composerZh by rememberSaveable(info.asset) { mutableStateOf(start.composer.zh) }
    var composerEn by rememberSaveable(info.asset) { mutableStateOf(start.composer.en) }
    var level by rememberSaveable(info.asset) { mutableStateOf(start.level) }
    var tags by rememberSaveable(info.asset) { mutableStateOf(start.tags.joinToString(", ")) }
    val titled = titleZh.isNotBlank() || titleEn.isNotBlank()
    AlertDialog(
        onDismissRequest = onClose,
        title = { Text("Piece details") },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()).testTag("importDetails"),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                OutlinedTextField(
                    titleZh,
                    { titleZh = it },
                    label = { Text("中文标题 · Chinese title") },
                    singleLine = true,
                    modifier = Modifier.testTag("detailsTitleZh"),
                )
                OutlinedTextField(
                    titleEn,
                    { titleEn = it },
                    label = { Text("English title") },
                    singleLine = true,
                    modifier = Modifier.testTag("detailsTitleEn"),
                )
                OutlinedTextField(
                    composerEn,
                    { composerEn = it },
                    label = { Text("Composer") },
                    singleLine = true,
                    modifier = Modifier.testTag("detailsComposerEn"),
                )
                OutlinedTextField(
                    composerZh,
                    { composerZh = it },
                    label = { Text("作曲 · Composer (Chinese)") },
                    singleLine = true,
                    modifier = Modifier.testTag("detailsComposerZh"),
                )
                Text("Level")
                FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    (listOf<Int?>(null) + ImportDetails.LEVELS).forEach { l ->
                        FilterChip(
                            selected = level == l,
                            onClick = { level = l },
                            label = { Text(l?.let { catalog?.level(it)?.name?.let { n -> "$l ${n.zh}" } ?: "$l" } ?: UNRATED) },
                            modifier = Modifier.testTag("detailsLevel-${l ?: "unrated"}"),
                        )
                    }
                }
                OutlinedTextField(
                    tags,
                    { tags = it },
                    label = { Text("Tags, separated by commas") },
                    placeholder = { Text("folk, hands-together") },
                    modifier = Modifier.testTag("detailsTags"),
                )
                if (!titled) Text("Give the piece a title in either language.", color = Color(0xFFC62828))
                error?.let { Text(it, color = Color(0xFFC62828), modifier = Modifier.testTag("detailsError")) }
            }
        },
        confirmButton = {
            TextButton(
                onClick = {
                    onSave(
                        info,
                        ImportDetails(
                            Bilingual(titleZh.trim(), titleEn.trim()),
                            Bilingual(composerZh.trim(), composerEn.trim()),
                            level,
                            ImportDetails.parseTags(tags),
                        ),
                    )
                },
                enabled = titled,
                modifier = Modifier.testTag("saveDetails"),
            ) { Text("Save") }
        },
        dismissButton = { TextButton(onClick = onClose, modifier = Modifier.testTag("closeDetails")) { Text("Not now") } },
    )
}
