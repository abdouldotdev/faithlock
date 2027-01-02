import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import test from 'node:test'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('../', import.meta.url))
const read = (file) => fs.readFileSync(path.join(root, 'seo-content/new-pages', file), 'utf8')
const wallpapers = read('black-bible-verse-wallpaper.md')

function pngSize(file) {
  const header = fs.readFileSync(file).subarray(0, 24)
  assert.equal(header.toString('latin1', 1, 4), 'PNG', file)
  return [header.readUInt32BE(16), header.readUInt32BE(20)]
}

test('every black wallpaper exists at full size, with a preview and a description', () => {
  const images = [...wallpapers.matchAll(/<a href="(\/wallpapers\/[a-z0-9-]+)\.png"[^>]*><img src="([^"]+)"[^>]* alt="([^"]+)"/g)]
  assert.equal(images.length, 8)
  assert.match(wallpapers, /8 Free Downloads/)
  for (const [, base, preview, alt] of images) {
    assert.deepEqual(pngSize(path.join(root, 'public', `${base}.png`)), [1320, 2868])
    assert.equal(preview, `${base}-preview.webp`)
    assert.ok(fs.existsSync(path.join(root, 'public', preview)), preview)
    assert.ok(alt.includes('&quot;'), `${base} does not give its verse`)
  }
})

test('the words in each description match the verse on the page', () => {
  const verses = new Map([...wallpapers.matchAll(/^\*\*([^*]+) \(BSB\)\*\*\n> (.+)$/gm)].map(([, reference, text]) => [reference, text]))
  const shown = [...wallpapers.matchAll(/&quot;([^&]+)&quot; ([A-Z][a-z]+ \d+:\d+)"/g)]
  assert.equal(shown.length, 8)
  for (const [, words, reference] of shown) assert.ok(verses.get(reference)?.includes(words), reference)
})

test('the black wallpaper page lists 15 verses', () => {
  assert.equal([...wallpapers.matchAll(/^\*\*[^*]+ \(BSB\)\*\*$/gm)].length, 15)
})

// accountable2you.com/pricing and its refund policy, read 2027-01-02.
test('no page promises a free trial of Accountable2You', () => {
  const walk = (directory) => fs.readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
    const file = path.join(directory, entry.name)
    return entry.isDirectory() ? walk(file) : entry.name.endsWith('.md') ? [file] : []
  })
  for (const file of walk(path.join(root, 'seo-content/new-pages'))) {
    for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
      if (/Accountable2You/.test(line)) assert.doesNotMatch(line, /10-day (?:free )?trial \||free trial(?: is)? offered|10-day free trial/i, file)
    }
  }
  const review = read('reviews/accountable2you-review.md')
  assert.match(review, /\$11/)
  assert.match(review, /\$16/)
  assert.doesNotMatch(review, /own partial filtering/i)
})

// covenanteyes.com/pricing, read 2027-01-02: 7 days free, then a 30-day guarantee.
test('no page gives Covenant Eyes a 30-day trial', () => {
  const pages = ['reviews/covenant-eyes-review.md', 'comparisons/canopy-vs-covenant-eyes.md', 'comparisons/bark-vs-covenant-eyes.md', 'content-blocking/free-porn-blocker.md', 'content-blocking/best-porn-blocker-apps.md']
  for (const page of pages) {
    assert.doesNotMatch(read(page), /30-day trial/i, page)
    assert.match(read(page), /7-day trial/i, page)
  }
})

test('the surrender page counts its verses and promises no return', () => {
  const page = read('bible-verses/bible-verses-about-surrendering-to-god.md')
  const verses = [...page.matchAll(/^### .+ \((?:NIV|BSB)\)$/gm)].length
  assert.equal(verses, 12)
  assert.match(page, new RegExp(`meta_title: "${verses} Bible Verses`))
  assert.doesNotMatch(page, /guaranteed returns|economics of surrender/i)
  const notes = page.split('\n').filter((line) => /^\*\*(?:What it means|How to apply it):\*\*/.test(line))
  assert.equal(notes.length, verses * 2)
  assert.equal(new Set(notes).size, notes.length)
  for (const [, anchor] of page.matchAll(/\]\(#([a-z0-9-]+)\)/g)) assert.ok(page.includes(`id="${anchor}"`), anchor)
})
