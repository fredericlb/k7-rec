// The listen page's logic: the path it fetches, the peaks it draws and the clock it shows.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { barsOf, clock, countVersions, peaksOf, pickVersion, seekAt, trackOf, versionUrl, commentsPage } from '../site/_listen/core.js'

test('a song path names the mp3 under the root', () => {
  assert.deepEqual(trackOf('/song/band/live/intro'), { name: 'intro', folder: 'band / live', url: '/band/live/intro.mp3' })
  assert.equal(trackOf('/song/one').url, '/one.mp3')
})

test('spaces and accents are decoded for the name and encoded for the file', () => {
  const t = trackOf('/song/Live/Caf%C3%A9%20du%20soir')
  assert.equal(t.name, 'Café du soir')
  assert.equal(t.url, '/Live/Caf%C3%A9%20du%20soir.mp3')
})

test('a path that climbs out, or names nothing, is refused', () => {
  for (const p of ['/song', '/song/', '/', '/other/a', '/song/../secret', '/song/a/%2e%2e/b', '/song/a%2Fb', '/song/a%5Cb', '/song/%00', '/song/%E0%A4%A']) {
    assert.equal(trackOf(p), null, p)
  }
})

test('peaks are the loudest sample of each slice, levelled to 1', () => {
  const p = peaksOf([Float32Array.from([0, 0.5, 0, 0, 0.25, -1, 0, 0])], 4)
  assert.equal(p.length, 4)
  assert.equal(Math.max(...p), 1)
  assert.equal(p[1], 0, 'a silent slice stays flat')
  assert.deepEqual(peaksOf([new Float32Array(8)], 3), [0, 0, 0])
})

test('the louder channel sets a slice', () => {
  const p = peaksOf([Float32Array.from([0.1, 0.1]), Float32Array.from([0.9, 0.9])], 2)
  assert.deepEqual(p, [1, 1])
})

test('bars take the loudest peak they cover', () => {
  assert.deepEqual(barsOf([0.1, 0.9, 0.2, 0.3], 2), [0.9, 0.3])
  assert.deepEqual(barsOf([0.5], 3).length, 3)
  assert.deepEqual(barsOf([], 3), [])
})

test('the clock reads minutes, and hours when there are some', () => {
  assert.equal(clock(0), '0:00')
  assert.equal(clock(185.9), '3:05')
  assert.equal(clock(3729), '1:02:09')
  assert.equal(clock(NaN), '0:00')
  assert.equal(clock(-4), '0:00')
})

test('a pointer maps to a time inside the track', () => {
  assert.equal(seekAt(50, 200, 100), 25)
  assert.equal(seekAt(-10, 200, 100), 0)
  assert.equal(seekAt(900, 200, 100), 100)
  assert.equal(seekAt(10, 0, 100), 0)
})

test('a version is the track\'s name and v<n>', () => {
  assert.equal(versionUrl(trackOf('/song/mahrave/Productions/My%20Mix'), 2), '/mahrave/Productions/My%20Mix%20v2.mp3')
})

test('the versions are counted up from 1 to the first gap, across batches', async () => {
  assert.equal(await countVersions(async (n) => n <= 3), 3)
  assert.equal(await countVersions(async () => false), 0)
  assert.equal(await countVersions(async (n) => n <= 19, 8), 19)
  assert.equal(await countVersions(async (n) => n !== 2 && n <= 5), 1, 'a later file after a gap is not a version')
})

test('the latest version plays unless the query picks another that exists', () => {
  assert.equal(pickVersion('', 4), 4)
  assert.equal(pickVersion('?v=2', 4), 2)
  for (const q of ['?v=0', '?v=9', '?v=x', '?v=1.5', '?v=']) assert.equal(pickVersion(q, 4), 4, q)
})

test('every version and spelling of a track shares one comment thread', () => {
  assert.equal(commentsPage('https://play.k7.rocks', '/song/a/Productions/Mix/'), 'https://play.k7.rocks/song/a/Productions/Mix')
  assert.equal(commentsPage('https://play.k7.rocks', '/song/a/b'), 'https://play.k7.rocks/song/a/b')
})
