# The Android app

`Android/` is a read-only reader of the iPhone's library: songs with chords, lyrics, tabs, sheets, scores and stems.
It does not record, edit or import, and it has no account, no cloud and no server of ours.

## Choices

- **Native Kotlin, Jetpack Compose, Material 3 with the K7 tokens** (dark only, as on iOS). The Swift packages are
  not shared: `RehearsalText` (chords, lyrics, LRC, tablature) is ported to Kotlin with its Swift tests ported
  beside it, so both platforms read a file the same way. minSdk 26, Kotlin 2 and Gradle with a version catalog.
- **The iPhone is the only writer.** The Android database is a mirror rebuilt from the records the iPhone sends,
  so there is no conflict to resolve and no three-way comparison: a record is replaced when its hash differs.
  What the user sets on Android alone (transposition, the guitar or piano switch) is a view setting kept on the
  device and never sent back.
- **Data is the iOS wire model.** A song record is `SongRecord` and a take record is `TakeRecord` of
  `LibrarySync`, as JSON, with the same zero-value decoding (a missing field reads as its zero). Paths in rows are
  relative to the library root, which on Android is the app's private files folder.
- **Three modules.** `text` and `store` are plain Kotlin on the JVM, so their tests run in seconds with
  `./gradlew test` and no device; `app` is the Android application over them. The store reaches SQLite only
  through the `DocStore` interface, which has a fake in memory for the tests.
- **Storage is the platform's SQLite**, one `docs` table keyed by `(coll, id)` holding JSON, like the iOS store, with
  a `ref` column and an index for the lookups that would otherwise read every row: a song's files and takes by its
  id, a recording's moments and markers by its path. A push of a large library (hundreds of songs) is then linear
  in its size, not quadratic. A database made before the column had its keys filled from its own JSON on upgrade.
  No Room: the table has one shape and the store's design is already a document store.
- **JSON is a codec of our own** (`Json.kt`, parse and write with sorted keys), since `org.json` is not on the
  JVM and a library for it would be the one third-party dependency of the store. A field that is missing or of
  another type reads as its zero, as on iOS.
- **Scores are the iOS page, unchanged in logic.** Verovio's JavaScript build, `score.html` and `score.js` are the
  iOS app's own files, copied into the Android assets by Gradle at build time and never held twice. The page
  reaches the app through `window.webkit` on iOS and `window.K7Bridge` on Android. An Android class on the root
  element draws the score in a light colour on the dark ground, which replaces the inversion filter. Playback is
  the MIDI Verovio writes, played by the platform's `MediaPlayer` and its built-in synth; the SONiVOX bank is not
  bundled. The hazard is that synth's quality, which differs per vendor.
- **Stems are mixed by one `AudioTrack`.** The stems are decoded with `MediaCodec` and summed in code, so they
  start and stay together; N players would drift. Separation is not on Android: the stems are files the iPhone sends.
- **Songs' audio, sheets and takes play through Media3** (an AndroidX library; see the library list below).

## Reading a song

- **The views are the iOS ones over the same logic.** Chords (transposed, monospace, scrolled sideways, never
  wrapped), Lyrics (the words, chords left out) and Tab (a `Canvas` staff on the ASCII's column grid, string
  comments at the staff's right, the header folded behind "Show header"). The view switch lists those with
  content first. `SongText` in the `text` module holds the logic the screens call, tested on the JVM.
- **Transposition and the capo note are the reader's.** The shift is kept per song in `SharedPreferences`, folded
  into -5...+6, and moves only what is read; the song's capo comes from its record and is shown, not edited.
- **A file is read by its row's relative path** under the library root, and a path that climbs out of it names
  nothing.
- **Regexes run on two engines.** The JVM needs `UNICODE_CHARACTER_CLASS` for `\s`; Android's ICU engine is
  Unicode-aware already and throws on that flag, so `rx` tries the flag and falls back. A pattern that works in
  the JVM tests can still fail on the phone, so the screens are checked on an emulator too.
- **Sheets are chips in the record's order, the picked one drawn by its extension**: an image (pinch and pan,
  read at 2048 pixels at most), a PDF (`PdfRenderer`, one page open at a time, a column fitted to the width, the zoom
  steps widen it), or a score with its part menu, shift of up to 12 semitones either way and zoom. A sheet whose
  file has not arrived is shown as pending.
- **Chord diagrams are the iPhone's, with the same data.** The guitar fingerings are `App/Resources/ChordsDB/guitar.json`,
  copied into the assets at build time; the lookup (`ChordDiagrams`, ported with its rules: exact quality, slash form,
  bare triad) and the piano voicings are pure Kotlin with tests. Diagrams are hidden until asked for: each chord in
  the sheet is a link that opens its diagram in a dialog, and a screen 600 dp wide or more has a button that keeps every
  chord of the song in a column at the right of the chords, the chord line staying one `Text` so the columns stay put. Guitar or piano is the
  reader's, kept for every song; on the piano a capo moves the chords up by its frets instead of being named.

## Takes

- **Takes are listed newest first and open to their waveform, highlights and markers**, all read only: Android does
  not record, rename, delete, detect or add a marker. A take plays through the same `MediaPlayer` as a song; a
  highlight plays from its start in a loop until it is tapped again, a marker seeks, a tap or a drag on the waveform
  seeks. An unnamed highlight reads "Highlight m:ss" and an unnamed marker "Marker", as on the iPhone.
- **A song with takes shows "Takes (n)"** in its header, which opens the list of that song's takes; a take opened from either list returns to it.

## Info, and what the Receive screen says

- **Info is the fifth view**, read only: title, artist, capo, tags, and for each kind of file whether it is here (a
  file that has not arrived counts as missing, never as an error), the stems and the number of takes. Like the
  others, a view with content comes before an empty one.
- **The Receive screen shows a push as it comes in**: the changes received, the files whole, and the name and
  progress bar of the file arriving, reported by the service every 256 KB, so a long stem is seen to move.
- **Controls are 48 dp at least**, the size Android asks of a target, and a control with no text has a
  description for the screen reader.

## Driving a K7's recording

- **Android records nothing and can start a take on a K7** (`docs/remote.md`). The `remote` module is plain Kotlin on the
  JVM (the state, the event reader, the client over a transport, the pinned HTTPS transport), tested with a K7 in memory;
  the app adds Bonjour discovery (`_k7remote._tcp`), the paired K7s in `SharedPreferences` and the Remote screen.
- **A K7 is trusted by its certificate's fingerprint alone**, taken on the pairing connection, checked by a trust
  manager on every later one, with the host name ignored. A pairing whose connections showed two certificates is refused.
- **The Remote screen shows what the K7 sends**: the clock, the input level, the last seconds as bars, why a take
  rests, the K7's own words when it refuses (a microphone not allowed). The link is a stream read until it fails,
  then reopened every two seconds; a stream that is silent for 40 seconds is taken for dead, since the K7 sends a
  comment every 15. A 401 means the K7 forgot this phone, and asks to pair again.
- **Leaving the screen ends the link, never the take**: the take is the K7's, and the phone brings a copy of it over
  as soon as it stops (and the K7's other takes on a tap): audio resumed after a cut, checked by its digest, then the
  record; the take then shows in Takes with its waveform.

## Finding a song

- **The tags in use are chips above the list** (once each whatever the case, one row that scrolls sideways); picking several keeps the songs that carry every one (`tagged`, tested in the store module).
- **The song list is searchable once it holds more than six songs**: every word typed must be in the title, the
  artist or a tag, whatever the case (`Song.matches`, tested in the store module).

## Playing a song

- **One transport over three sources**: the song, its instrumental, or its four stems mixed. The Mix sheet picks
  the source; a switch carries the position and the playing state over, and a source whose files have not
  arrived is not offered. The files are the ones the iPhone made (`stems/<name>.m4a`, `stems/instrumental.m4a`);
  Android never separates.
- **A single file plays through `MediaPlayer`**, the stems through one `AudioTrack` fed by a worker thread: four
  `MediaCodec` decoders read in step (a song is never held in memory), and `StemMix.sum` weights and adds them,
  clamped to 16 bits, so a mute, a solo or a level takes effect within one 4096-frame block. One track is why
  the stems cannot drift.
- **Transposition moves the sound too**, by the platform's pitch parameter at the original tempo; it is set at
  play time, since setting it on a paused player starts it. The quality is the vendor's, not the Signalsmith shifter's of the iPhone.
- **The sung line is lit and brought to the top** (with the chord line written over it) from the timecodes of the open text (chords when that tab is open, else
  the lyrics), polled ten times a second with the bar; a tap on a timed line seeks one second before it, the
  iPhone's default lead. A take scrolling the song is not built.
- **A playing song keeps playing with the app in the background and the display off**: the first play starts a
  foreground service (type `mediaPlayback`, a notification with Play or Pause) and a media session, so the lock
  screen and a headset's buttons pause and resume it. The song asks for audio focus and pauses, without resuming by
  itself, when a call or another player takes it or when the headphones are unplugged. Leaving the song's screen
  releases the player and stops the service.

## Sync: Android serves, the iPhone pushes

The protocol, the pairing and the push order are in `docs/push.md`. What the Android app decides:

- **Android listens only while the Receive screen is open**, and a foreground service (type `dataSync`, with a
  notification, a high-performance Wi-Fi lock and a wake lock capped at an hour) keeps the process and the radio
  awake while the app is in the background and the display is off. Android stops a sleeping phone's network and
  background servers otherwise, and a push of a library is longer than a minute. Leaving the page stops the server and the service.
- **The `sync` module is plain Kotlin on the JVM** (an HTTP/1.1 server over any `ServerSocket`, the pairing, the
  service), tested over a real loopback socket. TLS, Bonjour (`NsdManager`) and the keystore certificate are
  the app's, and are checked on an emulator.
- **The mirror applies by hash and removes only at a commit**, as `docs/push.md` says; a song shows once its
  record and its texts are in, and its audio, sheets and stems appear as they land.

## Libraries to approve

Besides the platform: AndroidX Compose and Lifecycle, and Media3 (Google, Apache-2.0). Strengths: first-party,
maintained with the OS. Weakness: large, and versions move fast. Nothing else: the server is
a small HTTPS handler on `SSLServerSocket`, JSON is our own codec, QR codes are not used, and there is no YAML
because the iPhone sends parsed records. JUnit 4 and `kotlin-test` are test-only.

## Only a device can verify

- Discovery and the push between a real iPhone and a real Android phone on the same Wi-Fi.
- The synth's rendering of a score, and the Verovio WebView's speed on a low-end phone.
- Gapless, aligned stem mixing on the phone's audio hardware.
