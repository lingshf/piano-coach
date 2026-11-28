package pianocoach.input

/**
 * R2.3: only notes from the connection the user opened are played notes. Each [connect] starts a
 * new connection (numbered from 1); after [disconnect], a switch or [lost], notes still queued from
 * an older connection are dropped, even if they arrive later. Thread-safe.
 */
class ConnectionGate {
    private var current = 0
    private var open = false

    /** Starts a new connection and returns its number. */
    @Synchronized
    fun connect(): Int {
        current++
        open = true
        return current
    }

    @Synchronized
    fun disconnect() {
        open = false
    }

    fun lost() = disconnect()

    /** Whether a note that arrived on [connection] may be graded now. */
    @Synchronized
    fun accepts(connection: Int): Boolean = open && connection == current
}

/** A key event tagged with the connection it arrived on. */
data class ConnectionKeyEvent(val connection: Int, val event: KeyEvent)
