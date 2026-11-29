package pianocoach.profile

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

enum class ProfileMode { KID, ADULT }

/** One player on this device (D11): a nickname, a preset picture and a mode, nothing else about the person. */
data class Profile(
    val id: String,
    val nickname: String,
    val picture: String,
    val mode: ProfileMode,
    /** The score zoom this player last chose ([ScoreZoom]). */
    val zoom: Int = ScoreZoom.DEFAULT,
)

/** The device's profiles, in the order they were created, and the one in use (null until a player picks one). */
data class ProfileList(
    val profiles: List<Profile>,
    val activeId: String?,
) {
    val active: Profile? get() = profiles.firstOrNull { it.id == activeId }
}

/**
 * The profile rules (D11), free of Android: 1–6 local profiles, preset pictures only, nicknames of
 * 1–20 characters that differ from each other, and the last profile cannot be deleted.
 */
object Profiles {
    const val MAX = 6
    const val MAX_NICKNAME = 20
    private const val VERSION = 1

    /** The preset pictures: animals and faces, by key, with the emoji the app shows. */
    val PICTURES =
        linkedMapOf(
            "cat" to "🐱",
            "dog" to "🐶",
            "rabbit" to "🐰",
            "fox" to "🦊",
            "panda" to "🐼",
            "frog" to "🐸",
            "lion" to "🦁",
            "penguin" to "🐧",
            "owl" to "🦉",
            "smile" to "🙂",
            "star" to "🤩",
            "cool" to "😎",
        )

    /** The profile that keeps a device's history from before profiles existed. */
    const val DEFAULT_ID = "p1"

    fun legacyDefault() = Profile(DEFAULT_ID, "Player", "smile", ProfileMode.ADULT)

    /** Minutes of practice a day the profile aims for (D11). */
    fun dailyGoalMinutes(mode: ProfileMode) = if (mode == ProfileMode.KID) 10 else 20

    /** [raw] trimmed, if it is an allowed nickname; otherwise [IllegalArgumentException] says why. */
    fun nickname(raw: String): String {
        val name = raw.trim()
        require(name.isNotEmpty()) { "Type a nickname" }
        require(name.codePointCount(0, name.length) <= MAX_NICKNAME) { "A nickname has at most $MAX_NICKNAME characters" }
        require(name.none { Character.isISOControl(it) }) { "A nickname cannot contain control characters" }
        return name
    }

    private fun checkFree(
        list: ProfileList,
        name: String,
        except: String?,
    ) = require(list.profiles.none { it.id != except && it.nickname.equals(name, ignoreCase = true) }) { "Another profile is already called $name" }

    fun add(
        list: ProfileList,
        id: String,
        nickname: String,
        picture: String,
        mode: ProfileMode,
    ): ProfileList {
        require(list.profiles.size < MAX) { "A device holds at most $MAX profiles" }
        require(list.profiles.none { it.id == id }) { "Duplicate profile id" }
        require(picture in PICTURES) { "Unknown picture" }
        val name = nickname(nickname)
        checkFree(list, name, null)
        return list.copy(profiles = list.profiles + Profile(id, name, picture, mode))
    }

    /** Changes a profile's nickname, picture and mode. */
    fun update(
        list: ProfileList,
        id: String,
        nickname: String,
        picture: String,
        mode: ProfileMode,
    ): ProfileList {
        require(list.profiles.any { it.id == id }) { "No such profile" }
        require(picture in PICTURES) { "Unknown picture" }
        val name = nickname(nickname)
        checkFree(list, name, id)
        return list.copy(profiles = list.profiles.map { if (it.id == id) it.copy(nickname = name, picture = picture, mode = mode) else it })
    }

    /** Remembers the score zoom of profile [id], clamped to [ScoreZoom.MIN]..[ScoreZoom.MAX]. */
    fun setZoom(
        list: ProfileList,
        id: String,
        percent: Int,
    ): ProfileList {
        require(list.profiles.any { it.id == id }) { "No such profile" }
        return list.copy(profiles = list.profiles.map { if (it.id == id) it.copy(zoom = ScoreZoom.clamp(percent)) else it })
    }

    /** Without the profile [id]; the last one cannot go. If it was active, none is active. */
    fun remove(
        list: ProfileList,
        id: String,
    ): ProfileList {
        require(list.profiles.any { it.id == id }) { "No such profile" }
        require(list.profiles.size > 1) { "The last profile cannot be deleted" }
        return ProfileList(list.profiles.filter { it.id != id }, list.activeId.takeIf { it != id })
    }

    fun select(
        list: ProfileList,
        id: String,
    ): ProfileList {
        require(list.profiles.any { it.id == id }) { "No such profile" }
        return list.copy(activeId = id)
    }

    /** Where the app starts: the only profile directly, otherwise the picker (null). */
    fun startProfile(list: ProfileList): Profile? = list.profiles.singleOrNull()

    fun encode(list: ProfileList): String =
        JsonObject(
            mapOf(
                "version" to JsonPrimitive(VERSION),
                "active" to (list.activeId?.let(::JsonPrimitive) ?: JsonNull),
                "profiles" to
                    JsonArray(
                        list.profiles.map {
                            JsonObject(
                                mapOf(
                                    "id" to JsonPrimitive(it.id),
                                    "nickname" to JsonPrimitive(it.nickname),
                                    "picture" to JsonPrimitive(it.picture),
                                    "mode" to JsonPrimitive(it.mode.name),
                                    "zoom" to JsonPrimitive(it.zoom),
                                ),
                            )
                        },
                    ),
            ),
        ).toString()

    /** The list in [text]; [IllegalArgumentException] if it is not a valid profiles file. */
    fun decode(text: String): ProfileList =
        try {
            val root = Json.parseToJsonElement(text).jsonObject
            require(root.getValue("version").jsonPrimitive.int == VERSION) { "Unknown profiles version" }
            var list = ProfileList(emptyList(), null)
            for (o in root.getValue("profiles").jsonArray.map { it.jsonObject }) {
                fun p(k: String) = o.getValue(k).jsonPrimitive.content
                list = add(list, p("id"), p("nickname"), p("picture"), ProfileMode.valueOf(p("mode")))
                // Files from before zoom have none; an unreadable zoom is the default, never a lost profile.
                o["zoom"]
                    ?.jsonPrimitive
                    ?.content
                    ?.toDoubleOrNull()
                    ?.let { list = setZoom(list, p("id"), ScoreZoom.clamp(it)) }
            }
            require(list.profiles.isNotEmpty()) { "No profiles" }
            val active = root["active"]?.takeIf { it != JsonNull }?.jsonPrimitive?.content
            list.copy(activeId = active?.takeIf { a -> list.profiles.any { it.id == a } })
        } catch (e: IllegalArgumentException) {
            throw e
        } catch (e: Exception) {
            throw IllegalArgumentException("Not a profiles file", e)
        }
}
