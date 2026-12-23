import assert from 'node:assert/strict'
import test from 'node:test'

import {
  anchorFaqHeading,
  bodyRepeatsSummary,
  faqsMissingFromBody,
  hasFaqHeading,
} from '../lib/article-dedupe.ts'

const body = `## Key Statistics

**95% of US teens** have a smartphone, according to [Pew Research Center](https://example.org/pew). That's up from 73%.

## Frequently Asked Questions

**Do phone bans work?**
The evidence is mixed. A [2015 study](https://example.org/lse) found higher scores.
`

test('a summary extracted from the body is recognized, even cut inside a word or a link', () => {
  assert.equal(bodyRepeatsSummary('**95% of US teens** have a smartphone, acc', body), true)
  assert.equal(bodyRepeatsSummary('**95% of US teens** have a smartphone, according to [Pew Rese', body), true)
  assert.equal(bodyRepeatsSummary("95% of US teens have a smartphone, according to [Pew Research Center](https://exam", body), true)
})

test('a summary that adds anything to the body is kept', () => {
  assert.equal(bodyRepeatsSummary('Four in ten teens are online almost constantly.', body), false)
  assert.equal(bodyRepeatsSummary('95% of US teens have a smartphone, and most of them sleep next to it.', body), false)
  assert.equal(bodyRepeatsSummary('', body), false)
})

test('only the questions or answers absent from the body stay in the FAQ list', () => {
  const repeated = {
    question: 'Do phone bans work?',
    answer: 'The evidence is mixed. A 2015 study found higher scores.',
  }
  const otherAnswer = { question: 'Do phone bans work?', answer: 'Ask your school board first.' }
  const newQuestion = { question: 'What about tablets?', answer: 'The evidence is mixed.' }
  assert.deepEqual(faqsMissingFromBody([repeated, otherAnswer, newQuestion], body), [otherAnswer, newQuestion])
})

test('HTML bodies from Contentful are compared by their text', () => {
  const html = '<h2>Definition</h2><p>A <strong>digital sabbath</strong> is a weekly break &mdash; from screens.</p>'
  assert.equal(bodyRepeatsSummary('A digital sabbath is a weekly break — from screens.', html), true)
})

test('the FAQ heading of the body carries the table of contents anchor', () => {
  assert.equal(hasFaqHeading(body), true)
  assert.equal(hasFaqHeading('<h2>FAQ</h2>'), true)
  assert.equal(hasFaqHeading('## Frequent mistakes'), false)
  assert.equal(
    anchorFaqHeading('<h2>Signs</h2><h2>Frequently Asked Questions</h2>'),
    '<h2>Signs</h2><h2 id="faqs">Frequently Asked Questions</h2>',
  )
  assert.equal(anchorFaqHeading('<h2>Signs</h2>'), '<h2>Signs</h2>')
})
