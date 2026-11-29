package io.github.lingshf.pianocoach.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.PointerId
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

fun isBlackKey(pitch: Int): Boolean = pitch.mod(12) in setOf(1, 3, 6, 8, 10)

/** Geometry of an on-screen keyboard spanning [range]; [keyAt] is the hit test. */
class KeyboardLayout(val range: IntRange, val size: Size, blackRatio: Float = 0.6f) {
    private val whites = range.filter { !isBlackKey(it) }
    val whiteWidth = size.width / whites.size.coerceAtLeast(1)
    val blackWidth = whiteWidth * blackRatio
    val blackHeight = size.height * 0.62f

    fun whiteIndex(pitch: Int): Int = whites.indexOf(pitch)

    /** Left edge of a key. Black keys sit centred on the boundary after the white key below them. */
    fun left(pitch: Int): Float =
        if (!isBlackKey(pitch)) {
            whiteIndex(pitch) * whiteWidth
        } else {
            (whiteIndex(pitch - 1) + 1) * whiteWidth - blackWidth / 2
        }

    fun keyAt(p: Offset): Int? {
        if (p.x < 0 || p.y < 0 || p.x >= size.width || p.y >= size.height) return null
        if (p.y < blackHeight) {
            range.firstOrNull { isBlackKey(it) && p.x >= left(it) && p.x < left(it) + blackWidth }?.let { return it }
        }
        return whites.getOrNull((p.x / whiteWidth).toInt())
    }
}

/**
 * Kid mode (docs/ux.md): every key is at least a 56 dp target. White keys are [WhiteWidth] wide,
 * black keys [BLACK_RATIO] of that (56 dp) and 62% of [Height] tall, leaving 68 dp of each white key
 * below them. Fewer keys fit, so the keyboard scrolls to the expected notes and has 56 dp buttons.
 */
object KidKeys {
    val WhiteWidth = 80.dp
    const val BLACK_RATIO = 0.7f
    val Height = 180.dp
    val Step = 56.dp
}

/**
 * On-screen keyboard input source. Every press goes through [onKey] to the same Practice path
 * as MIDI (D1). [expected] and [matched] only colour keys; they are read from Practice.
 * A [kid] keyboard uses [KidKeys] sizes and scrolls sideways to keep [expected] in view.
 */
val WrongKey = Color(0xFFE53935)

@Composable
fun PianoKeyboard(
    range: IntRange,
    expected: Set<Int>,
    matched: Set<Int>,
    wrong: Int?,
    onKey: (pitch: Int, down: Boolean) -> Unit,
    modifier: Modifier = Modifier,
    wrongColor: Color = WrongKey,
    kid: Boolean = false,
) {
    if (!kid) {
        KeyboardCanvas(range, expected, matched, wrong, onKey, modifier, wrongColor, 0.6f)
        return
    }
    val scroll = rememberScrollState()
    val scope = rememberCoroutineScope()
    val keyPx = with(LocalDensity.current) { KidKeys.WhiteWidth.toPx() }
    val whites = range.count { !isBlackKey(it) }
    LaunchedEffect(range, expected, keyPx, scroll.viewportSize) {
        val view = scroll.viewportSize
        val shown = expected.filter { it in range }
        if (view <= 0 || shown.isEmpty()) return@LaunchedEffect
        val layout = KeyboardLayout(range, Size(keyPx * whites, 1f), KidKeys.BLACK_RATIO)
        val left = shown.minOf { layout.left(it) }
        val right = shown.maxOf { layout.left(it) + if (isBlackKey(it)) layout.blackWidth else layout.whiteWidth }
        if (left < scroll.value || right > scroll.value + view) {
            scroll.animateScrollTo(((left + right - view) / 2).toInt().coerceAtLeast(0))
        }
    }
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        KeyStep("◀", "Lower keys", "keyboardLower") { scope.launch { scroll.animateScrollBy(-3 * keyPx) } }
        Box(Modifier.weight(1f).fillMaxHeight().horizontalScroll(scroll, enabled = false)) {
            KeyboardCanvas(
                range,
                expected,
                matched,
                wrong,
                onKey,
                Modifier.width(KidKeys.WhiteWidth * whites).fillMaxHeight(),
                wrongColor,
                KidKeys.BLACK_RATIO,
            )
        }
        KeyStep("▶", "Higher keys", "keyboardHigher") { scope.launch { scroll.animateScrollBy(3 * keyPx) } }
    }
}

@Composable
private fun KeyStep(
    label: String,
    description: String,
    tag: String,
    onClick: () -> Unit,
) {
    FilledTonalButton(
        onClick = onClick,
        modifier = Modifier.size(KidKeys.Step).testTag(tag).semantics { contentDescription = description },
        contentPadding = PaddingValues(0.dp),
    ) { Text(label) }
}

@Composable
private fun KeyboardCanvas(
    range: IntRange,
    expected: Set<Int>,
    matched: Set<Int>,
    wrong: Int?,
    onKey: (pitch: Int, down: Boolean) -> Unit,
    modifier: Modifier,
    wrongColor: Color,
    blackRatio: Float,
) {
    val keyHandler = rememberUpdatedState(onKey)
    Canvas(
        modifier
            .testTag("keyboard")
            .semantics { contentDescription = "On-screen piano keyboard" }
            .pointerInput(range) {
                awaitPointerEventScope {
                    val held = HashMap<PointerId, Int>()
                    while (true) {
                        val event = awaitPointerEvent()
                        val layout = KeyboardLayout(range, Size(size.width.toFloat(), size.height.toFloat()), blackRatio)
                        for (change in event.changes) {
                            val now = if (change.pressed) layout.keyAt(change.position) else null
                            val before = held[change.id]
                            if (now != before) {
                                if (before != null) {
                                    held.remove(change.id)
                                    keyHandler.value(before, false)
                                }
                                if (now != null) {
                                    held[change.id] = now
                                    keyHandler.value(now, true)
                                }
                            }
                            change.consume()
                        }
                    }
                }
            },
    ) {
        val layout = KeyboardLayout(range, size, blackRatio)

        fun colorFor(pitch: Int, base: Color) =
            when {
                pitch == wrong -> wrongColor
                pitch in matched -> Color(0xFF43A047)
                pitch in expected -> Color(0xFF64B5F6)
                else -> base
            }
        range.filter { !isBlackKey(it) }.forEach { p ->
            val x = layout.left(p)
            drawRect(colorFor(p, Color.White), Offset(x, 0f), Size(layout.whiteWidth, size.height))
            drawRect(Color(0xFF555555), Offset(x, 0f), Size(layout.whiteWidth, size.height), style = Stroke(1.5f))
            if (p.mod(12) == 0) {
                drawCircle(Color(0xFFBBBBBB), radius = layout.whiteWidth * 0.08f, center = Offset(x + layout.whiteWidth / 2, size.height * 0.9f))
            }
        }
        range.filter { isBlackKey(it) }.forEach { p ->
            drawRect(colorFor(p, Color(0xFF222222)), Offset(layout.left(p), 0f), Size(layout.blackWidth, layout.blackHeight))
        }
    }
}

/** A keyboard range that covers [pitches], starts on a C and spans at least [minOctaves] octaves. */
fun keyboardRangeFor(pitches: Collection<Int>, minOctaves: Int): IntRange {
    if (pitches.isEmpty()) return 48..(48 + 12 * minOctaves)
    var low = (pitches.min() / 12) * 12
    var high = (pitches.max() / 12 + 1) * 12
    while (high - low < 12 * minOctaves) {
        if (low > 21) low -= 12 else high += 12
    }
    return low.coerceAtLeast(21)..high.coerceAtMost(108)
}
