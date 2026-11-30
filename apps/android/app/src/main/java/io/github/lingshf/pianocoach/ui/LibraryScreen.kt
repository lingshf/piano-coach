package io.github.lingshf.pianocoach.ui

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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import io.github.lingshf.pianocoach.score.LibraryAssets
import io.github.lingshf.pianocoach.score.PrivateFolderState
import io.github.lingshf.pianocoach.score.ScoreInfo
import pianocoach.practice.HistoryEntry
import pianocoach.score.LibraryCatalog
import pianocoach.score.LibraryFilter
import pianocoach.score.LibraryPiece
import pianocoach.score.LibrarySort
import pianocoach.score.PieceLength

/** "未分级 Unrated": imported scores and bundled ones outside the catalog (docs/ux.md "Library"). */
const val UNRATED = "${LibraryCatalog.UNRATED_ZH} ${LibraryCatalog.UNRATED_EN}"

/** Both titles (docs/ux.md): the app's language large, the other one smaller underneath. */
@Composable
fun BothTitles(
    info: ScoreInfo,
    big: TextStyle,
    small: TextStyle,
    chinese: Boolean = LibraryAssets.chinese,
) {
    val title = info.piece?.title
    Text(title?.shown(chinese)?.ifBlank { null } ?: info.title, style = big)
    title?.second(chinese)?.let { Text(it, style = small, color = MaterialTheme.colorScheme.onSurfaceVariant) }
}

private fun levelName(
    catalog: LibraryCatalog?,
    level: Int?,
) = catalog?.level(level)?.let { "${it.name.zh} ${it.name.en}" } ?: if (level == null) UNRATED else "Level $level"

private fun lengthText(piece: LibraryPiece?) = piece?.length?.label?.inLanguage(LibraryAssets.chinese)

@Composable
private fun LevelBadge(level: Int?) {
    Box(
        Modifier
            .size(36.dp)
            .background(MaterialTheme.colorScheme.secondaryContainer, CircleShape),
        contentAlignment = Alignment.Center,
    ) { Text(level?.toString() ?: "–", style = MaterialTheme.typography.titleMedium) }
}

/**
 * The adult library (docs/ux.md "Library"): search, a level picker, tag and length chips, a sort,
 * and rows with the level badge, both titles, key, metre and length. A row opens its piece; ⓘ
 * shows its details and attribution.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LibraryScreen(
    scores: List<ScoreInfo>,
    catalog: LibraryCatalog?,
    filter: LibraryFilter,
    history: List<HistoryEntry>,
    selected: ScoreInfo?,
    onFilter: (LibraryFilter) -> Unit,
    onOpen: (ScoreInfo) -> Unit,
    onClose: () -> Unit,
    privateFolder: PrivateFolderState? = null,
    onPickPrivateFolder: (() -> Unit)? = null,
    onRemovePrivateFolder: () -> Unit = {},
    /** Shown as the Library screen (docs/ux.md) rather than over the practice screen. */
    asScreen: Boolean = false,
    onImport: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    val chinese = LibraryAssets.chinese
    var detail by remember { mutableStateOf<ScoreInfo?>(null) }
    val lastPractised = remember(history) { history.groupBy { it.scoreId }.mapValues { (_, e) -> e.maxOf { it.finishedAtMs } } }
    val shown =
        remember(scores, catalog, filter, lastPractised) {
            (catalog ?: LibraryCatalog(emptyList(), emptyList(), emptyList()))
                .select(scores, filter, { it.piece }, { it.piece?.title?.inLanguage(chinese) ?: it.title }) { lastPractised[AppCore.historyId(it)] }
        }
    val body = @Composable {
        Surface(modifier.fillMaxSize().testTag("library")) {
            LazyColumn(Modifier.fillMaxSize().padding(16.dp).testTag("libraryList"), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                item {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        if (asScreen) {
                            Spacer(Modifier.weight(1f))
                        } else {
                            Text("曲库 Library", style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f))
                        }
                        if (filter.active) TextButton(onClick = { onFilter(LibraryFilter(sort = filter.sort)) }) { Text("Clear filters") }
                        onImport?.let { TextButton(onClick = it, modifier = Modifier.testTag("libraryImport")) { Text("Import") } }
                        if (!asScreen) TextButton(onClick = onClose, modifier = Modifier.testTag("libraryClose")) { Text("Close") }
                    }
                }
                if (onPickPrivateFolder != null) {
                    item { PrivateFolderRow(privateFolder, onPickPrivateFolder, onRemovePrivateFolder) }
                }
                item {
                    OutlinedTextField(
                        value = filter.query,
                        onValueChange = { onFilter(filter.copy(query = it)) },
                        label = { Text("Search: title, composer or pinyin") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth().testTag("librarySearch"),
                    )
                }
                item {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        FilterChip(
                            selected = filter.level == null && !filter.unrated,
                            onClick = { onFilter(filter.copy(level = null, unrated = false)) },
                            label = { Text("All levels") },
                        )
                        catalog?.levels?.forEach { l ->
                            FilterChip(
                                selected = filter.level == l.level,
                                onClick = { onFilter(filter.copy(level = l.level.takeIf { it != filter.level }, unrated = false)) },
                                label = { Text("${l.level} ${l.name.inLanguage(chinese)}") },
                                modifier = Modifier.testTag("level-${l.level}"),
                            )
                        }
                        if (scores.any { it.piece?.level == null }) {
                            FilterChip(
                                selected = filter.unrated,
                                onClick = { onFilter(filter.copy(level = null, unrated = !filter.unrated)) },
                                label = { Text(UNRATED) },
                                modifier = Modifier.testTag("level-unrated"),
                            )
                        }
                    }
                }
                catalog?.facets?.forEach { facet ->
                    item {
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.Center) {
                            Text(
                                facet.label.inLanguage(chinese),
                                style = MaterialTheme.typography.labelLarge,
                                modifier = Modifier.align(Alignment.CenterVertically),
                            )
                            facet.values.forEach { (tag, label) ->
                                FilterChip(
                                    selected = tag in filter.tags,
                                    onClick = { onFilter(filter.copy(tags = if (tag in filter.tags) filter.tags - tag else filter.tags + tag)) },
                                    label = { Text(label.inLanguage(chinese)) },
                                    modifier = Modifier.testTag("tag-$tag"),
                                )
                            }
                        }
                    }
                }
                item {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.Center) {
                        Text(
                            if (chinese) "长度" else "Length",
                            style = MaterialTheme.typography.labelLarge,
                            modifier = Modifier.align(Alignment.CenterVertically),
                        )
                        PieceLength.entries.forEach { len ->
                            FilterChip(
                                selected = len in filter.lengths,
                                onClick = { onFilter(filter.copy(lengths = if (len in filter.lengths) filter.lengths - len else filter.lengths + len)) },
                                label = { Text(len.label.inLanguage(chinese)) },
                                modifier = Modifier.testTag("length-${len.name.lowercase()}"),
                            )
                        }
                        Text("Sort", style = MaterialTheme.typography.labelLarge, modifier = Modifier.align(Alignment.CenterVertically).padding(start = 12.dp))
                        val sorts = listOf(LibrarySort.LEVEL to "Level", LibrarySort.TITLE to "Title", LibrarySort.RECENT to "Recently practised")
                        sorts.forEach { (sort, label) ->
                            FilterChip(
                                selected = filter.sort == sort,
                                onClick = { onFilter(filter.copy(sort = sort)) },
                                label = { Text(label) },
                                modifier = Modifier.testTag("sort-${sort.name.lowercase()}"),
                            )
                        }
                    }
                }
                item {
                    Text("${shown.size} of ${scores.size} pieces", style = MaterialTheme.typography.bodySmall, modifier = Modifier.testTag("libraryCount"))
                    HorizontalDivider()
                }
                if (shown.isEmpty()) {
                    item { Text("No piece matches. Try fewer filters or another search.", modifier = Modifier.padding(vertical = 16.dp)) }
                }
                items(shown, key = { it.asset + it.imported }) { s ->
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .heightIn(min = 56.dp)
                            .clickable {
                                onOpen(s)
                                onClose()
                            }.background(if (s == selected) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surface)
                            .padding(vertical = 6.dp)
                            .testTag("library-${s.asset}"),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        LevelBadge(s.piece?.level)
                        Column(Modifier.weight(1f)) {
                            BothTitles(s, MaterialTheme.typography.titleMedium, MaterialTheme.typography.bodySmall, chinese)
                            val p = s.piece
                            val facts =
                                listOfNotNull(
                                    p?.composer?.shown(chinese)?.ifBlank {
                                        null
                                    },
                                    p?.key,
                                    p?.metre,
                                    lengthText(p),
                                    "imported".takeIf { s.imported },
                                    "private".takeIf { s.isPrivate },
                                    "saved details unreadable".takeIf { s.detailsUnreadable },
                                )
                            if (facts.isNotEmpty()) Text(facts.joinToString(" · "), style = MaterialTheme.typography.bodySmall)
                        }
                        TextButton(onClick = { detail = s }, modifier = Modifier.testTag("libraryInfo-${s.asset}")) { Text("ⓘ") }
                    }
                }
            }
        }
    }
    if (asScreen) {
        body()
    } else {
        Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false)) { body() }
    }
    detail?.let { s -> PieceDetail(s, catalog, onClose = { detail = null }) }
}

/** A piece's details: both titles, composer, level, tags and its attribution line (docs/ux.md). */
@Composable
fun PieceDetail(
    info: ScoreInfo,
    catalog: LibraryCatalog?,
    onClose: () -> Unit,
) {
    val chinese = LibraryAssets.chinese
    val p = info.piece
    AlertDialog(
        onDismissRequest = onClose,
        title = { Column { BothTitles(info, MaterialTheme.typography.titleLarge, MaterialTheme.typography.titleSmall, chinese) } },
        text = { PieceFacts(info, catalog, Modifier.testTag("pieceDetail")) },
        confirmButton = { TextButton(onClick = onClose) { Text("Close") } },
    )
}

/** A piece's facts: composer, level, key, metre, length, tags, attribution and where it comes from. */
@Composable
fun PieceFacts(
    info: ScoreInfo,
    catalog: LibraryCatalog?,
    modifier: Modifier = Modifier,
) {
    val chinese = LibraryAssets.chinese
    val p = info.piece
    Column(modifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        p?.composer?.takeIf { it.shown(chinese).isNotBlank() }?.let { c ->
            Text(listOfNotNull(c.shown(chinese), c.second(chinese)).joinToString(" · "))
        }
        Text(levelName(catalog, p?.level))
        if (p != null) {
            listOfNotNull(p.key, p.metre, lengthText(p)).takeIf { it.isNotEmpty() }?.let { Text(it.joinToString(" · ")) }
            // A tag outside the vocabulary (an imported piece's own) shows as typed.
            val tags =
                p.tags.map { t ->
                    catalog
                        ?.facetOf(t)
                        ?.values
                        ?.get(t)
                        ?.inLanguage(chinese) ?: t
                }
            if (tags.isNotEmpty()) Text(tags.joinToString(" · "), style = MaterialTheme.typography.bodySmall)
        }
        (p?.attribution ?: info.attribution)?.let {
            Text(it, style = MaterialTheme.typography.bodySmall, modifier = Modifier.testTag("pieceAttribution"))
        }
        if (info.imported) Text("Imported by you", style = MaterialTheme.typography.bodySmall)
        if (info.isPrivate) Text("Private: read from your scores folder", style = MaterialTheme.typography.bodySmall)
    }
}

/**
 * The private scores folder (docs/ux.md): a lingshf/scores checkout whose private pieces join the
 * library, read in place; says how many it added or why it added none.
 */
@Composable
private fun PrivateFolderRow(
    folder: PrivateFolderState?,
    onPick: () -> Unit,
    onRemove: () -> Unit,
) {
    Column(Modifier.fillMaxWidth().testTag("privateFolder")) {
        if (folder == null) {
            TextButton(onClick = onPick, modifier = Modifier.testTag("addPrivateFolder")) { Text("Add private scores folder…") }
            return@Column
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                "Private scores: ${folder.name} · ${folder.pieces} ${if (folder.pieces == 1) "piece" else "pieces"}",
                style = MaterialTheme.typography.bodyMedium,
                modifier = Modifier.weight(1f).testTag("privateFolderSummary"),
            )
            TextButton(onClick = onPick, modifier = Modifier.testTag("changePrivateFolder")) { Text("Change") }
            TextButton(onClick = onRemove, modifier = Modifier.testTag("removePrivateFolder")) { Text("Remove") }
        }
        folder.error?.let {
            Text(
                "No private pieces were added: $it.",
                color = MaterialTheme.colorScheme.error,
                style = MaterialTheme.typography.bodySmall,
                modifier = Modifier.testTag("privateFolderError"),
            )
        }
    }
}
