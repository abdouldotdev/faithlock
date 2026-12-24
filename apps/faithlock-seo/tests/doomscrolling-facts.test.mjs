import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import test from 'node:test'
import { fileURLToPath } from 'node:url'

const contentRoot = fileURLToPath(new URL('../seo-content/new-pages/', import.meta.url))
const statsPage = path.join(contentRoot, 'stats-pages/doomscrolling-statistics.md')

test('doomscrolling statistics carry a source link and none of the unsupported figures', () => {
  const content = fs.readFileSync(statsPage, 'utf8')
  assert.doesNotMatch(content, /73% of Americans (?:say they doomscroll|report engaging)/i)
  assert.doesNotMatch(content, /2 hours and 24 minutes|2\.5 times higher|45-minute reduction|increased by 57%|\b27% of people/i)

  const keyStatistics = content.split('## Key Statistics')[1].split('\n## ')[0]
  const links = keyStatistics.match(/\]\(https:\/\/[^)]+\)/g) ?? []
  assert.ok(links.length >= 7, `only ${links.length} source links`)
})

// The DOI belongs to an unrelated article and the APA address does not exist.
test('no published page cites the two wrong doomscrolling sources', () => {
  for (const entry of fs.readdirSync(contentRoot, { recursive: true })) {
    if (!entry.endsWith('.md')) continue
    const content = fs.readFileSync(path.join(contentRoot, entry), 'utf8')
    assert.doesNotMatch(content, /10410236\.2021\.1958983|strain-satisfying-scroll/, entry)
  }
})
