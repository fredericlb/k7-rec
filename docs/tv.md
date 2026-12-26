# Apple TV (prototype)

The TV is a screen to read and play songs from: a list, then one song's chords or lyrics following its playback.
`TV/` holds the app (target `K7TV`), `Packages/RehearsalReceive` the receiver, tested on the Mac against the iPhone's
own pusher.

## Choices

- **The TV app has the iPhone app's bundle id** (`rocks.k7.rec`): one App Store record and one TestFlight, a platform
  beside the others.
- **The TV takes the Android side of the push** (`docs/push.md`): same service name, pairing and requests, so the
  iPhone sends to it from the same Settings card, beside a paired Android phone.
- **tvOS has no iCloud Drive**, so `docs/sync.md` does not reach it; the push is how songs arrive.
- **The library lives in Caches**, the only room tvOS gives for files. The system may purge it; the manifest then
  leaves out what is gone, and the next send brings it back.
- **No database.** The song list is read from the pushed records, which hold the song row and its file rows.
- **A song is pages of two columns, not a scroll**: a room reads from far, and the lines ahead stay in sight. The page
  follows the sung line, left and right on the remote turn it, and one long line shrinks the whole sheet so chords
  stay over their words.
- **It listens only while the Receive tab is shown**, as Android does with its Receive screen.
- **Not on the TV:** recording, import, editing, stems mixing, sheets, tab files and tablature, scores, training,
  transposition.

## Only a device can verify

- Bonjour and the local network prompt between an iPhone and an Apple TV.
- The Keychain identity, a large push, sound, and reading distance.
