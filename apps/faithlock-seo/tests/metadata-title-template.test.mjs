import assert from 'node:assert/strict'
import crypto from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import test from 'node:test'
import { fileURLToPath } from 'node:url'

import { withoutSiteSuffix } from '../lib/meta-description.ts'

const here = path.dirname(fileURLToPath(import.meta.url))
const appRoot = path.resolve(here, '..')
const targets = [
  'seo-content/new-pages/bible-verses/bible-verses-about-gods-presence.md',
  'seo-content/new-pages/best-bible-verse-lock-screen-apps.md',
]
const lettingGoPath = 'seo-content/new-pages/bible-verses/bible-verses-about-letting-go.md'
const lettingGoVariant = '10 Bible Verses About Letting Go (With Practical Steps)'

function readMetaTitle(relativePath) {
  const source = fs.readFileSync(path.join(appRoot, relativePath), 'utf8')
  const match = source.match(/^meta_title:\s*["']?(.*?)["']?\s*$/m)
  assert.ok(match, `${relativePath} must define meta_title`)
  return match[1]
}

function readFrontmatter(relativePath) {
  const source = fs.readFileSync(path.join(appRoot, relativePath), 'utf8')
  const match = source.match(/^---\n([\s\S]*?)\n---\n([\s\S]*)$/)
  assert.ok(match, `${relativePath} must have YAML frontmatter`)
  const metadata = Object.fromEntries(
    match[1]
      .split('\n')
      .filter(Boolean)
      .map((line) => {
        const separator = line.indexOf(':')
        return [line.slice(0, separator), line.slice(separator + 1).trim().replace(/^"|"$/g, '')]
      }),
  )
  return { metadata, body: match[2] }
}

test('global layout owns the FaithLock title suffix', () => {
  const layout = fs.readFileSync(path.join(appRoot, 'app/layout.tsx'), 'utf8')
  assert.match(layout, /template:\s*`%s \| \$\{SITE_NAME\}`/)
})

test('local SEO meta titles do not duplicate the global FaithLock suffix', () => {
  for (const target of targets) {
    const title = readMetaTitle(target)
    assert.doesNotMatch(
      title,
      /\s\|\sFaithLock$/,
      `${target} must leave the FaithLock suffix to app/layout.tsx`,
    )
  }
})

// The title test of October 20 (#14) froze the article body for one 28-day
// window, which ended in November. Search Console, page level: CTR 0.97% in
// October, 0.85% in November, 0.75% from December 1 to 28, so inside the
// 0.5 point rollback limit and without a gain. The body is open to edits again;
// the title and description stay as tested.
test('letting-go keeps its tested title and description, and prints the 10 verses it promises', () => {
  const { metadata, body } = readFrontmatter(lettingGoPath)

  assert.equal(metadata.title, lettingGoVariant)
  assert.equal(metadata.meta_title, lettingGoVariant)
  assert.equal(
    metadata.meta_description,
    'Explore 10 Bible verses about letting go of hurt, control, and the past, with practical steps to help you release what you are carrying.',
  )
  const verses = [...body.matchAll(/^### .+\d+:\d+.*\n> \S.+/gm)]
  assert.equal(verses.length, 10)
})

test('a CMS title that already ends with the site name does not get it twice', () => {
  assert.equal(
    withoutSiteSuffix('Christian Digital Detox: A Faith-Based Guide to Unplugging | FaithLock'),
    'Christian Digital Detox: A Faith-Based Guide to Unplugging',
  )
  assert.equal(withoutSiteSuffix('Digital Sabbath | Guide'), 'Digital Sabbath | Guide')
  assert.equal(withoutSiteSuffix(undefined), undefined)
})
