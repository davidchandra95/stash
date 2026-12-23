package local.stash.storage

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

// Records stay JSON, so that what this app doesn't know about them is never lost.

internal operator fun JsonElement?.get(key: String): JsonElement? = (this as? JsonObject)?.get(key)?.takeIf { it !is JsonNull }
internal val JsonElement?.string: String? get() = (this as? JsonPrimitive)?.takeIf { it.isString }?.content
internal val JsonElement?.long: Long? get() = (this as? JsonPrimitive)?.takeIf { !it.isString }?.content?.toLongOrNull()
internal val JsonElement?.double: Double? get() = (this as? JsonPrimitive)?.takeIf { !it.isString }?.content?.toDoubleOrNull()
internal val JsonElement?.bool: Boolean get() = (this as? JsonPrimitive)?.takeIf { !it.isString }?.content == "true"
internal val JsonElement?.list: List<JsonElement> get() = (this as? JsonArray).orEmpty()
internal val JsonElement?.strings: List<String> get() = list.mapNotNull { it.string }

/** The text of a field that every record has. */
internal fun JsonElement.text(key: String): String = this[key].string ?: throw StorageError("Storage error: A record has no $key.")
internal val JsonElement.id: String get() = text("id")
internal val JsonElement?.revision: Long get() = this["revision"].long ?: 0
internal val JsonElement.isDeleted: Boolean get() = this["deletedAt"] != null

internal fun json(value: Any?): JsonElement = when (value) {
    null -> JsonNull
    is JsonElement -> value
    is String -> JsonPrimitive(value)
    is Number -> JsonPrimitive(value)
    is Boolean -> JsonPrimitive(value)
    is List<*> -> JsonArray(value.map(::json))
    else -> error("Not JSON: $value")
}
internal fun jsonOf(vararg fields: Pair<String, Any?>) = JsonObject(fields.associate { (key, value) -> key to json(value) })
/** This record with other values. A field that already has no value stays the way it is written. */
internal fun JsonObject?.with(vararg fields: Pair<String, Any?>): JsonObject {
    val old = this.orEmpty()
    return JsonObject(old + fields.filter { (key, value) -> value != null || (old[key] ?: JsonNull) !is JsonNull }.associate { (key, value) -> key to json(value) })
}
