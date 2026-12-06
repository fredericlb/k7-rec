# k7-rec

K7 REC, a native iPhone, iPad and Mac app (SwiftUI, iOS 26, Mac Catalyst) extracted from k7's rehearsal part: a song list with chords, lyrics,
tabs and sheets, and a recorder with moments and markers. No account, no server of ours: songs and takes
sync through the user's iCloud (`docs/sync.md`), on the iPhone and the Mac (`docs/mac.md`). Songs come from imported files (a song
folder or an audio file), and an FTPS or SFTP server.

```
App/        the app: project.yml (XcodeGen), SwiftUI sources, tests
Packages/   RehearsalText (chords, lyrics, tablature), RehearsalAudio (recorder, player, moments),
            RehearsalStore (SQLite documents, song folders), RehearsalStems (stem separation and a mixing player), RehearsalFTP (an FTPS client), RehearsalSFTP (an SFTP client over Citadel), RehearsalPush (the push to an Android phone), RehearsalRemote (a phone drives a recording on this K7)
Android/    the read-only Android reader (docs/android.md): Gradle, Kotlin, Compose; `./gradlew test` for text and store
docs/       one page per zone: app, audio, stems, store, text, sync, server, mac, score, android, push, remote — choices, not mechanism
```

## Build

```
cd App && ./fetch-model.sh            # the stem model, bundled in the app (docs/stems.md); once
xcodegen generate                      # the .xcodeproj is generated and ignored
xcodebuild -project K7Rec.xcodeproj -scheme K7Rec \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
(cd Packages/RehearsalText && swift test)   # same for RehearsalAudio, RehearsalStems, RehearsalStore, RehearsalFTP and RehearsalSFTP
xcodebuild -project K7Rec.xcodeproj -scheme K7Rec -destination 'platform=macOS,variant=Mac Catalyst' build
./dev-mac.sh                           # the Mac app, rebuilt and relaunched on every save (docs/mac.md)
```

The Android reader (`docs/android.md`) builds with the Android SDK and a JDK 21; `local.properties` names the SDK:

```
cd Android
./gradlew test                  # the text, store and sync modules, on the JVM
./gradlew :app:assembleDebug    # the app; its debug build seeds a sample song, a release build never does
```

Third-party code: GRDB and Yams (MIT), and the guitar chord data of `@tombatossals/chords-db`
(MIT, in `App/Resources/ChordsDB`), Verovio's JavaScript build (LGPL-3.0) and the SONiVOX General MIDI
bank (Apache-2.0) for scores (in `App/Resources/Score`). Everything else is Apple's frameworks.

## Provenance

The packages port code of the k7 repository. The paths the docs and comments name under
`packages/…` and `apps/k7/…` (for example `packages/lyrics/src/chords.ts`) are that repository's, kept
so a behaviour can be compared with its original; they do not exist here.
