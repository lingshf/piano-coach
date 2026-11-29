package pianocoach.score

import org.w3c.dom.Element
import org.w3c.dom.Node
import java.io.ByteArrayInputStream
import javax.xml.parsers.DocumentBuilderFactory

/** A rectangle on an engraved page, in fractions of the page's width and height (0..1). */
data class Box(val left: Float, val top: Float, val right: Float, val bottom: Float) {
    val height: Float get() = bottom - top

    fun union(o: Box) = Box(minOf(left, o.left), minOf(top, o.top), maxOf(right, o.right), maxOf(bottom, o.bottom))
}

/** One system (a line of music) and its measures, keyed by the measure ids Verovio shares with the MEI. */
data class SystemLayout(val box: Box, val measures: Map<String, Box>)

/**
 * Where the systems and measures are on one Verovio SVG page (AN15), so the screen can highlight
 * the current measure and keep it and the next system in view. Boxes span the staff lines only.
 * [noteIds] are the notes engraved on the page.
 */
data class PageLayout(val aspect: Float, val systems: List<SystemLayout>, val noteIds: Set<String> = emptySet()) {
    fun systemOf(measureId: String): Int = systems.indexOfFirst { measureId in it.measures }

    companion object {
        val EMPTY = PageLayout(1f, emptyList())

        private val TRANSLATE = Regex("""translate\(\s*(-?[\d.]+)[\s,]+(-?[\d.]+)\s*\)""")
        private val LINE = Regex("""^\s*M\s*(-?[\d.]+)[\s,]+(-?[\d.]+)\s*L\s*(-?[\d.]+)[\s,]+(-?[\d.]+)\s*$""")

        /**
         * Reads a page as Verovio renders it with `svgViewBox`. Anything else throws
         * [IllegalArgumentException] saying why: the screen could not follow the music on it.
         */
        fun parse(svg: String): PageLayout {
            val factory =
                DocumentBuilderFactory.newInstance().apply {
                    isNamespaceAware = true
                    runCatching { setFeature("http://apache.org/xml/features/nonvalidating/load-external-dtd", false) }
                }
            val root =
                try {
                    factory.newDocumentBuilder().parse(ByteArrayInputStream(svg.toByteArray(Charsets.UTF_8))).documentElement
                } catch (e: Exception) {
                    throw IllegalArgumentException("the page is not readable SVG (${e.message})", e)
                }
            val outer = requireNotNull(viewBox(root)) { "the page has no size (viewBox)" }
            var inner: FloatArray? = null
            val systems = ArrayList<Pair<String, LinkedHashMap<String, Box>>>()
            var system: LinkedHashMap<String, Box>? = null
            val notes = HashSet<String>()

            fun walk(node: Node, dx: Float, dy: Float, measure: String?, inStaff: Boolean) {
                if (node !is Element) return
                var x = dx
                var y = dy
                var m = measure
                var staff = inStaff
                val name = node.localName ?: node.tagName
                val classes = node.getAttribute("class").split(' ')
                if (name == "svg" && "definition-scale" in classes) inner = viewBox(node)
                TRANSLATE.find(node.getAttribute("transform"))?.let {
                    x += it.groupValues[1].toFloat()
                    y += it.groupValues[2].toFloat()
                }
                if ("system" in classes) system = LinkedHashMap<String, Box>().also { systems += node.getAttribute("id") to it }
                if ("measure" in classes) m = node.getAttribute("id")
                if ("staff" in classes) staff = true
                if ("note" in classes) notes += node.getAttribute("id")
                val size = inner
                if (name == "path" && staff && m != null && size != null) {
                    LINE.find(node.getAttribute("d"))?.let { line ->
                        val (x1, y1, x2, y2) = line.groupValues.drop(1).map { it.toFloat() }
                        if (y1 == y2) {
                            val b = Box((minOf(x1, x2) + x) / size[0], (y1 + y) / size[1], (maxOf(x1, x2) + x) / size[0], (y1 + y) / size[1])
                            system?.let { s -> s[m] = s[m]?.union(b) ?: b }
                        }
                    }
                }
                var child = node.firstChild
                while (child != null) {
                    walk(child, x, y, m, staff)
                    child = child.nextSibling
                }
            }
            walk(root, 0f, 0f, null, false)
            val layouts =
                systems
                    .filter { it.second.isNotEmpty() }
                    .map { (_, measures) -> SystemLayout(measures.values.reduce(Box::union), measures) }
            require(inner != null) { "the page has no engraving scale (definition-scale viewBox)" }
            require(layouts.isNotEmpty()) { "no measures were found on the page" }
            return PageLayout(outer[0] / outer[1], layouts, notes)
        }

        private fun viewBox(e: Element): FloatArray? =
            e
                .getAttribute("viewBox")
                .trim()
                .split(Regex("[\\s,]+"))
                .takeIf { it.size == 4 }
                ?.map { it.toFloat() }
                ?.let { floatArrayOf(it[2], it[3]) }
                ?.takeIf { it[0] > 0 && it[1] > 0 }
    }
}
