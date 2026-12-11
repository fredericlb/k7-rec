// The listen page: the track a /song/... URL names, played with a waveform to seek on and a link to download it.
// Peaks come from decoding the file once; a file too big to decode plays with a bare bar (docs/listen.md).
import { showComments } from '/_listen/comments.js'
import { barsOf, clock, countVersions, peaksOf, pickVersion, seekAt, trackOf, versionUrl } from '/_listen/core.js'

const $ = (id) => document.getElementById(id)
const track = trackOf(location.pathname)
const MAX_DECODE_BYTES = 80 * 1024 * 1024
const BAR_PITCH = 5, BAR_WIDTH = 3

drawBackdrop()
if (!track) {
  $('missing').hidden = false
  $('missing-note').textContent = 'The address does not name a track.'
  document.title = 'Not found · K7 REC'
} else {
  // A track with versions is named by one address; its latest version plays unless `?v=n` picks another (docs/listen.md).
  const probe = (n) => fetch(versionUrl(track, n), { method: 'HEAD' }).then((r) => r.ok, () => false)
  countVersions(probe).then(async (count) => {
    const version = start(track, count)
    // No thread under an address that plays nothing.
    if (count > 0 || await fetch(track.url, { method: 'HEAD' }).then((r) => r.ok, () => false)) showComments(track.name, $('audio'), version)
  })
}

function start(t, count) {
  const audio = $('audio'), well = $('well'), wave = $('wave'), play = $('play')
  let peaks = null, duration = 0, dragging = false
  $('player').hidden = false
  $('title').textContent = t.name
  $('folder').textContent = t.folder
  document.title = `${t.name} · K7 REC`
  let version = count > 0 ? pickVersion(location.search, count) : 0, token = 0

  const fail = (text, gone = false) => { if (gone) $('download').hidden = true; $('notice').textContent = text; $('notice').hidden = false; $('loading').hidden = true; play.disabled = true }
  const position = () => (dragging ? dragging.time : audio.currentTime)
  const setDuration = () => {
    duration = Number.isFinite(audio.duration) ? audio.duration : duration
    $('total').textContent = clock(duration)
    well.setAttribute('aria-valuemax', String(Math.floor(duration)))
  }
  const refresh = () => {
    const now = position()
    $('now').textContent = clock(now)
    well.setAttribute('aria-valuenow', String(Math.floor(now)))
    well.setAttribute('aria-valuetext', `${clock(now)} of ${clock(duration)}`)
    draw()
  }

  function draw() {
    const dpr = window.devicePixelRatio || 1, w = well.clientWidth, h = well.clientHeight
    if (wave.width !== Math.round(w * dpr) || wave.height !== Math.round(h * dpr)) { wave.width = Math.round(w * dpr); wave.height = Math.round(h * dpr) }
    const ctx = wave.getContext('2d')
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0)
    ctx.clearRect(0, 0, w, h)
    const fraction = duration > 0 ? Math.min(position() / duration, 1) : 0
    const count = Math.max(1, Math.floor(w / BAR_PITCH))
    const bars = peaks ? barsOf(peaks, count) : null
    for (let i = 0; i < count; i++) {
      const x = i * BAR_PITCH + 1
      const level = bars ? bars[i] : 0.04
      const barHeight = Math.max(3, level * (h - 16))
      ctx.fillStyle = (i + 0.5) / count <= fraction ? '#ffb066' : 'rgba(255, 176, 102, 0.38)'
      ctx.beginPath()
      ctx.roundRect(x, (h - barHeight) / 2, BAR_WIDTH, barHeight, 1.5)
      ctx.fill()
    }
    // The playhead is a white line, as in the app.
    ctx.fillStyle = '#fff'
    ctx.fillRect(Math.min(fraction * w, w - 2), 0, 2, h)
  }

  const toggle = () => { if (audio.paused) audio.play().catch(() => fail('This browser would not start the track.')); else audio.pause() }
  play.addEventListener('click', toggle)
  audio.addEventListener('play', () => { play.classList.add('playing'); play.setAttribute('aria-label', 'Pause') })
  audio.addEventListener('pause', () => { play.classList.remove('playing'); play.setAttribute('aria-label', 'Play') })
  audio.addEventListener('ended', () => { audio.currentTime = 0; refresh() })
  audio.addEventListener('loadedmetadata', () => { setDuration(); refresh() })
  audio.addEventListener('durationchange', setDuration)
  audio.addEventListener('timeupdate', refresh)
  audio.addEventListener('error', () => fail('This track could not be found.', true))

  // A drag on the well moves a marker and seeks when it is released, so a long drag never stutters the sound.
  const timeAt = (event) => seekAt(event.clientX - well.getBoundingClientRect().left, well.clientWidth, duration)
  well.addEventListener('pointerdown', (e) => { if (duration <= 0) return; well.setPointerCapture(e.pointerId); dragging = { time: timeAt(e) }; refresh() })
  well.addEventListener('pointermove', (e) => { if (dragging) { dragging.time = timeAt(e); refresh() } })
  well.addEventListener('pointerup', (e) => { if (dragging) { audio.currentTime = timeAt(e); dragging = false; refresh() } })
  well.addEventListener('pointercancel', () => { dragging = false; refresh() })
  well.addEventListener('keydown', (e) => {
    const step = { ArrowLeft: -5, ArrowDown: -5, ArrowRight: 5, ArrowUp: 5, PageDown: -30, PageUp: 30 }[e.key]
    if (step !== undefined) { audio.currentTime = Math.min(Math.max(audio.currentTime + step, 0), duration); e.preventDefault() }
    else if (e.key === 'Home') { audio.currentTime = 0; e.preventDefault() }
    else if (e.key === 'End') { audio.currentTime = Math.max(duration - 1, 0); e.preventDefault() }
    else if (e.key === ' ' || e.key === 'Enter') { toggle(); e.preventDefault() }
  })
  new ResizeObserver(draw).observe(well)

  if ('mediaSession' in navigator) {
    navigator.mediaSession.metadata = new MediaMetadata({ title: t.name, artist: t.folder || 'K7 REC', artwork: [{ src: '/_listen/k7-rec.png', type: 'image/png' }] })
    navigator.mediaSession.setActionHandler('play', toggle)
    navigator.mediaSession.setActionHandler('pause', toggle)
    navigator.mediaSession.setActionHandler('seekto', (d) => { audio.currentTime = d.seekTime ?? 0 })
  }

  // Loads one version (0 for a track with none) and draws its peaks; a playing track keeps playing, to compare versions.
  function select(n, keepPlaying = false) {
    const url = n > 0 ? versionUrl(t, n) : t.url, mine = ++token
    version = n
    audio.src = url
    peaks = null; duration = 0
    $('download').href = url
    $('download').setAttribute('download', `${t.name}${n > 0 ? ` v${n}` : ''}.mp3`)
    $('loading').hidden = false
    $('notice').hidden = true
    if (n > 0) {
      history.replaceState(null, '', n === count ? location.pathname : `${location.pathname}?v=${n}`)
      for (const chip of $('versions').children) chip.setAttribute('aria-pressed', String(Number(chip.dataset.version) === n))
    }
    if (keepPlaying) audio.play().catch(() => {})
    refresh()
    drawPeaks(url).then((p) => p, () => null).then((p) => { if (mine !== token) return; peaks = p; $('loading').hidden = true; draw() })
  }

  if (count > 1) {
    const box = $('versions')
    for (let n = count; n >= 1; n--) {
      const chip = document.createElement('button')
      chip.type = 'button'; chip.dataset.version = String(n)
      chip.textContent = n === count ? `v${n} · latest` : `v${n}`
      chip.addEventListener('click', () => { if (n !== version) select(n, !audio.paused) })
      box.append(chip)
    }
    box.hidden = false
  }
  draw()
  select(version)
  return () => version
}

// Decodes the file once for its peaks; null when it is too big or the browser cannot decode it.
async function drawPeaks(url) {
  const response = await fetch(url)
  if (!response.ok) return null
  if (Number(response.headers.get('content-length')) > MAX_DECODE_BYTES) return null
  const context = new (window.AudioContext || window.webkitAudioContext)()
  try {
    const buffer = await context.decodeAudioData(await response.arrayBuffer())
    return peaksOf(Array.from({ length: buffer.numberOfChannels }, (_, c) => buffer.getChannelData(c)), 1200)
  } finally { context.close() }
}

// The ground: two glows at the bottom and the design system's two wave lines, drifting slowly.
function drawBackdrop() {
  const canvas = $('backdrop'), ctx = canvas.getContext('2d')
  const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches
  const first = { mean: 62, h: [[1, 8.57, 20.26], [2, 9.64, 2.68]] }, second = { mean: 84, h: [[1, 12.08, -7.06], [3, 1.59, 7.83]] }
  const y = (s, u) => s.mean + s.h.reduce((a, [k, c, n]) => a + c * Math.cos(2 * Math.PI * k * u) + n * Math.sin(2 * Math.PI * k * u), 0)
  let width = 0, height = 0
  const resize = () => {
    const dpr = window.devicePixelRatio || 1
    width = innerWidth; height = innerHeight
    canvas.width = Math.round(width * dpr); canvas.height = Math.round(height * dpr)
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0)
  }
  const glow = (cx, cy, rx, ry, color, alpha) => {
    ctx.save(); ctx.translate(cx, cy); ctx.scale(rx, ry)
    const g = ctx.createRadialGradient(0, 0, 0, 0, 0, 1)
    g.addColorStop(0, color.replace('A', alpha)); g.addColorStop(1, color.replace('A', 0))
    ctx.fillStyle = g; ctx.beginPath(); ctx.arc(0, 0, 1, 0, 2 * Math.PI); ctx.fill(); ctx.restore()
  }
  const line = (shape, phase, color) => {
    const band = 115, top = height - band, sy = band / 115
    ctx.beginPath()
    for (let x = 0; x <= width + 4; x += 4) {
      const py = top + y(shape, x / width + phase) * sy
      if (x === 0) ctx.moveTo(x, py); else ctx.lineTo(x, py)
    }
    ctx.strokeStyle = color; ctx.lineWidth = 2; ctx.stroke()
  }
  const frame = (ms) => {
    ctx.clearRect(0, 0, width, height)
    ctx.fillStyle = '#0f0703'; ctx.fillRect(0, 0, width, height)
    glow(width * 0.33, height + 10, Math.max(300, width * 0.44) * 0.8, 210, 'rgba(255,122,26,A)', 0.55)
    glow(width * 0.68, height + 30, Math.max(260, width * 0.37) * 0.8, 200, 'rgba(255,61,46,A)', 0.4)
    const t = reduced ? 0 : ms / 1000
    line(first, t * 0.02, 'rgba(255,176,102,0.5)')
    line(second, -t * 0.015, 'rgba(255,208,138,0.35)')
    if (!reduced) requestAnimationFrame(frame)
  }
  addEventListener('resize', () => { resize(); if (reduced) frame(0) })
  resize()
  requestAnimationFrame(frame)
}
