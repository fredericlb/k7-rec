// DocStore.kt: the table of documents `(coll, id) -> JSON` the mirror lives in; one SQLite table on the phone.
// A fake in memory serves the tests, so what the mirror decides is checked on the JVM (docs/android.md).
package rocks.k7.rec.store

interface DocStore {
    fun get(coll: Coll, id: String): String?
    fun put(coll: Coll, id: String, json: String)
    fun delete(coll: Coll, id: String)

    /** Every document of a collection as (id, json), in no order. */
    fun all(coll: Coll): List<Pair<String, String>>

    /** The writes of `block` all land or none does. */
    fun <T> transaction(block: () -> T): T
}

class MemoryDocStore : DocStore {
    private val tables = Coll.entries.associateWith { LinkedHashMap<String, String>() }

    override fun get(coll: Coll, id: String) = tables.getValue(coll)[id]
    override fun put(coll: Coll, id: String, json: String) { tables.getValue(coll)[id] = json }
    override fun delete(coll: Coll, id: String) { tables.getValue(coll).remove(id) }
    override fun all(coll: Coll) = tables.getValue(coll).entries.map { it.key to it.value }

    override fun <T> transaction(block: () -> T): T {
        val saved = tables.mapValues { LinkedHashMap(it.value) }
        try {
            return block()
        } catch (e: Throwable) {
            for ((coll, rows) in saved) tables.getValue(coll).apply { clear(); putAll(rows) }
            throw e
        }
    }
}
