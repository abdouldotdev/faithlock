import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import test from 'node:test'
import { fileURLToPath } from 'node:url'

import { correctFeature, correctFormerFacts } from '../lib/cms-corrections.ts'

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

// The unlock is a Bible verse quiz or a prayer, as the user chooses, and the quiz
// draws on 279 selected verses (seo-content/rules/FAITHLOCK_FACTS.md).
test('published pages never present the quiz as the only way to unlock', () => {
  const quiz = /quiz|(?:short|comprehension|fill-in-the-blank) question|question about (?:it|what you)/i
  for (const file of publishedMarkdown()) {
    const name = path.relative(contentRoot, file)
    for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
      if (!line.includes('FaithLock')) continue
      assert.doesNotMatch(line, /(?:requir\w+|must|forc\w+)[^.|]{0,60}\bquiz\b(?![^.|]{0,30}\bpray)/i, `quiz required in ${name}`)
      if (quiz.test(line)) {
        assert.doesNotMatch(line, /unlock[^.]*31,000|31,000[^.]*(?:quiz|question)/i, `quiz pool in ${name}`)
      }
    }
  }
})

test('former prices are corrected in Contentful strings and rich text', () => {
  const richText = {
    nodeType: 'document',
    content: [{ nodeType: 'text', value: 'Freemium, $4.99/week, or $24.99/year.', marks: [] }],
  }
  assert.equal(
    correctFormerFacts(richText).content[0].value,
    'Freemium, $6.99/week, or $39.99/year.',
  )
  assert.equal(correctFormerFacts('AppBlock is $4.99/month'), 'AppBlock is $4.99/month')
  assert.equal(
    correctFormerFacts('FaithLock requires you to read a Bible verse before unlocking them'),
    'FaithLock asks you to answer a Bible verse quiz or pray before unlocking them',
  )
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
