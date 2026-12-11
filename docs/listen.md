# The listen page

`Web/listen` is a static page that plays one mp3 from the root of the file server the productions are published to
(`docs/app.md`, "Productions"): `play.k7.rocks/song/a/b/c` plays `a/b/c.mp3` found under the same root. The page is
static, with no build step and no library; the folder `site/` is what goes to the server's root. Its one companion is
an optional comment service.

## Choices

- **The URL is the file's path under the root, and the extension is always mp3.** `/song/band/live/intro` fetches
  `/band/live/intro.mp3` from the same origin, so the page and the files share one host and need no CORS. The last
  segment is the title and the folders before it the subtitle.
- **The server only rewrites `/song/...` to one page.** `site/.htaccess` does it for Apache, `nginx/default.conf` for
  nginx; the page and its assets sit in `/_listen/`, with absolute URLs, so the rewrite changes no relative path.
  The hazard is a server that lists folders or serves the whole root: both configs turn listings off, and the nginx one
  serves only mp3 files from the root, so the rest of an FTP root (lists, notes, anything else) answers 404.
- **A path that climbs out is refused before any fetch**: `..`, `.`, an encoded slash or backslash, a control
  character, a malformed escape or an empty path read "Nothing to listen to here". Only same-origin `.mp3` URLs are
  ever built, and the files are the ones the server already serves.
- **One address holds every version.** `/song/a/b/c` first asks (HEAD) whether `a/b/c v1.mp3`, `v2`, … exist, counting
  up to the first gap; with at least one, the page plays the latest and shows a chip per version, and `?v=2` links to
  one (the address bar follows the chip). Without any it plays `a/b/c.mp3`, as a song. Switching keeps playing, to
  compare. A gap ends the count, since versions are sent oldest first and never skipped. Nothing lists the folder, so
  no other file name leaks; the cost is the probes, which show as 404 in the console.
- **The waveform is drawn from the file itself.** The page decodes the mp3 once in the browser (Web Audio), keeps 1200
  peaks (the loudest sample of each slice, levelled, then square-rooted so quiet passages show), and draws bars of 3 px
  every 5 px as the app does; played bars are full, the rest dimmed, with a white playhead. A file over 80 MB is not
  decoded, and the page then shows a flat bar that still seeks.
- **Playing is the browser's `<audio>` element**, which streams with byte ranges, so the sound starts before the file
  is whole; the waveform and the sound are two reads of one file, the second from the cache.
- **Seeking is a tap or a drag on the waveform.** A drag moves a marker and seeks when released, so the sound does not
  stutter; the keyboard seeks by 5 s with the arrows, 30 s with Page Up and Down, and Space plays or pauses. The media
  keys and the lock screen work through the Media Session API.
- **Download is the file itself**, a link with the `download` attribute named "<title>.mp3", so nothing is re-encoded.
- **The look is the app's**: the design system's "rec" tokens (ground, orange accent, glass card, 24 px radius, the
  dark well and its hairline, the cassette logo), the two glows and two wave lines at the bottom, drifting slowly (still
  with `prefers-reduced-motion`). The icons are drawn as SVG, never emoji. The page is dark only and asks search engines
  not to index it.
- **A missing file says so** ("This track could not be found.") and hides Download; a browser that refuses to start
  the sound says that.

## Comments

- **Comments are Remark42's** (MIT, one container, its own file database), at `/comments` on the page's host, so the
  page stays static and no listener's visit or track address goes to a third party. The page asks `/comments/ping` and
  shows the player alone where nothing answers, or where the address plays no file.
- **One thread per track**, keyed by the page's address without `?v=`, so every version shares it. A renamed
  production gets a new address and therefore an empty thread.
- **A comment about a moment is an ordinary comment that starts with its time**, as in "1:23 (v2) the bass is loud",
  so it lives in the same thread and can be typed in the widget too. "Comment at this moment" under the player posts
  one at the playhead through Remark42's API; each shows as a dot under the waveform and a line in a list, and a tap
  seeks there and plays. A moment shows on the version it names, or on every version when it names none; replies stay
  in the thread only.
- **Listeners comment under any name, with no account.** The hazard is that anyone who knows a track's address can
  write there, and an anonymous name proves nothing: two people can take the same one, so it is never made an admin.
  Moderation needs an admin set in the service's configuration (an OAuth login or `ADMIN_PASSWD`).

## Docker

`Web/listen/Dockerfile` is nginx (Alpine) with `nginx/nginx.conf`, `nginx/default.conf` and the page in
`/usr/share/k7/_listen`; the file server's root is mounted read-only on `/srv/files`, so the page's files and the
user's files never share a folder:

```
docker build -t k7-listen Web/listen
docker run -d -p 8080:8080 -v /path/to/the/ftp/root:/srv/files:ro k7-listen
```

- **The container speaks plain HTTP on port 8080**: TLS and the host name are the reverse proxy's. `/healthz` answers
  "ok" for the container's health check. Four routes make the whole server: `/song/...` (the page), `/_listen/...`
  (its files), `*.mp3` under `/srv/files` (byte ranges, five minutes of cache) and `/healthz`; everything else is a 404.
- **It runs read-only with one capability to read.** The pid and the temporary files are in `/tmp` (a tmpfs), the
  workers stay root, and `cap_drop: ALL` with `DAC_READ_SEARCH` (read files another user owns) and `SETGID` (nginx's
  `initgroups`) is enough; a worker run as `nginx` could not read a private folder, and `user root` without `SETGID`
  fails at start.

## On the server

The stack `priv/sftp` of the home server (`docs/server.md` is the client side) holds a `listen` service built from
`priv/sftp/listen` (a copy of `Web/listen` without tests), served by Traefik on `https://play.k7.rocks` with the
`*.k7.rocks` certificate and an `X-Robots-Tag: noindex` header.

- **The URL is `play.k7.rocks/song/<account>/<path>`**: the container reads the SFTP volume's `home` folder, so the
  account name is the first segment, and `/data/home/<account>/<path>.mp3` is what plays. A published production
  (`docs/app.md`) is at `/data/home/<account>/Productions/<name> v<n>.<ext>`, so its versions play, when they are mp3,
  at the one address `/song/<account>/Productions/<name>`.
- **Every mp3 in every home is public to whoever knows its path**, since the homes are private to the SFTP accounts
  but not to this page; the other files answer 404 and no folder is listed.
- **The `remark42` service takes `/comments` of the same host**: Traefik strips the prefix, `REMARK_URL` carries it,
  `SITE` is `k7`, the image is pinned, its signing `SECRET` is in `comments.env` (not in git) and its data, with daily
  backups, in the `comments` volume.
- **The service is on Traefik's network only**, not on the SFTP stack's isolated one, and mounts the volume read-only.
  Traefik skips a container until its health check passes, so a new container answers 404 for about a minute.

## Testing

`node --test Web/listen/tests/core.test.mjs` tests the logic with no browser (`core.js`: the path, the peaks, the bars,
the clock, the seek position, the versions). `Web/listen/dev-server.py ROOT 8080` serves a folder holding `_listen/` and some mp3 files
with the rewrite and byte ranges, to try the page.

## Only a device can verify

- Safari on iPhone: autoplay rules, the lock screen's controls and the decoding time of a long mp3.
- A real Apache; Safari on iPhone against `play.k7.rocks`; a published production played from the SFTP stack once it
  runs (it was probed with a planted mp3 in a private home, which was removed).
