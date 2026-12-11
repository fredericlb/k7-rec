// Comments about a moment: a button that comments at the playhead, marks under the waveform and a list that seeks.
// They are ordinary Remark42 comments whose text starts with the time (docs/listen.md).
import { clock, timedComments, timedText } from '/_listen/core.js'

const $ = (id) => document.getElementById(id)

export function startTimed({ host, site, page, title, audio, version, posted }) {
  let comments = [], at = 0, user = null

  // Remark42 asks that every call of a signed-in browser repeats its XSRF cookie in a header.
  const call = (path, options = {}) => {
    const token = document.cookie.match(/(?:^|; )XSRF-TOKEN=([^;]*)/)?.[1]
    return fetch(host + path, { ...options, headers: { ...options.headers, ...(token ? { 'X-XSRF-TOKEN': token } : {}) } })
  }

  const jump = (time) => { audio.currentTime = time; audio.play().catch(() => {}) }

  function render() {
    const timed = timedComments(comments, version())
    const length = Number.isFinite(audio.duration) ? audio.duration : 0
    $('marks').replaceChildren(...(length > 0 ? timed.filter((c) => c.time <= length) : []).map((c) => {
      const mark = document.createElement('button')
      mark.type = 'button'
      mark.style.left = `${(c.time / length) * 100}%`
      mark.title = `${clock(c.time)} · ${c.name}: ${c.body}`
      mark.setAttribute('aria-label', mark.title)
      mark.addEventListener('click', () => jump(c.time))
      return mark
    }))
    $('moments').replaceChildren(...timed.map((c) => {
      const item = document.createElement('li'), row = document.createElement('button')
      row.type = 'button'
      for (const [kind, text] of [['at', clock(c.time)], ['who', c.name], ['what', c.body]]) {
        const span = document.createElement('span')
        span.className = kind
        span.textContent = text
        row.append(span)
      }
      row.addEventListener('click', () => jump(c.time))
      item.append(row)
      return item
    }))
    $('marks').hidden = $('moments').hidden = timed.length === 0
  }

  async function load() {
    const query = new URLSearchParams({ site, url: page, format: 'plain', sort: '+time' })
    const response = await call(`/api/v1/find?${query}`).catch(() => null)
    if (!response?.ok) return
    comments = (await response.json()).comments ?? []
    render()
  }

  async function open() {
    at = audio.currentTime
    $('moment-label').textContent = `Comment at ${clock(at)}`
    $('moment-error').hidden = true
    const response = await call(`/api/v1/user?site=${site}`).catch(() => null)
    user = response?.ok ? await response.json() : null
    $('moment-name').hidden = Boolean(user)
    $('moment-name').required = !user
    $('moment-form').hidden = false
    $('moment-text').focus()
  }

  const refuse = (text) => { $('moment-error').textContent = text; $('moment-error').hidden = false }

  async function send(event) {
    event.preventDefault()
    const body = $('moment-text').value.trim()
    if (!body) return
    $('moment-send').disabled = true
    try {
      if (!user) {
        const query = new URLSearchParams({ user: $('moment-name').value.trim(), aud: site, site })
        const login = await fetch(`${host}/auth/anonymous/login?${query}`)
        if (!login.ok) return refuse('This name was refused: use at least 3 letters or digits.')
        user = await login.json()
      }
      const response = await call(`/api/v1/comment?site=${site}`, {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ text: timedText(at, version(), body), title, locator: { site, url: page } }),
      })
      if (!response.ok) return refuse('The comment was not sent. Try again in a moment.')
      $('moment-text').value = ''
      $('moment-form').hidden = true
      await load()
      posted()
    } catch { refuse('The comment was not sent. Check the connection.') } finally { $('moment-send').disabled = false }
  }

  $('moment-open').addEventListener('click', open)
  $('moment-cancel').addEventListener('click', () => { $('moment-form').hidden = true })
  $('moment-form').addEventListener('submit', send)
  // A version change reloads the audio: the marks and the list follow the one that plays.
  audio.addEventListener('emptied', render)
  audio.addEventListener('loadedmetadata', render)
  // The comment widget below reports its height whenever its content changes, which is when to read the comments again.
  let pending
  addEventListener('message', (e) => { if (e.origin === location.origin) { clearTimeout(pending); pending = setTimeout(load, 800) } })
  $('moment-open').hidden = false
  load()
}
