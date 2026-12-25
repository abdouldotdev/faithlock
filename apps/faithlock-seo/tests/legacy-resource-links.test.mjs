import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import test from 'node:test'
import { fileURLToPath } from 'node:url'

import { correctGlossaryFields } from '../lib/cms-corrections.ts'

const contentRoot = fileURLToPath(new URL('../seo-content/', import.meta.url))

// The drafts these Contentful entries were imported from.
const DRAFTS = {
  doomscrolling: 'day24-glossary',
  'instagram-addiction': 'day24-glossary',
  'tiktok-addiction': 'day24-glossary',
  'youtube-addiction': 'day24-glossary',
  'social-media-addiction': 'day14-mix',
  'digital-sabbath': 'day14-mix',
  nomophobia: 'day10-glossary',
}

// Same extraction as parseGlossaryMarkdown in scripts/import-seo-content.mjs.
function importedFields(slug) {
  const raw = fs.readFileSync(path.join(contentRoot, DRAFTS[slug], `${slug}.md`), 'utf8')
  const body = raw.replace(/^---\n[\s\S]*?\n---/, '').trim()
  const definition = body.match(/## Definition\n\n([\s\S]*?)(?=\n---|\n## |$)/)
  return {
    slug,
    detailedExplanation: body,
    shortDefinition: (definition ? definition[1].trim() : body).slice(0, 500),
  }
}

function localSlugs(directory = path.join(contentRoot, 'new-pages')) {
  return fs.readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
    const absolute = path.join(directory, entry.name)
    if (entry.isDirectory()) return localSlugs(absolute)
    if (!entry.name.endsWith('.md')) return []
    const slug = fs.readFileSync(absolute, 'utf8').match(/^slug:\s*["']?([^"'\s]+)/m)
    return [slug ? slug[1] : path.basename(entry.name, '.md')]
  })
}

// Contentful stores these articles as Rich Text, one Markdown block per paragraph:
// same conversion as toRichText in scripts/import-seo-content.mjs.
const toRichText = (markdown) => ({
  nodeType: 'document',
  data: {},
  content: markdown.split('\n\n').filter((block) => block.trim()).map((block) => ({
    nodeType: 'paragraph',
    data: {},
    content: [{ nodeType: 'text', data: {}, marks: [], value: block.trim() }],
  })),
})

const richTextToMarkdown = (document) =>
  document.content.map((block) => block.content.map((node) => node.value).join('')).join('\n\n')

/** The corrected article and summary, whether the article is stored as Markdown or Rich Text. */
function correctedVersions(slug) {
  const fields = importedFields(slug)
  const markdown = correctGlossaryFields(fields)
  const richText = correctGlossaryFields({
    ...fields,
    detailedExplanation: toRichText(fields.detailedExplanation),
  })
  return [
    { body: markdown.detailedExplanation, summary: markdown.shortDefinition },
    { body: richTextToMarkdown(richText.detailedExplanation), summary: richText.shortDefinition },
  ]
}

const linkTargets = (markdown) => [...markdown.matchAll(/\]\(([^)]*)\)/g)].map((match) => match[1])

test('legacy articles link only to pages that exist', () => {
  const published = new Set([...localSlugs(), ...Object.keys(DRAFTS)])
  for (const slug of Object.keys(DRAFTS)) {
    for (const { body } of correctedVersions(slug)) {
      const internal = linkTargets(body).filter((target) => !target.startsWith('https://'))
      assert.ok(internal.length >= 3, `internal links missing in ${slug}`)
      for (const target of internal) {
        const resource = target.match(/^\/resources\/([a-z0-9-]+)$/)
        assert.ok(target === '/features' || (resource && published.has(resource[1])), `${target} in ${slug}`)
        assert.notEqual(target, `/resources/${slug}`, `${slug} links to itself`)
      }
    }
  }
})

test('legacy articles show no working notes', () => {
  for (const slug of Object.keys(DRAFTS)) {
    for (const { body, summary } of correctedVersions(slug)) {
      for (const text of [body, summary]) {
        assert.doesNotMatch(text, /Metadata|Slug:|Meta Title|Keyword|Word Count|Last Updated|Internal Links/, slug)
      }
    }
  }
})

test('the digital sabbath article keeps its content', () => {
  for (const { body, summary } of correctedVersions('digital-sabbath')) {
    assert.match(body, /^# Digital Sabbath[^\n]*\n\n## What is a Digital Sabbath\?/)
    assert.match(body, /\(\/resources\/prayer-for-technology-balance\)$/)
    assert.ok(body.replace(/\*\*/g, '').includes(summary))
  }
})

test('other resources keep their links', () => {
  const fields = { slug: 'phone-addiction', detailedExplanation: '- Screen Time and Spiritual Health' }
  assert.deepEqual(correctGlossaryFields(fields), fields)
})
