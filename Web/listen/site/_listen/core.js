// The listen page's logic with no DOM: the track named by a URL, the waveform's peaks, and the clock's text.
// A path names a file under the site's root, always an mp3 (docs/listen.md).

/** The track a `/song/a/b/c` path names, or null when it names nothing safe to fetch. */
export function trackOf(pathname) {
  const parts = pathname.split('/').filter((p) => p !== '')
  if (parts.shift() !== 'song' || parts.length === 0) return null
  let segments
  try { segments = parts.map(decodeURIComponent) } catch { return null }
  // eslint-disable-next-line no-control-regex
  if (segments.some((s) => s === '.' || s === '..' || /[\\\u0000-\u001f]/.test(s) || s.includes('/'))) return null
  const name = segments[segments.length - 1]
  const folder = segments.slice(0, -1).join(' / ')
  return { name, folder, url: '/' + segments.map(encodeURIComponent).join('/') + '.mp3' }
}

/** The file of version `n` of a track: `a/b/c v2.mp3` for `/song/a/b/c`, so one address holds every version. */
export function versionUrl(track, n) { return `${track.url.slice(0, -4)}%20v${n}.mp3` }

/** How many versions exist, counted up from 1: `probe(n)` says whether version n is there; the count stops at the first gap. */
export async function countVersions(probe, batch = 8, limit = 200) {
  for (let from = 1; from <= limit; from += batch) {
    const found = await Promise.all(Array.from({ length: batch }, (_, i) => probe(from + i)))
    const gap = found.indexOf(false)
    if (gap >= 0) return from + gap - 1
  }
  return limit
}

/** The version a `?v=2` query picks among `count`; the latest when it names none. */
export function pickVersion(search, count) {
  const n = Number(new URLSearchParams(search).get('v'))
  return Number.isInteger(n) && n >= 1 && n <= count ? n : count
}

/** `bins` peaks in 0...1 over the channels of a decoded file, each the loudest sample of its slice, then levelled. */
export function peaksOf(channels, bins) {
  const out = new Array(bins).fill(0)
  const length = channels.reduce((n, c) => Math.max(n, c.length), 0)
  if (length === 0) return out
  for (const channel of channels) {
    for (let b = 0; b < bins; b++) {
      const from = Math.floor((b * channel.length) / bins), to = Math.max(from + 1, Math.floor(((b + 1) * channel.length) / bins))
      let peak = 0
      for (let i = from; i < to && i < channel.length; i++) peak = Math.max(peak, Math.abs(channel[i]))
      out[b] = Math.max(out[b], peak)
    }
  }
  const top = Math.max(...out)
  // A square root lifts the quiet parts, so a quiet passage still shows as bars.
  return top === 0 ? out : out.map((p) => Math.sqrt(p / top))
}

/** `count` bars from the peaks: each the loudest of the peaks it covers. */
export function barsOf(peaks, count) {
  if (count <= 0 || peaks.length === 0) return []
  return Array.from({ length: count }, (_, i) => {
    const from = Math.floor((i * peaks.length) / count), to = Math.max(from + 1, Math.floor(((i + 1) * peaks.length) / count))
    return Math.max(...peaks.slice(from, to))
  })
}

/** "3:05" or "1:02:09" for a number of seconds; a missing or negative one reads "0:00". */
export function clock(seconds) {
  const s = Number.isFinite(seconds) && seconds > 0 ? Math.floor(seconds) : 0
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60
  return h > 0 ? `${h}:${String(m).padStart(2, '0')}:${String(r).padStart(2, '0')}` : `${m}:${String(r).padStart(2, '0')}`
}

/** The position a pointer at `x` in a well of `width` means, in seconds, clamped to the track. */
export function seekAt(x, width, duration) {
  if (!(width > 0) || !(duration > 0)) return 0
  return Math.min(Math.max(x / width, 0), 1) * duration
}

// The address a comment thread belongs to: the track's page with no query or trailing slash, so every version shares it.
export function commentsPage(origin, pathname) {
  return origin + pathname.replace(/\/+$/, '')
}

// A comment about a moment starts with its time, and the version it was heard on: "1:23 (v2) the bass is loud".
const TIMED = /^\s*\[?(?:(\d{1,2}):(?=\d\d:))?(\d{1,3}):([0-5]\d)(?!\d)\]?(?:\s*\(v(\d+)\))?[\s:–—-]*/

/** The moment a comment's text is about, as { time, version, body }, or null when it does not start with one. */
export function parseTimed(text) {
  const m = TIMED.exec(text)
  if (!m) return null
  const time = Number(m[1] ?? 0) * 3600 + Number(m[2]) * 60 + Number(m[3])
  return { time, version: Number(m[4] ?? 0), body: text.slice(m[0].length).trim() }
}

/** The text to post for a comment at `time` of `version` (0 for a track with no versions). */
export function timedText(time, version, body) {
  return `${clock(time)}${version > 0 ? ` (v${version})` : ''} ${body.trim()}`
}

/** The comments about a moment of `version`, earliest first; one that names no version belongs to all of them. */
export function timedComments(comments, version) {
  return comments
    .filter((c) => !c.delete && !c.pid)
    .flatMap((c) => { const t = parseTimed(c.orig ?? ''); return t && t.body ? [{ ...t, id: c.id, name: c.user?.name ?? '' }] : [] })
    .filter((t) => t.version === 0 || t.version === version)
    .sort((a, b) => a.time - b.time)
}
