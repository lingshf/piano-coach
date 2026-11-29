package pianocoach.profile

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.random.Random

class ProfilesTest {
    private val one = ProfileList(listOf(Profiles.legacyDefault()), null)

    private fun six(): ProfileList =
        (2..6).fold(one) { l, i -> Profiles.add(l, "p$i", "Kid $i", "cat", ProfileMode.KID) }

    @Test
    fun createRenameAndDelete() {
        var l = Profiles.add(one, "k", "  Mia ", "fox", ProfileMode.KID)
        assertEquals(Profile("k", "Mia", "fox", ProfileMode.KID), l.profiles.last())
        l = Profiles.update(Profiles.select(l, "k"), "k", "Mimi", "owl", ProfileMode.ADULT)
        assertEquals(Profile("k", "Mimi", "owl", ProfileMode.ADULT), l.active)
        l = Profiles.remove(l, "k")
        assertEquals(listOf(Profiles.legacyDefault()), l.profiles)
        assertNull("deleting the active profile leaves none active", l.activeId)
    }

    @Test
    fun oneToSixProfilesAndTheLastCannotBeDeleted() {
        val full = six()
        assertEquals(6, full.profiles.size)
        assertThrows(IllegalArgumentException::class.java) { Profiles.add(full, "p7", "Seven", "cat", ProfileMode.KID) }
        assertThrows(IllegalArgumentException::class.java) { Profiles.remove(one, Profiles.DEFAULT_ID) }
    }

    @Test
    fun nicknamesAreShortDistinctAndPresetPicturesOnly() {
        for (bad in listOf("", "   ", "x".repeat(21), "a\nb")) {
            assertThrows(bad, IllegalArgumentException::class.java) { Profiles.add(one, "k", bad, "cat", ProfileMode.KID) }
        }
        assertEquals("🎹".repeat(20), Profiles.nickname("🎹".repeat(20)))
        assertThrows(IllegalArgumentException::class.java) { Profiles.add(one, "k", "player", "cat", ProfileMode.KID) }
        assertThrows(IllegalArgumentException::class.java) { Profiles.add(one, "k", "Mia", "photo.jpg", ProfileMode.KID) }
        // Renaming to its own name in another case is fine.
        assertEquals("PLAYER", Profiles.update(one, Profiles.DEFAULT_ID, "PLAYER", "smile", ProfileMode.ADULT).profiles[0].nickname)
    }

    @Test
    fun theAppOpensTheOnlyProfileOrThePicker() {
        assertEquals(Profiles.legacyDefault(), Profiles.startProfile(one))
        assertNull(Profiles.startProfile(Profiles.add(one, "k", "Mia", "fox", ProfileMode.KID)))
    }

    @Test
    fun dailyGoalsByMode() {
        assertEquals(10, Profiles.dailyGoalMinutes(ProfileMode.KID))
        assertEquals(20, Profiles.dailyGoalMinutes(ProfileMode.ADULT))
    }

    @Test
    fun encodeDecodeRoundTripsAndRejectsBadFiles() {
        val l = Profiles.select(six(), "p3")
        assertEquals(l, Profiles.decode(Profiles.encode(l)))
        for (bad in listOf("", "{}", """{"version":1,"active":null,"profiles":[]}""", """{"version":2,"profiles":[]}""")) {
            assertThrows(bad, IllegalArgumentException::class.java) { Profiles.decode(bad) }
        }
        val dup = Profiles.encode(one).replace("]", ""","${Profiles.encode(one).substringAfter("[").substringBefore("]")}]""")
        assertThrows(IllegalArgumentException::class.java) { Profiles.decode(dup) }
        // An active id that is not listed is dropped, not trusted.
        assertNull(Profiles.decode(Profiles.encode(one.copy(activeId = "gone"))).activeId)
    }

    @Test
    fun theParentGateAsksATwoDigitSum() {
        val r = Random(7)
        repeat(200) {
            val g = ParentGate.next(r)
            assertTrue(g.a in 10..99 && g.b in 10..99)
            assertTrue(g.accepts(" ${g.a + g.b} "))
            assertFalse(g.accepts("${g.a + g.b + 1}"))
            assertFalse(g.accepts(""))
            assertFalse(g.accepts("${g.a}+${g.b}"))
        }
    }

    /** AN18: zoom steps like the Windows app, kept per profile and clamped when read back. */
    @Test
    fun zoomMovesInStepsWithinItsLimitsAndIsKeptPerProfile() {
        assertEquals(110, ScoreZoom.zoomIn(100))
        assertEquals(90, ScoreZoom.zoomOut(100))
        assertEquals("between steps goes to the next one", 125, ScoreZoom.zoomIn(111))
        assertEquals(200, ScoreZoom.zoomIn(200))
        assertEquals(50, ScoreZoom.zoomOut(50))
        assertEquals(100, ScoreZoom.clamp(Double.NaN))
        assertEquals(21, ScoreZoom.scale(42, 50))
        assertEquals(110, ScoreZoom.scale(55, 200))

        var list = Profiles.add(ProfileList(listOf(Profiles.legacyDefault()), null), "p2", "Mia", "cat", ProfileMode.KID)
        list = Profiles.setZoom(list, "p2", 175)
        list = Profiles.update(list, "p2", "Mia B", "dog", ProfileMode.KID)
        val back = Profiles.decode(Profiles.encode(list))
        assertEquals(listOf(100, 175), back.profiles.map { it.zoom })
        assertEquals(200, Profiles.setZoom(list, "p1", 900).profiles[0].zoom)

        val old =
            """{"version":1,"active":null,"profiles":[{"id":"p1","nickname":"A","picture":"cat","mode":"ADULT"},""" +
                """{"id":"p2","nickname":"B","picture":"cat","mode":"ADULT","zoom":12.4},{"id":"p3","nickname":"C","picture":"cat","mode":"ADULT","zoom":"x"}]}"""
        assertEquals("missing, out of range and unreadable zoom", listOf(100, 50, 100), Profiles.decode(old).profiles.map { it.zoom })
    }
}
