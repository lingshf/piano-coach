package pianocoach.input

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ConnectionLifecycleTest {
    private class Port(val id: Int) : AutoCloseable {
        var closed = false

        override fun close() {
            closed = true
        }
    }

    @Test
    fun openCompletingAfterDisconnectIsClosedAndNeverGraded() {
        val life = ConnectionLifecycle<Port>()
        val ticket = life.request()!!
        life.disconnect()
        val late = Port(1)
        assertNull(life.opened(ticket, late))
        assertTrue(late.closed)
        assertFalse(life.gate.accepts(1))
        assertFalse(life.failed(ticket))
    }

    @Test
    fun switchingDevicesClosesTheOldOneAndDropsItsOpen() {
        val life = ConnectionLifecycle<Port>()
        val first = life.request()!!
        val second = life.request()!!
        val stale = Port(1)
        assertNull(life.opened(first, stale))
        assertTrue(stale.closed)
        val usb = Port(2)
        val n = life.opened(second, usb)!!
        assertTrue(life.gate.accepts(n))
        assertNull("a second completion for the same ticket is stale", life.opened(second, Port(3)))
        life.request()
        assertTrue(usb.closed)
        assertFalse(life.gate.accepts(n))
    }

    @Test
    fun publishedStateFollowsTheDecisionsUnderOneLock() {
        val life = ConnectionLifecycle<Port>()
        val log = mutableListOf<String>()
        val ticket = life.request { log += "connecting" }!!
        life.disconnect { log += "none" }
        assertFalse(life.failed(ticket) { log += "failed" })
        assertNull(life.opened(ticket, Port(1)) { log += "connected" })
        assertEquals(listOf("connecting", "none"), log)

        // Racing a stale failure against a disconnect always ends with the disconnect published.
        repeat(500) {
            var state = ""
            val t = life.request { state = "connecting" }!!
            val failer = Thread { life.failed(t) { state = "failed" } }
            failer.start()
            life.disconnect { state = "none" }
            failer.join()
            assertEquals("none", state)
        }
    }

    @Test
    fun lostOnlyMatchesTheOpenDeviceAndCloseIsFinal() {
        val life = ConnectionLifecycle<Port>()
        val port = Port(7)
        val n = life.opened(life.request()!!, port)!!
        assertNull(life.lost { it.id == 8 })
        assertTrue(life.gate.accepts(n))
        assertEquals(port, life.lost { it.id == 7 })
        assertTrue(port.closed)
        assertFalse(life.gate.accepts(n))

        val ticket = life.request()!!
        life.close()
        val afterClose = Port(9)
        assertNull(life.opened(ticket, afterClose))
        assertTrue(afterClose.closed)
        assertNull(life.request())
    }
}
