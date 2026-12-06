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
```

The state is `{state: idle|recording|paused, elapsed, level, songId, songTitle, pauseCause: user|inputLost|interrupted|null,
failure, takeId, samples, windowStart, moments, controller, seq}`: `level` is 0 to 1 on the K7's decibel scale, `samples` the last
seconds of the take levelled 0 to 1 with `windowStart` the take time at its left edge, `moments` how many the detector
has found, `controller` the name of the phone that started the running take, and `seq` the number of the event.
`422 start_failed` carries the K7's own words (the microphone is refused, the input did not open).

## What the person on the K7 sees

- **Nothing starts in silence.** Every order is announced to the app with the phone's name before it runs, and the K7
  shows "Recording started from <name>" for as long as the take runs, beside the system's microphone indicator.
- **Controllers are listed in Settings and can be revoked** one by one or all at once; a revoked phone's next call is a 401.
- **A take belongs to the K7.** If the link drops, the take goes on; the phone reconnects and reads the state again.

## Not here

The take's file and records reach the phone by the library's own channel (`docs/push.md`), not by this one; listening
to the input live is not offered; the metronome and the detection of moments are for the K7's own screen.

## Only a device can verify

- The Local Network prompt on the iPhone, Bonjour across a real router, and the data-protection Keychain on a phone (the
  certificate and key were made and used with the macOS Keychain, and the K7 app's own is not tried yet).
- A key and certificate kept across launches, Mac Catalyst, and a client whose pinned fingerprint is wrong.
- A take that goes on with the K7's screen locked, and a call that interrupts it, with the phone watching.
