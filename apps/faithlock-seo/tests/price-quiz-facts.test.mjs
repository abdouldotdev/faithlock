import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import test from 'node:test'
import { fileURLToPath } from 'node:url'

import { correctFeature, correctFormerPrices } from '../lib/cms-corrections.ts'

const contentRoot = fileURLToPath(new URL('../seo-content/new-pages/', import.meta.url))

function publishedMarkdown(directory = contentRoot) {
  return fs.readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
    const absolute = path.join(directory, entry.name)
    if (entry.isDirectory()) return publishedMarkdown(absolute)
    return entry.name.endsWith('.md') ? [absolute] : []
  })
}

test('published pages contain no fact-check placeholder and no denial of the quiz', () => {
  const files = publishedMarkdown()
  assert.ok(files.length > 0)
  for (const file of files) {
    const content = fs.readFileSync(file, 'utf8')
    const name = path.relative(contentRoot, file)
    assert.doesNotMatch(content, /not stated in the verified sources/i, `placeholder in ${name}`)
    assert.doesNotMatch(content, /FaithLock (?:doesn.t|does not) quiz/i, `quiz denied in ${name}`)
  }
})

test('former prices are corrected in Contentful strings and rich text', () => {
  const richText = {
    nodeType: 'document',
    content: [{ nodeType: 'text', value: 'Freemium, $4.99/week, or $24.99/year.', marks: [] }],
  }
  assert.equal(
    correctFormerPrices(richText).content[0].value,
    'Freemium, $6.99/week, or $39.99/year.',
  )
  assert.equal(correctFormerPrices('AppBlock is $4.99/month'), 'AppBlock is $4.99/month')
})

test('feature corrections replace only the inaccurate fields', () => {
  const entry = {
    sys: { id: 'x' },
    fields: {
      slug: 'app-blocks-instagram-bible',
      name: 'App Blocks Instagram',
      description: 'until completing your Bible quiz',
      benefits: { nodeType: 'document' },
    },
  }
  const corrected = correctFeature(entry)
  assert.equal(corrected.fields.name, 'App Blocks Instagram')
  assert.match(corrected.fields.description, /quiz, or pray/)
  assert.ok(Array.isArray(corrected.fields.benefits))
  const other = { fields: { slug: '30-day-covenant-tracking', name: 'Covenant' } }
  assert.equal(correctFeature(other), other)
})
