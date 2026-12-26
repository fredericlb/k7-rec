# Push to Android and Apple TV

The iPhone sends its library to the Android app over the local network. `docs/android.md` says why the
Android side is the server; this page is the protocol both sides keep.

## Choices

- **The iPhone keeps every receiver it paired**, each known by its certificate and sent to on its own; pairing the
  same one again replaces it. The Apple TV app is such a receiver (`docs/tv.md`): where this page says Android, it
  serves the same requests.
- **Android keeps its port between Receive sessions** (saved the first time, replaced only when taken), and the
  iPhone keeps the host and port it paired on. A phone paired through Bonjour is also kept by its service name, and
  its address is looked up again at each send; one typed by hand keeps the address typed.
- **HTTPS only, one self-signed certificate per Android install.** Its SHA-256 fingerprint (of the DER
  certificate) is what the iPhone pins; no other check is made of the name or the chain.
- **Discovery is Bonjour**: the service type `_k7rec._tcp`, the instance named for the device, TXT `fp` the first
  16 hex characters of the fingerprint, as a hint to show. A host and port typed by hand is the fallback, for a
  network that blocks multicast and for the emulator.
- **Pairing binds a code to the certificate.** Android shows a 6-digit code while its Receive screen is open.
  `POST /pair` carries `{"proof": hex(HMAC-SHA256(key = the code's ASCII bytes, message = the 32 fingerprint
  bytes the iPhone saw))}`. A man in the middle shows another certificate, so his fingerprint is not Android's and
  the proof fails without the code. Five wrong proofs lock the code; a code works once. The answer is
  `{"token": 64 hex characters}`, which the iPhone keeps in its Keychain beside the fingerprint.
- **The code is short, so a man in the middle who relays the pairing can learn it.** The proof he sees is
  checkable against 10^6 codes offline; with the code he can pair himself and the iPhone's own pairing then fails.
  The Android screen counts paired iPhones, so an extra one shows, and "Forget paired iPhones" clears them. A
  stronger exchange (a password-authenticated key agreement) would need a library, so none is used.
- **Every other request carries `Authorization: Bearer <token>`.** A request without it, or with a token that was
  forgotten, is a 401.
- **A push is a diff, sent in this order**: `GET /manifest`; the records that differ; the small files (texts and
  sheets, up to 1 MiB); the large ones (audio, stems); `POST /commit`. A song shows on Android once its record and
  its texts are in, and its audio arrives after.
- **Records are the iPhone's own JSON** (`song-<id>.json`, `take-<id>.json`, the bytes `LibrarySync` writes), hashed
  as received. `PUT /records/<name>` answers 204, or 422 when the record does not decode, with nothing changed.
- **Files are `PUT /files/<path>`** with `X-Sha256` and a `Content-Length` (never chunked). A path is relative
  to the library, begins with `Songs/` or `Takes/`, and has no `..`, no empty part and no backslash. The body is
  written beside the target as `<path>.part` and moved into place only when its hash matches. A transfer cut off
  keeps its `.part`; the manifest lists it under `partial` with its size, and the next `PUT` of the same file
  carries `Content-Range: bytes <from>-<last>/<total>` to continue.
- **Absence deletes only at a commit.** `POST /commit` names every record and file the iPhone holds; Android
  removes the rest, and a push that did not reach the commit removes nothing.
- **The iPhone hashes a file again only when its size or modification time changed.**
- **Two path bases.** A file travels under its path from the library root (`Songs/<folder>/lyrics.txt`,
  `Takes/<name>.m4a`), while a record names it from its own folder: a song file's `path` is relative to `Songs/`
  and a take's `audioPath` is a file name under `Takes/`. Android joins them when it reads.
- **Paths are NFC.** A disk may keep a decomposed name (`u` and a combining grave); the iPhone sends it precomposed
  and Android keeps it precomposed, as the records spell their paths.
- **An empty or unopened library is never pushed**: the commit would empty the phone.
- **The model and the database are never sent** (`docs/sync.md`): only `Records/`, `Songs/` and `Takes/`.

## Wire summary

```
POST /pair      {"proof": hex}                       -> {"token": hex}
GET  /manifest                                       -> {"records": {name: hash}, "files": {path: {"size": n, "hash": hex}},
                                                         "partial": {path: size}}
PUT  /records/<name>   (record bytes)                -> 204 | 422
PUT  /files/<path>     X-Sha256, [Content-Range]    -> 204 | 409 (hash differs) | 400 (path)
POST /commit    {"records": [name], "files": [path]} -> {"removedRecords": [name], "removedFiles": n}
```

A record's hash is the SHA-256 of its bytes in lower-case hex.

## Test vector, checked on both platforms

Code `123456` and the fingerprint bytes `00 01 02 ... 1f` give the proof
`c20c6fe6afbb0d44764b3f820d38ccc80aa76058e6651c73698c7cc4c167b57a`.

## Android's key

The certificate is made by the Android keystore, which keeps its key (EC P-256). The key allows the `NONE`
digest as well as SHA-2, because the TLS stack hands the keystore a finished digest to sign and a key limited to
SHA-2 refuses it: the handshake then fails with `INCOMPATIBLE_DIGEST`.

## A VPN on the Android device

A tunnel that takes every route (WireGuard with `AllowedIPs = 0.0.0.0/0`, say) sends the device's replies to the local
network into the tunnel: the iPhone sees the device by Bonjour and a ping answers, yet no TCP connection completes,
and a pairing waits for ever. The device's own routing table shows it (a route to a LAN address goes through the tunnel
interface), and its server answers at once through `adb`. The Android app says when a VPN is the default network and
what to do (exclude K7 REC from the VPN, or turn it off); the iPhone ends a pairing that gets no answer in eight
seconds (the resolution) or twelve (the request) and names the same cause.

## What the iPhone says when it fails

A pin that does not match (the delegate cancels the challenge) is "not the phone that was paired"; a connection that
cannot be made is "could not be reached, is its Receive screen open?"; a token the phone no longer knows forgets the
pairing and asks to pair again. Mixing the first two up sends a person to repair a pairing that is fine.

## Only a device can verify

- Bonjour across a real router, and a router that isolates clients.
- Android keeping its server alive with the screen on, and the Local Network prompt on the iPhone.
- A large stem over Wi-Fi, cut off and resumed.
