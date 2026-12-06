// SqliteDocStore.kt: the `docs` table `(coll, id) -> JSON` over the platform's SQLite, the iOS store's one-table shape.
package rocks.k7.rec.android

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import rocks.k7.rec.store.Coll
import rocks.k7.rec.store.DocStore

class SqliteDocStore(context: Context, name: String = "library.db") : DocStore {
    private val helper = object : SQLiteOpenHelper(context, name, null, 2) {
        override fun onCreate(db: SQLiteDatabase) {
            db.execSQL("CREATE TABLE docs (coll TEXT NOT NULL, id TEXT NOT NULL, json TEXT NOT NULL, ref TEXT NOT NULL DEFAULT '', PRIMARY KEY (coll, id))")
            db.execSQL("CREATE INDEX docs_ref ON docs (coll, ref)")
        }

        // Version 2 looks files, takes, moments and markers up by a key: rows of version 1 get theirs from their own JSON.
        override fun onUpgrade(db: SQLiteDatabase, old: Int, new: Int) {
            if (old >= 2) return
            db.execSQL("ALTER TABLE docs ADD COLUMN ref TEXT NOT NULL DEFAULT ''")
            db.execSQL("CREATE INDEX docs_ref ON docs (coll, ref)")
            val field = mapOf(Coll.SongFiles to "songId", Coll.Takes to "songId", Coll.Moments to "recordingPath", Coll.Markers to "recordingPath")
            for ((coll, key) in field) {
                val rows = db.rawQuery("SELECT id, json FROM docs WHERE coll = ?", arrayOf(coll.id)).use { c -> buildList { while (c.moveToNext()) add(c.getString(0) to c.getString(1)) } }
                for ((id, json) in rows) {
                    val ref = runCatching { rocks.k7.rec.store.Row.parse(json).string(key) }.getOrDefault("")
                    db.execSQL("UPDATE docs SET ref = ? WHERE coll = ? AND id = ?", arrayOf(ref, coll.id, id))
                }
            }
        }
    }
    private val db get() = helper.writableDatabase

    override fun get(coll: Coll, id: String): String? =
        db.rawQuery("SELECT json FROM docs WHERE coll = ? AND id = ?", arrayOf(coll.id, id)).use {
            if (it.moveToFirst()) it.getString(0) else null
        }

    override fun put(coll: Coll, id: String, json: String, ref: String) {
        val values = ContentValues().apply { put("coll", coll.id); put("id", id); put("json", json); put("ref", ref) }
        db.insertWithOnConflict("docs", null, values, SQLiteDatabase.CONFLICT_REPLACE)
    }

    override fun delete(coll: Coll, id: String) {
        db.delete("docs", "coll = ? AND id = ?", arrayOf(coll.id, id))
    }

    override fun byRef(coll: Coll, ref: String): List<Pair<String, String>> =
        db.rawQuery("SELECT id, json FROM docs WHERE coll = ? AND ref = ?", arrayOf(coll.id, ref)).use {
            buildList { while (it.moveToNext()) add(it.getString(0) to it.getString(1)) }
        }

    override fun all(coll: Coll): List<Pair<String, String>> =
        db.rawQuery("SELECT id, json FROM docs WHERE coll = ?", arrayOf(coll.id)).use {
            buildList { while (it.moveToNext()) add(it.getString(0) to it.getString(1)) }
        }

    override fun <T> transaction(block: () -> T): T {
        db.beginTransaction()
        try {
            val result = block()
            db.setTransactionSuccessful()
            return result
        } finally {
            db.endTransaction()
        }
    }
}
