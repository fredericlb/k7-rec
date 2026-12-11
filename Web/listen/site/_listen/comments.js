// The comments under the player: Remark42, served at /comments on the same host. Where it does not answer
// (no such service behind this server), the page shows the player alone (docs/listen.md).
import { commentsPage } from '/_listen/core.js'
import { startTimed } from '/_listen/timed.js'

const SITE = 'k7'

export async function showComments(title, audio, version) {
  const host = `${location.origin}/comments`
  const there = await fetch(`${host}/ping`).then((r) => r.ok, () => false)
  if (!there) return
  window.remark_config = {
    host, site_id: SITE, url: commentsPage(location.origin, location.pathname), page_title: title,
    components: ['embed'], theme: 'dark', locale: 'en', no_footer: true,
  }
  document.getElementById('comments').hidden = false
  const script = document.createElement('script')
  script.type = 'module'
  script.src = `${host}/web/embed.mjs`
  document.head.append(script)
  // A comment posted from the player shows in the widget once it is drawn again.
  const posted = () => { window.REMARK42?.destroy(); window.REMARK42?.createInstance(window.remark_config) }
  startTimed({ host, site: SITE, page: window.remark_config.url, title, audio, version, posted })
}
