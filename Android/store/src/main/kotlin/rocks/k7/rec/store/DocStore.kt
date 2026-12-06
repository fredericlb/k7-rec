// DocStore.kt: the table of documents `(coll, id) -> JSON` the mirror lives in; one SQLite table on the phone.
// A fake in memory serves the tests, so what the mirror decides is checked on the JVM (docs/android.md).
package rocks.k7.rec.store

interface DocStore {
    fun get(coll: Coll, id: String): String?
    /** `ref` is the key a collection is looked up by (a song's id for its files, a recording's path for its moments). */
    fun put(coll: Coll, id: String, json: String, ref: String = "")
    fun delete(coll: Coll, id: String)

    /** The documents of a collection whose `ref` is this, as (id, json). */
    fun byRef(coll: Coll, ref: String): List<Pair<String, String>>

    /** Every document of a collection as (id, json), in no order. */
    fun all(coll: Coll): List<Pair<String, String>>

    /** The writes of `block` all land or none does. */
    fun <T> transaction(block: () -> T): T
}

class MemoryDocStore : DocStore {
    private val tables = Coll.entries.associateWith { LinkedHashMap<String, String>() }
    private val refs = Coll.entries.associateWith { HashMap<String, String>() }

    override fun get(coll: Coll, id: String) = tables.getValue(coll)[id]
    override fun put(coll: Coll, id: String, json: String, ref: String) { tables.getValue(coll)[id] = json; refs.getValue(coll)[id] = ref }
    override fun delete(coll: Coll, id: String) { tables.getValue(coll).remove(id); refs.getValue(coll).remove(id) }
    override fun all(coll: Coll) = tables.getValue(coll).entries.map { it.key to it.value }
    override fun byRef(coll: Coll, ref: String) = tables.getValue(coll).entries.filter { refs.getValue(coll)[it.key] == ref }.map { it.key to it.value }

    override fun <T> transaction(block: () -> T): T {
        val saved = tables.mapValues { LinkedHashMap(it.value) }
        val savedRefs = refs.mapValues { HashMap(it.value) }
        try {
            return block()
        } catch (e: Throwable) {
            for ((coll, rows) in saved) tables.getValue(coll).apply { clear(); putAll(rows) }
            for ((coll, rows) in savedRefs) refs.getValue(coll).apply { clear(); putAll(rows) }
            throw e
        }
    }
}
