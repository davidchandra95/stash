package local.stash.document

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

typealias Attrs = Map<String, JsonElement>

internal val JsonElement?.string: String? get() = (this as? JsonPrimitive)?.takeIf { it.isString }?.content
internal val JsonElement?.int: Int? get() = (this as? JsonPrimitive)?.takeIf { !it.isString }?.content?.toIntOrNull()
internal val JsonElement?.bool: Boolean?
    get() = (this as? JsonPrimitive)?.takeIf { !it.isString }?.content?.toBooleanStrictOrNull()
internal val JsonElement?.array: List<JsonElement>? get() = this as? JsonArray
internal val JsonElement?.obj: JsonObject? get() = this as? JsonObject
internal operator fun JsonElement?.get(key: String): JsonElement? = obj?.get(key)

/** JavaScript has one number type, so 1.0 and 1 are the same value. Attributes are compared after this. */
internal fun JsonElement.normalized(): JsonElement = when (this) {
    is JsonObject -> JsonObject(mapValues { it.value.normalized() })
    is JsonArray -> JsonArray(map { it.normalized() })
    is JsonNull -> this
    is JsonPrimitive -> {
        val number = if (isString || content.toLongOrNull()?.toString() == content) null else content.toDoubleOrNull()
        if (number != null && number % 1.0 == 0.0 && Math.abs(number) < 9_007_199_254_740_992.0) {
            JsonPrimitive(number.toLong())
        } else this
    }
}
