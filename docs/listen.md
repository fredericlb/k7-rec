# The listen page

`Web/listen` is a static page that plays one mp3 from the root of the file server the productions are published to
(`docs/app.md`, "Productions"): `listen.k7.rocks/song/a/b/c` plays `a/b/c.mp3` found under the same root. It has no
backend, no build step and no dependency; the folder `site/` is what goes to the server's root.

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

## Docker

`Web/listen/Dockerfile` is nginx (Alpine) with `nginx/default.conf` and the page in `/usr/share/k7/_listen`; the file
server's root is mounted read-only on `/srv/files`, so the page's files and the user's files never share a folder:

```
docker build -t k7-listen Web/listen
docker run -d -p 8080:80 -v /path/to/the/ftp/root:/srv/files:ro k7-listen
```

The container speaks plain HTTP on port 80: TLS and the host name `listen.k7.rocks` are the reverse proxy's. `/healthz`
answers "ok" for the container's health check. Four routes make the whole server: `/song/...` (the page), `/_listen/...`
(its files), `*.mp3` under `/srv/files` (byte ranges, five minutes of cache) and `/healthz`; everything else is a 404.
The image was built and its routes probed (the page, the assets, an mp3 and a range of it, a text file and a climbing
path refused); no reverse proxy or registry is set up.

## Testing

`node --test Web/listen/tests/core.test.mjs` tests the logic with no browser (`core.js`: the path, the peaks, the bars,
the clock, the seek position). `Web/listen/dev-server.py ROOT 8080` serves a folder holding `_listen/` and some mp3 files
with the rewrite and byte ranges, to try the page.

## Only a device can verify

- Safari on iPhone: autoplay rules, the lock screen's controls and the decoding time of a long mp3.
- A real Apache, or the container behind the production host and its certificate.
