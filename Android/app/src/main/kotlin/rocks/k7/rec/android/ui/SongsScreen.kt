// SongsScreen.kt: the song list, favourites first; read only, so a row opens a song and nothing edits it.
package rocks.k7.rec.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import rocks.k7.rec.store.Song
import rocks.k7.rec.store.allTags
import rocks.k7.rec.store.tagged

@Composable
fun SongsScreen(songs: List<Song>, onTakes: () -> Unit, onRemote: () -> Unit, onReceive: () -> Unit, onOpen: (Song) -> Unit) {
    Column(Modifier.fillMaxSize().background(K7.ground).safeDrawingPadding()) {
        Row(Modifier.fillMaxWidth().padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("Songs", color = K7.text, style = MaterialTheme.typography.headlineMedium, modifier = Modifier.weight(1f))
            Text("Takes", color = K7.accentSoft, modifier = Modifier.clickable(onClick = onTakes).defaultMinSize(minHeight = 48.dp).wrapContentHeight(Alignment.CenterVertically).padding(horizontal = 8.dp))
            Text("Remote", color = K7.accentSoft, modifier = Modifier.clickable(onClick = onRemote).defaultMinSize(minHeight = 48.dp).wrapContentHeight(Alignment.CenterVertically).padding(horizontal = 8.dp))
            Text("Receive", color = K7.accentSoft, modifier = Modifier.clickable(onClick = onReceive).defaultMinSize(minHeight = 48.dp).wrapContentHeight(Alignment.CenterVertically).padding(horizontal = 8.dp))
        }
        var query by androidx.compose.runtime.saveable.rememberSaveable { androidx.compose.runtime.mutableStateOf("") }
        if (songs.size > 6) androidx.compose.foundation.text.BasicTextField(
            value = query, onValueChange = { query = it }, singleLine = true,
            textStyle = androidx.compose.ui.text.TextStyle(color = K7.text),
            cursorBrush = androidx.compose.ui.graphics.SolidColor(K7.accent),
            decorationBox = { inner ->
                Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp).clip(RoundedCornerShape(18.dp)).background(K7.surfaceCard).padding(horizontal = 16.dp, vertical = 12.dp)) {
                    if (query.isEmpty()) Text("Search songs, artists, tags", color = K7.textTertiary)
                    inner()
                }
            },
        )
        var picked by androidx.compose.runtime.saveable.rememberSaveable { androidx.compose.runtime.mutableStateOf(emptyList<String>()) }
        val tags = songs.allTags()
        // A tag no song holds any more is dropped from the pick.
        val active = picked.filter { p -> tags.any { it.equals(p, ignoreCase = true) } }.toSet()
        if (tags.isNotEmpty()) TagBar(tags, active) { tag ->
            picked = if (active.any { it.equals(tag, ignoreCase = true) }) active.filterNot { it.equals(tag, ignoreCase = true) } else active.toList() + tag
        }
        val shown = songs.tagged(active).filter { it.matches(query) }
        if (songs.isEmpty()) {
            Text(
                "No songs yet. Send them from K7 REC on your iPhone (Settings, Send to Android).",
                color = K7.textSecondary, modifier = Modifier.padding(horizontal = 16.dp),
            )
        } else {
            LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                items(shown, key = { it.id }) { SongRow(it) { onOpen(it) } }
            }
        }
    }
}

/** The tags in use as chips, one row that scrolls sideways; a picked chip is filled. */
@Composable
private fun TagBar(tags: List<String>, picked: Set<String>, toggle: (String) -> Unit) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        for (tag in tags) {
            val on = picked.any { it.equals(tag, ignoreCase = true) }
            Text(
                tag, color = if (on) K7.onAccent else K7.text,
                modifier = Modifier.clip(RoundedCornerShape(50)).background(if (on) K7.accent else K7.surfaceCard)
                    .clickable(onClick = { toggle(tag) }).defaultMinSize(minHeight = 48.dp).wrapContentHeight(Alignment.CenterVertically).padding(horizontal = 16.dp),
            )
        }
    }
}

@Composable
private fun SongRow(song: Song, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(K7.surfaceCard).clickable(onClick = onClick).padding(16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(song.title.ifEmpty { "Untitled" }, color = K7.text)
            if (song.artist.isNotEmpty()) Text(song.artist, color = K7.textSecondary)
        }
        if (song.favorite) Icon(Icons.Filled.Star, contentDescription = "Favourite", tint = K7.accent)
    }
}
