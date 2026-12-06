// SqliteDocStore.kt: the `docs` table `(coll, id) -> JSON` over the platform's SQLite, the iOS store's one-table shape.
package rocks.k7.rec.android

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import rocks.k7.rec.store.Coll
import rocks.k7.rec.store.DocStore

class SqliteDocStore(context: Context, name: String = "library.db") : DocStore {
    private val helper = object : SQLiteOpenHelper(context, name, null, 1) {
        override fun onCreate(db: SQLiteDatabase) {
            db.execSQL("CREATE TABLE docs (coll TEXT NOT NULL, id TEXT NOT NULL, json TEXT NOT NULL, PRIMARY KEY (coll, id))")
        }

        override fun onUpgrade(db: SQLiteDatabase, old: Int, new: Int) = Unit
    }
    private val db get() = helper.writableDatabase

    override fun get(coll: Coll, id: String): String? =
        db.rawQuery("SELECT json FROM docs WHERE coll = ? AND id = ?", arrayOf(coll.id, id)).use {
            if (it.moveToFirst()) it.getString(0) else null
        }

    override fun put(coll: Coll, id: String, json: String) {
        val values = ContentValues().apply { put("coll", coll.id); put("id", id); put("json", json) }
        db.insertWithOnConflict("docs", null, values, SQLiteDatabase.CONFLICT_REPLACE)
    }

    override fun delete(coll: Coll, id: String) {
        db.delete("docs", "coll = ? AND id = ?", arrayOf(coll.id, id))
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
