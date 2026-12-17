package local.wecker

import android.content.Context

/** Sprüche zum Abtippen (res/raw/sprueche.txt, eine Kopie der Liste im Hauptordner). */
object Spruch {
    fun alle(ctx: Context): List<String> =
        runCatching { ctx.resources.openRawResource(R.raw.sprueche).bufferedReader(Charsets.UTF_8).readLines() }
            .getOrDefault(emptyList())
            .map { it.trim() }.filter { it.isNotEmpty() && !it.startsWith("#") }
            .ifEmpty { listOf("Ich stehe jetzt auf, weil mein Tag mir gehört.") }

    /** Tippfehler zählen, Autokorrektur nicht: typografische Zeichen und Leerraum vereinheitlichen. */
    fun normal(s: String): String {
        var t = java.text.Normalizer.normalize(s, java.text.Normalizer.Form.NFC)
        for ((a, b) in listOf("’‘‚`´" to "'", "„“”«»" to "\"", "–—" to "-", "…" to "...")) a.forEach { t = t.replace(it.toString(), b) }
        return t.trim().split(Regex("\\s+")).joinToString(" ")
    }

    fun ok(soll: String, ist: String) = soll.isNotEmpty() && normal(soll) == normal(ist)

    fun fehler(soll: String, ist: String): String {
        val a = normal(soll); val b = normal(ist)
        var n = 0
        while (n < minOf(a.length, b.length) && a[n] == b[n]) n++
        return if (n > 0) "Noch nicht ganz. Die ersten $n Zeichen stimmen." else "Noch nicht ganz. Schon der Anfang weicht ab."
    }
}
