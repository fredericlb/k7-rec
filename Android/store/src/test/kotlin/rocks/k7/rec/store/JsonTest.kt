package rocks.k7.rec.store

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class JsonTest {
    @Test fun roundTripsNestedValuesWithSortedKeys() {
        val text = """{"b":[1,2.5,"x\n\"y\"",null,true],"a":{"z":0}}"""
        assertEquals("""{"a":{"z":0},"b":[1,2.5,"x\n\"y\"",null,true]}""", Json.write(Json.parse(text)))
    }

    @Test fun readsUnicodeEscapesAndSurrogatePairsAsTheyAre() {
        assertEquals("é♯", Json.parse("\"\\u00e9\\u266f\""))
        assertEquals("😀", Json.parse("\"😀\""))
    }

    @Test fun readsIntegersAsLongAndFractionsAsDouble() {
        assertEquals(listOf(12L, 1.5, -3L, 1000.0), Json.parse("[12,1.5,-3,1e3]"))
    }

    @Test fun refusesWhatIsNotJson() {
        for (bad in listOf("{", "[1,]", "{\"a\" 1}", "tru", "1 2", "\"abc")) assertFailsWith<JsonException>(bad) { Json.parse(bad) }
    }

    @Test fun aMissingOrWrongFieldReadsAsItsZero() {
        val r = Row.parse("""{"s":1,"n":"x","t":[1,"a"]}""")
        assertEquals("", r.string("s"))
        assertEquals(0.0, r.double("n"))
        assertEquals(listOf("a"), r.strings("t"))
        assertEquals(false, r.bool("none"))
    }
}
