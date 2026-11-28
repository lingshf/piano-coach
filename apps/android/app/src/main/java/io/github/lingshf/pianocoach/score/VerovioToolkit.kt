package io.github.lingshf.pianocoach.score

/**
 * Kotlin handle to a Verovio toolkit in libverovio.so (via the thin libpianocoach_score.so bridge).
 * Not thread-safe: use one instance from one thread.
 */
class VerovioToolkit(resourcePath: String) : AutoCloseable {
    private var ptr: Long = nativeCreate(resourcePath)

    init {
        check(ptr != 0L) { "Verovio could not start" }
    }

    val version: String get() = nativeVersion(ptr)

    fun setOptions(json: String): Boolean = nativeSetOptions(ptr, json)

    fun loadData(data: String): Boolean = nativeLoadData(ptr, data)

    fun redoLayout(json: String) = nativeRedoLayout(ptr, json)

    val pageCount: Int get() = nativePageCount(ptr)

    fun renderToSvg(page: Int): String = nativeRenderToSvg(ptr, page)

    fun renderToTimemap(json: String): String = nativeRenderToTimemap(ptr, json)

    fun getMei(json: String = "{}"): String = nativeGetMei(ptr, json)

    fun getMidiValuesForElement(id: String): String = nativeGetMidiValues(ptr, id)

    fun pageWithElement(id: String): Int = nativePageWithElement(ptr, id)

    override fun close() {
        if (ptr != 0L) nativeDestroy(ptr)
        ptr = 0L
    }

    private companion object {
        init {
            System.loadLibrary("verovio")
            System.loadLibrary("pianocoach_score")
        }

        @JvmStatic external fun nativeCreate(resourcePath: String): Long

        @JvmStatic external fun nativeDestroy(ptr: Long)

        @JvmStatic external fun nativeVersion(ptr: Long): String

        @JvmStatic external fun nativeSetOptions(ptr: Long, json: String): Boolean

        @JvmStatic external fun nativeLoadData(ptr: Long, data: String): Boolean

        @JvmStatic external fun nativeRedoLayout(ptr: Long, json: String)

        @JvmStatic external fun nativePageCount(ptr: Long): Int

        @JvmStatic external fun nativeRenderToSvg(ptr: Long, page: Int): String

        @JvmStatic external fun nativeRenderToTimemap(ptr: Long, json: String): String

        @JvmStatic external fun nativeGetMei(ptr: Long, json: String): String

        @JvmStatic external fun nativeGetMidiValues(ptr: Long, id: String): String

        @JvmStatic external fun nativePageWithElement(ptr: Long, id: String): Int
    }
}
