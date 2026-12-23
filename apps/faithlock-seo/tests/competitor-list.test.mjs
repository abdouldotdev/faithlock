import assert from 'node:assert/strict'
import test from 'node:test'

import { getCompareSlug, hasFeatureData, uniqueCompetitors, withoutPlaceholder } from '../lib/competitor-list.ts'

const entry = (slug) => ({ fields: { slug } })

test('two entries for the same comparison page give one link, to the entry the page renders', () => {
  const entries = ['one-sec', 'bible-mode', 'faithlock-vs-opal', 'faithlock-vs-bible-mode'].map(entry)
  assert.deepEqual(uniqueCompetitors(entries).map((e) => e.fields.slug), ['one-sec', 'bible-mode', 'faithlock-vs-opal'])

  const prefixedFirst = ['faithlock-vs-bible-mode', 'one-sec', 'bible-mode'].map(entry)
  assert.deepEqual(uniqueCompetitors(prefixedFirst).map((e) => e.fields.slug), ['bible-mode', 'one-sec'])
})

test('both slug forms lead to the same route', () => {
  assert.equal(getCompareSlug('opal'), 'faithlock-vs-opal')
  assert.equal(getCompareSlug('faithlock-vs-opal'), 'faithlock-vs-opal')
})

test('importer placeholders are never shown, real values are', () => {
  assert.equal(withoutPlaceholder('See website'), '')
  assert.equal(withoutPlaceholder('Compare FaithLock vs cold turkey'), '')
  assert.equal(withoutPlaceholder(undefined), '')
  assert.equal(withoutPlaceholder('$4.99 one-time'), '$4.99 one-time')
  assert.equal(withoutPlaceholder('Take a deep breath before scrolling'), 'Take a deep breath before scrolling')
})

test('an entry whose features were never filled in has no comparison column', () => {
  assert.equal(hasFeatureData({}), false)
  assert.equal(hasFeatureData(undefined), false)
  assert.equal(hasFeatureData({ bibleQuiz: false }), true)
})
