package pianocoach.input

/**
 * Owns the lifecycle of the one explicitly chosen MIDI connection (D5, R2.3): one ticket per
 * connect request, at most one open resource, and the [ConnectionGate]. An open that completes
 * for an outdated ticket, after [disconnect] or after [close] is closed at once and never reopens
 * the gate. Every transition is atomic, so a disconnect can never fall between the ticket check
 * and the commit. Thread-safe.
 */
class ConnectionLifecycle<R : AutoCloseable>(val gate: ConnectionGate = ConnectionGate()) {
    private var ticket = 0
    private var awaiting = false
    private var resource: R? = null
    private var closed = false

    /** Starts a connect request, closing any current connection. Returns its ticket, or null after [close]. */
    @Synchronized
    fun request(): Int? {
        if (closed) return null
        release()
        awaiting = true
        return ++ticket
    }

    /**
     * The open for [ticket] finished with [opened]. Commits it and returns the new connection
     * number, or closes it and returns null when the request is no longer current.
     */
    @Synchronized
    fun opened(
        ticket: Int,
        opened: R,
    ): Int? {
        if (!isCurrent(ticket)) {
            runCatching { opened.close() }
            return null
        }
        awaiting = false
        resource = opened
        return gate.connect()
    }

    /** The open for [ticket] failed. Returns true when that request is still current (so the failure is shown). */
    @Synchronized
    fun failed(ticket: Int): Boolean = isCurrent(ticket).also { if (it) awaiting = false }

    @Synchronized
    fun disconnect() {
        ticket++
        awaiting = false
        release()
    }

    /** The device behind the open resource went away. Returns that resource if [matches] held for it. */
    @Synchronized
    fun lost(matches: (R) -> Boolean): R? {
        val r = resource?.takeIf(matches) ?: return null
        gate.lost()
        runCatching { r.close() }
        resource = null
        return r
    }

    @Synchronized
    fun close() {
        closed = true
        disconnect()
    }

    private fun isCurrent(ticket: Int) = !closed && awaiting && ticket == this.ticket

    private fun release() {
        gate.disconnect()
        resource?.let { runCatching { it.close() } }
        resource = null
    }
}
