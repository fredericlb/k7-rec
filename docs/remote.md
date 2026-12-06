# Remote control of a K7 by Android

An Android phone drives a recording that a K7 (iPhone, iPad or Mac) makes: the microphone, the file and the take stay on
the K7, the phone shows the state and sends the orders. `docs/push.md` is the other direction (the iPhone sends its
library to Android); here the K7 is the server. `Packages/RehearsalRemote` is the part that needs no network or
Keychain (bytes, pairing, routes, the certificate's DER), tested on the Mac with a fake recorder; the app puts the
sockets, the Keychain and the real recorder behind it.

## Choices

- **The K7 listens, Android is the client.** `NWListener` on the K7 with TLS; the phone finds it by Bonjour
  (`_k7remote._tcp`) or by a typed address, as in `docs/push.md`. The listener runs only while "Remote control" is on in
  Settings, off by default, and only while the app is open: iOS suspends a closed app, and a take cannot be started
  from nothing, since the microphone opens only for an app in front.
- **HTTPS with a self-signed certificate the K7 makes once and keeps**, pinned by its SHA-256 fingerprint on the phone,
  with the pairing proof of `docs/push.md` (an HMAC of the fingerprint by the code the K7 shows; five wrong proofs lock
  the code, a code works once). A controller's token is kept as its hash, in the Keychain, with the phone's name.
- **The certificate is built by hand, since Apple has no public call that makes one.** A P-256 key in the Keychain; a
  minimal X.509 v3 in DER (`CertificateBuilder`: version, a positive serial, ecdsa-with-SHA256, one `CN`, twenty years,
  the public key's SPKI) signed by the key; the certificate added to the Keychain beside the key. OpenSSL reads it, and
  Android's `X509Certificate` reads it and reports `SHA256withECDSA`.
- **The identity is the one whose certificate bytes are ours.** The Keychain's identities are listed and compared by
  certificate data. A lookup by label alone returned the first identity of the login keychain, the developer's own
  signing identity, so the server presented it and a macOS prompt asked to use its private key: the hazard is a K7 that
  serves someone else's certificate and asks for their key.
- **State flows as server-sent events** (`text/event-stream`), read line by line with the platform's
  `HttpsURLConnection`, no library: the first event arrived in 80 ms and one came every 100 ms. A state is sent when it
  differs from the last one sent, and a comment (`:`) every 15 seconds on a quiet link.
- **The identity is made once and kept**: the key and the certificate stay in the Keychain, readable after the first
  unlock so a locked K7 still answers a phone that reconnects, and the same bytes serve every launch. The listener
  keeps its port between launches, as Android's receiver does, and the controllers' token hashes sit in the Keychain,
  so a phone paired once stays paired across restarts of the app.
- **The switch is off by default and remembered.** While it is on, the app keeps the display awake and the code is
  shown in Settings; the microphone's permission is the K7's own and its prompt appears on the K7 the first time a
  take is started, which only a person at the K7 can answer.
- **Orders are `POST` calls**, one connection each, with a JSON body of a few bytes (64 KB at most; no chunked body).

## Routes

Every route but `/pair` carries `Authorization: Bearer <token>`; without it, or with a token the K7 does not know, the
answer is 401. Errors are `{"error": code, "message": words to show}`.

```
POST /pair             {"proof": hex, "name": "Pixel"}   -> {"token": hex}                         | 401
GET  /remote/state                                       -> state
GET  /remote/songs                                       -> [{"id", "title", "artist"}]
GET  /remote/events                                      -> text/event-stream of `state` events
POST /remote/record    {"songId": "..."} (optional)      -> state | 409 already_recording | 422 start_failed
POST /remote/pause                                       -> state | 409 not_recording
POST /remote/resume                                      -> state | 409 not_recording
POST /remote/stop                                        -> state, with `takeId` of the saved take | 409 not_recording
GET  /remote/takes                                       -> [{id, title, songId, createdAt, duration, audioName, size}], newest first
GET  /remote/takes/<id>                                  -> the take's record, the bytes `take-<id>.json` holds (docs/push.md)
GET  /remote/takes/<id>/audio    [Range: bytes=a-]       -> the take's own audio, 200 or 206, | 416 | 404
```

The state is `{state: idle|recording|paused, elapsed, level, songId, songTitle, pauseCause: user|inputLost|interrupted|null,
failure, takeId, samples, windowStart, moments, controller, seq}`: `level` is 0 to 1 on the K7's decibel scale, `samples` the last
seconds of the take levelled 0 to 1 with `windowStart` the take time at its left edge, `moments` how many the detector
has found, `controller` the name of the phone that started the running take, and `seq` the number of the event.
`422 start_failed` carries the K7's own words (the microphone is refused, the input did not open).

## When the link or the K7 misbehaves

- **A take outlives its link.** Switching Remote control off, or a lost connection, closes the connections and nothing
  else: the take goes on, and the phone, which retries every two seconds, reads the state again when the K7 answers (a
  take of 47 seconds, cut after 10, was found at 0:47 and stopped from the phone). The listener keeps its port, so
  the phone's saved address stays good; coming back to the front restarts a listener that iOS closed.
- **The phone says what it last saw**, not what is now, while it is cut off, and grays its buttons.
- **A refused microphone is the K7's words**: the phone shows "The microphone is not allowed." and the K7 shows its own
  alert. The first take on a K7 may wait for a person to allow the microphone there, so an order may wait up to a minute.
- **A stranger on the network cannot fill the K7**: at most sixteen connections, and a connection with no order and no
  stream that is silent for 30 seconds is closed.

## What the person on the K7 sees

- **Nothing starts in silence.** Every order is announced to the app with the phone's name before it runs, and the K7
  shows "Recording started from <name>" for as long as the take runs, beside the system's microphone indicator.
- **Controllers are listed in Settings and can be revoked** one by one or all at once; a revoked phone's next call is a 401.
- **A take belongs to the K7.** If the link drops, the take goes on; the phone reconnects and reads the state again.

## A take reaches the phone by the same channel

- **The phone asks for a take by its id, never by a path**: the record, then the file, which is the take's own audio and
  nothing else (an id with a slash in it, or a take with no file, is a 404). The file comes with the SHA-256 of the WHOLE
  file (`X-Sha256`) and its size (`X-File-Size`), also on a `206`, so a copy resumed after a cut is checked against the
  K7's file and not against the tail it was sent.
- **The file is sent in 256 KB blocks**, each after the last has gone, so a long take is never held whole on the K7.
- **The phone brings the audio first and the record after**, so a take shows only once its sound is here; the audio is
  written beside its place as `<name>.part`, moved only when its hash is the K7's, and a part that does not check out
  is dropped and the take fetched again from the start once. The record's `audioPath` must be one name, with no `/`.
- **A take is brought at once when the phone stops it**, and the K7's other takes when the person asks (the newest
  twenty this phone does not hold). Takes fetched this way are in the phone's library like any: `docs/push.md`'s
  commit of another library removes what it does not name, as it does for a push from the same K7.

## Not here

Listening to the input live is not offered; the metronome and the detection of moments are for the K7's own screen.

## What a run of the real app showed

On the iPad simulator, driven by a script that speaks the protocol: pairing by the code and fingerprint, the 401s of a
missing and a wrong token, the song list, a take started for a song (the banner "Recording started from <name>" on
the K7, the rec button tinted by the level, elapsed time and level moving, 150 live samples), a second start refused
with 409, pause and resume, an event stream at 10 events a second, and a stop that returned the saved take's id and
opened its page on the K7. A restart of the app kept the switch, the port, the certificate and the paired phone.
The stop's id comes back from the stop itself: the Takes tab clears the app's "stopped take" as soon as it has opened it.

The Android client against that same app (later, with takes): paired by address from an emulator (the simulator's listener on the Mac), a
song chosen from the K7's list, a take started (the K7's banner names the phone), the clock, level and live bars
moving on the phone, pause, resume and stop, and, after the stop, the take fetched to the phone (a file `take-<id>.m4a` in its Takes folder, listed in its Takes with its length and its waveform), then the K7's earlier takes on a request. The pinned trust manager and the
pairing proof ran for real; a wrong fingerprint's refusal is covered by `docs/push.md`'s tests of the same code.

## Only a device can verify

- The Local Network prompt on an iPhone, Bonjour across a real router, and the Keychain of a real phone with the screen
  locked (the simulator's was used).
- Mac Catalyst, and a real phone and K7 on one Wi-Fi (Bonjour discovery was not tried: the emulator and the simulator
  share no multicast).
- A take that goes on with the K7's screen locked, and a call or a lost input that interrupts it with the phone
  watching (the causes are mapped and drawn, and tested as data, not as a call).
- A listener that iOS closed while the app was away, which `ensureRunning` restarts when it comes back.
