package pianocoach.input

/**
 * Owns the lifecycle of the one explicitly chosen MIDI connection (D5, R2.3): one ticket per
 * connect request, at most one open resource, and the [ConnectionGate]. An open that completes
 * for an outdated ticket, after [disconnect] or after [close] is closed at once and never reopens
 * the gate. Every transition is atomic, so a disconnect can never fall between the ticket check
 * and the commit. Thread-safe.
 *
 * Each transition takes an optional callback that runs under the same lock as the decision, so
 * state published from it is totally ordered with every other transition: a stale failure or
 * open can never be published after a newer disconnect.
 */
class ConnectionLifecycle<R : AutoCloseable>(val gate: ConnectionGate = ConnectionGate()) {
    private var ticket = 0
    private var awaiting = false
    private var resource: R? = null
    private var closed = false

    /** Starts a connect request, closing any current connection. Returns its ticket, or null after [close]. */
    @Synchronized
    fun request(onStart: () -> Unit = {}): Int? {
        if (closed) return null
        release()
        awaiting = true
        onStart()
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
        onCommit: (connection: Int) -> Unit = {},
    ): Int? {
        if (!isCurrent(ticket)) {
            runCatching { opened.close() }
            return null
        }
        awaiting = false
        resource = opened
        return gate.connect().also(onCommit)
    }

    /** The open for [ticket] failed. Returns true when that request is still current (so the failure is shown). */
    @Synchronized
    fun failed(
        ticket: Int,
        onFail: () -> Unit = {},
    ): Boolean =
        isCurrent(ticket).also {
            if (it) {
                awaiting = false
                onFail()
            }
        }

    @Synchronized
    fun disconnect(onDone: () -> Unit = {}) {
        ticket++
        awaiting = false
        release()
        onDone()
    }

    /** The device behind the open resource went away. Returns that resource if [matches] held for it. */
    @Synchronized
    fun lost(
        onLost: (R) -> Unit = {},
        matches: (R) -> Boolean,
    ): R? {
        val r = resource?.takeIf(matches) ?: return null
        gate.lost()
        runCatching { r.close() }
        resource = null
        onLost(r)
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
