import assert from 'node:assert/strict'
import fs from 'node:fs'
import test from 'node:test'

const directory = new URL('../seo-content/new-pages/bible-verses/', import.meta.url)
const page = fs.readFileSync(new URL('bible-verses-about-gods-presence.md', directory), 'utf8')

test("the page on God's presence counts its verses and gives each its own notes", () => {
  const verses = [...page.matchAll(/^### .+ \((?:NIV|BSB)\)$/gm)].length
  assert.equal(verses, 15)
  assert.match(page, new RegExp(`meta_title: "${verses} Bible Verses`))
  assert.match(page, new RegExp(`These ${verses} verses`))
  const notes = page.split('\n').filter((line) => /^\*\*(?:What it means|How to apply it):\*\*/.test(line))
  assert.equal(notes.length, verses * 2)
  assert.equal(new Set(notes).size, notes.length)
})

test('Psalm 139:7-10 is quoted to the end of verse 10', () => {
  assert.match(page, /### Psalm 139:7-10 \(NIV\)\n> Where can I go from your Spirit\?.+your right hand will hold me fast\.\n/)
})

test("the page on God's presence links to existing pages and sections", () => {
  for (const [, anchor] of page.matchAll(/\]\(#([a-z0-9-]+)\)/g)) assert.ok(page.includes(`id="${anchor}"`), anchor)
  const related = [...page.matchAll(/\]\(\/resources\/([a-z0-9-]+)\)/g)].map(([, slug]) => slug)
  assert.ok(related.length >= 3)
  for (const slug of related) assert.ok(fs.existsSync(new URL(`${slug}.md`, directory)), slug)
})

// Neither claim could be traced to a source (searched 2027-01-02).
test("the page on God's presence repeats no unsourced claim", () => {
  assert.doesNotMatch(page, /most emphatic negative construction in Hebrew|96 times|compound words in Scripture/i)
})
