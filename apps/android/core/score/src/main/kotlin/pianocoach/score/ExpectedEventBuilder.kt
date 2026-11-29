package pianocoach.score

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import org.w3c.dom.Element
import org.w3c.dom.Node
import java.io.ByteArrayInputStream
import javax.xml.parsers.DocumentBuilderFactory

/**
 * Builds the ordered expected events of a score from Verovio output (rule R1).
 *
 * Inputs are Verovio's timemap JSON (`includeRests: false`, `includeMeasures: true`),
 * the MEI export, and a pitch lookup (`getMIDIValuesForElement`), all produced with
 * `xmlIdSeed: 1`. This class has no Verovio or Android dependency.
 */
object ExpectedEventBuilder {
    /**
     * Facts about one MEI note that R1 needs. [staff] is the hand within the piano part (R8.1): 1 for
     * its upper (or only) staff, 2 for its lower one and 0 for notes of other parts.
     */
    data class MeiNote(val staff: Int, val measureId: String, val measureNumber: Int, val tieEnd: Boolean)

    /**
     * The notes, every measure's number by id (also measures without notes) and the measure ids in
     * written order, so the k-th `<measure>` of the MusicXML (R8.2) is `measureOrder[k]`.
     */
    data class MeiIndex(
        val notes: Map<String, MeiNote>,
        val measureNumbers: Map<String, Int> = emptyMap(),
        val measureOrder: List<String> = emptyList(),
    )

    fun build(
        timemapJson: String,
        mei: String,
        hands: HandSelection,
        pitchOf: (noteId: String) -> Int?,
    ): List<ExpectedEvent> = build(parseTimemap(timemapJson), parseMei(mei), hands, pitchOf)

    /** One timemap entry; [tstampMs] and [off] are used by demo playback, [tempo] (BPM) where it is set. */
    data class TimemapEntry(
        val qstamp: Double,
        val on: List<String>,
        val measureOn: String?,
        val tstampMs: Double = 0.0,
        val off: List<String> = emptyList(),
        val tempo: Double? = null,
    )

    /** The score's first marked tempo in quarter notes per minute, 120 if none (R6.1). */
    fun markedBpm(timemap: List<TimemapEntry>): Double =
        timemap.sortedBy { it.qstamp }.firstNotNullOfOrNull { e -> e.tempo?.takeIf { it > 0 } } ?: 120.0

    /**
     * Length in quarters of each measure (by measure number) from the timemap's measure starts; the
     * last measure ends at the timemap's last time. Measures without notes in [mei] are left out.
     */
    fun measureQuarters(
        timemap: List<TimemapEntry>,
        mei: MeiIndex,
    ): Map<Int, Double> {
        val numberOf = mei.notes.values.associate { it.measureId to it.measureNumber }
        val starts = timemap.filter { it.measureOn != null }.distinctBy { it.measureOn }.sortedBy { it.qstamp }
        val end = timemap.maxOfOrNull { it.qstamp } ?: return emptyMap()
        return starts
            .withIndex()
            .mapNotNull { (i, e) ->
                val number = numberOf[e.measureOn] ?: return@mapNotNull null
                val next = starts.getOrNull(i + 1)?.qstamp ?: end
                (number to next - e.qstamp).takeIf { it.second > 0 }
            }.toMap()
    }

    fun parseTimemap(json: String): List<TimemapEntry> =
        Json.parseToJsonElement(json).jsonArray.map { e ->
            val o = e as JsonObject
            TimemapEntry(
                qstamp = o.getValue("qstamp").jsonPrimitive.double,
                on = (o["on"] as? JsonArray)?.map { it.jsonPrimitive.content } ?: emptyList(),
                measureOn = o["measureOn"]?.jsonPrimitive?.content,
                tstampMs = o["tstamp"]?.jsonPrimitive?.double ?: 0.0,
                off = (o["off"] as? JsonArray)?.map { it.jsonPrimitive.content } ?: emptyList(),
                tempo = o["tempo"]?.jsonPrimitive?.double,
            )
        }

    fun build(
        timemap: List<TimemapEntry>,
        mei: MeiIndex,
        hands: HandSelection,
        pitchOf: (noteId: String) -> Int?,
    ): List<ExpectedEvent> {
        val measureStart = HashMap<String, Double>()
        for (entry in timemap) {
            entry.measureOn?.let { measureStart.putIfAbsent(it, entry.qstamp) }
        }
        val events = ArrayList<ExpectedEvent>()
        for (entry in timemap.sortedBy { it.qstamp }) {
            if (entry.on.isEmpty()) continue
            val ids = ArrayList<String>()
            val pitches = sortedSetOf<Int>()
            var note: MeiNote? = null
            for (id in entry.on) {
                val n = mei.notes[id] ?: continue
                if (n.staff !in hands.staves || n.tieEnd) continue
                val pitch = pitchOf(id) ?: continue
                ids += id
                pitches += pitch
                if (note == null) note = n
            }
            val first = note ?: continue
            val start = measureStart[first.measureId] ?: entry.qstamp
            events +=
                ExpectedEvent(
                    measure = first.measureNumber,
                    beat = entry.qstamp - start + 1.0,
                    pitches = pitches.toList(),
                    quarter = entry.qstamp,
                    noteIds = ids,
                )
        }
        return events
    }

    fun parseMei(mei: String): MeiIndex {
        val factory =
            DocumentBuilderFactory.newInstance().apply {
                isNamespaceAware = true
                setFeatureSafe("http://apache.org/xml/features/nonvalidating/load-external-dtd", false)
            }
        val doc = factory.newDocumentBuilder().parse(ByteArrayInputStream(mei.toByteArray(Charsets.UTF_8)))
        val piano = pianoStaves(doc.documentElement)
        val notes = HashMap<String, MeiNote>()
        val tieEnds = HashSet<String>()
        val measures = HashMap<String, Int>()
        val order = ArrayList<String>()
        var measureIndex = 0

        fun walk(node: Node, staff: Int, measureId: String, measureNumber: Int) {
            var s = staff
            var mId = measureId
            var mN = measureNumber
            if (node is Element) {
                when (node.localName ?: node.tagName) {
                    "measure" -> {
                        measureIndex++
                        mId = node.xmlId() ?: "m$measureIndex"
                        mN = node.getAttribute("n").toIntOrNull() ?: measureIndex
                        measures[mId] = mN
                        order += mId
                    }
                    "staff" -> s = node.getAttribute("n").toIntOrNull()?.let { piano.indexOf(it) + 1 } ?: 0
                    "tie" ->
                        node
                            .getAttribute("endid")
                            .removePrefix("#")
                            .takeIf { it.isNotEmpty() }
                            ?.let { tieEnds += it }
                    "note" ->
                        node.xmlId()?.let { id ->
                            val tieAttr = node.getAttribute("tie")
                            notes[id] = MeiNote(s, mId, mN, tieAttr == "t" || tieAttr == "m")
                        }
                }
            }
            var child = node.firstChild
            while (child != null) {
                walk(child, s, mId, mN)
                child = child.nextSibling
            }
        }
        walk(doc.documentElement, 0, "", 0)
        for (id in tieEnds) notes[id]?.let { notes[id] = it.copy(tieEnd = true) }
        return MeiIndex(notes, measures, order)
    }

    /**
     * The MEI staff numbers of the piano part (R8.1): the first staff group of exactly two staves,
     * else the first staff alone; staves 1 and 2 when the MEI declares none.
     */
    private fun pianoStaves(root: Element): List<Int> {
        fun Element.children(name: String) =
            (0 until childNodes.length).mapNotNull { (childNodes.item(it) as? Element)?.takeIf { e -> (e.localName ?: e.tagName) == name } }

        fun all(name: String) =
            root.getElementsByTagNameNS("*", name).let { l -> (0 until l.length).map { l.item(it) as Element } }
        val defs = all("staffDef").mapNotNull { it.getAttribute("n").toIntOrNull() }
        if (defs.isEmpty()) return listOf(1, 2)
        all("staffGrp").forEach { g ->
            val staves = g.children("staffDef").mapNotNull { it.getAttribute("n").toIntOrNull() }
            if (staves.size == 2 && g.children("staffGrp").isEmpty()) return staves
        }
        return listOf(defs.first())
    }

    private fun Element.xmlId(): String? =
        getAttributeNS("http://www.w3.org/XML/1998/namespace", "id").ifEmpty { getAttribute("xml:id") }.ifEmpty { null }

    private fun DocumentBuilderFactory.setFeatureSafe(name: String, value: Boolean) {
        try {
            setFeature(name, value)
        } catch (_: Exception) {
        }
    }

    /** Parses a `{ "noteId": midiPitch }` map, as exported in the fixtures' `verovio/<score>.pitches.json`. */
    fun parsePitchMap(json: String): Map<String, Int> =
        (Json.parseToJsonElement(json) as JsonObject).mapValues {
            it.value.jsonPrimitive.content
                .toInt()
        }
}
