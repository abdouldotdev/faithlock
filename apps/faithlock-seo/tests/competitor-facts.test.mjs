import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import test from 'node:test'
import { fileURLToPath } from 'node:url'

const contentRoot = fileURLToPath(new URL('../seo-content/new-pages/', import.meta.url))
const slugsRewritten = [
  'brick-app-blocker-guide',
  'best-bible-verse-lock-screen-apps',
  'best-christian-app-blocker',
  'bible-verses-about-eternal-life',
  'bible-verses-about-hearing-gods-voice',
  'bible-verses-about-gods-promises',
  'truple-review',
  'bible-verses-about-change',
  'bible-verses-about-disappointment',
  'bible-verses-about-letting-go',
  'brick-vs-opal',
  'roblox',
  'digital-fast-christian-guide',
  'prayer-for-before-opening-my-phone',
  'screen-time-youth-pastors',
  'screenzen-vs-opal',
  'best-bible-verse-wallpaper-apps',
  'pray-screen-time-review',
  'best-christian-parental-control-apps',
  'bible-verses-about-bitterness',
  'brick-app-review',
  'apps-that-limit-screen-time',
  'best-app-blockers-iphone',
  'best-stop-doomscrolling-apps',
  'best-time-blocker-apps',
  'cell-phone-addiction',
  'christian-guide-to-pinterest',
  'christian-guide-to-whatsapp',
  'clash-royale',
  'how-to-block-adult-content-on-iphone',
  'faithlock-vs-one-sec',
  'freedom-vs-opal',
]

function pages(directory = contentRoot) {
  return fs.readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
    const absolute = path.join(directory, entry.name)
    if (entry.isDirectory()) return pages(absolute)
    return entry.name.endsWith('.md') ? [absolute] : []
  })
}

const published = pages().map((file) => ({
  slug: path.basename(file, '.md'),
  text: fs.readFileSync(file, 'utf8'),
}))

// Opal's US App Store listing, read 2026-12-28: $99.99/year and $19.99/month.
test('no page gives a former Opal price', () => {
  for (const { slug, text } of published) {
    for (const line of text.split('\n')) {
      if (!line.includes('Opal')) continue
      assert.doesNotMatch(line, /\$59\.99\s*(?:\/|per |a )(?:year|yr)|\$9\.99\s*(?:\/|per |a )mo/i, `former Opal price in ${slug}`)
    }
  }
})

// ScreenZen's privacy policy (last updated 2026-12-28) contradicts the single
// 2024 Trustpilot review these pages used to repeat.
test('no page repeats the screen recording allegation against ScreenZen', () => {
  for (const { slug, text } of published) {
    assert.doesNotMatch(text, /sends? (?:all )?screen recordings|screen recordings and third-party app activity/i, slug)
  }
})

// support.getbrick.com articles 5966913 and 7950209, checked 2026-12-30.
test('no page denies that a Brick schedule can end by itself', () => {
  for (const { slug, text } of published) {
    assert.doesNotMatch(text, /(?:cannot|can't) auto[- ]end/i, slug)
    for (const line of text.split('\n')) {
      if (/Emergency Unbrick/.test(line)) assert.doesNotMatch(line, /48 hours/, slug)
    }
  }
})

test('rewritten pages show no internal note to readers', () => {
  for (const slug of slugsRewritten) {
    const page = published.find((candidate) => candidate.slug === slug)
    assert.ok(page, `${slug} is missing`)
    assert.doesNotMatch(page.text, /ROI NON|cta_id|data-cta-id|AppsFlyer|PostHog|not independently verified/i, slug)
  }
})

test('in-page links on rewritten pages point to an existing anchor', () => {
  for (const slug of slugsRewritten) {
    const { text } = published.find((candidate) => candidate.slug === slug)
    for (const [, anchor] of text.matchAll(/\]\(#([a-z0-9-]+)\)/g)) {
      assert.ok(text.includes(`id="${anchor}"`), `#${anchor} missing in ${slug}`)
    }
  }
})

// US App Store listing for Roblox, checked 2026-12-31. Apple retired its 12+ rating.
test('no page gives Roblox its former age rating', () => {
  for (const { slug, text } of published) {
    for (const line of text.split('\n')) {
      if (line.includes('Roblox')) assert.doesNotMatch(line, /rated \**12\+/i, slug)
    }
  }
})

// Verses that were published with wording the NIV does not have.
test('no page repeats a known misquotation of the NIV', () => {
  for (const { slug, text } of published) {
    assert.doesNotMatch(text, /though his compassions never fail/i, slug)
    assert.doesNotMatch(text, /For I can see that you are full of bitterness/i, slug)
  }
})

test('a rewritten verse page never reuses one explanation under several verses', () => {
  for (const slug of slugsRewritten.filter((candidate) => candidate.startsWith('bible-verses-'))) {
    const { text } = published.find((candidate) => candidate.slug === slug)
    const notes = text.split('\n').filter((line) => /^\*\*(?:What it means|How to apply it):\*\*/.test(line))
    assert.equal(new Set(notes).size, notes.length, slug)
  }
})

// Opal runs on iPhone, iPad, Android, and Mac (help.opalapp.com, checked 2026-12-31).
test('no page says that Opal is only for Apple devices', () => {
  for (const { slug, text } of published) {
    assert.doesNotMatch(text, /Opal (?:is|runs|works) (?:only )?(?:on )?(?:iOS[- ]only|iPhone[- ]only|only on (?:iOS|iPhone))/i, slug)
  }
})

// None of these figures could be traced to a publication (searched 2027-01-01).
test('the youth pastors guide gives no untraceable statistic', () => {
  const { text } = published.find((candidate) => candidate.slug === 'screen-time-youth-pastors')
  assert.doesNotMatch(text, /4\.7 social|3\.2 hours|7\.8 hours|78% of youth|62% say|45% of youth|3\.9 years/i)
})

// Six Sundays are left out of the 46 days between Ash Wednesday and Easter 2027.
test('the Lent 2027 plan covers 40 days', () => {
  const { text } = published.find((candidate) => candidate.slug === 'digital-fast-christian-guide')
  const day = (month, date) => Date.UTC(2027, month - 1, date) / 86400000
  const rows = [...text.matchAll(/^\| (Feb|Mar) (\d+) to (\d+) \| (\d+) to (\d+) \|/gm)]
  assert.equal(rows.length, 7)
  let next = 1
  for (const [, month, from, to, first, last] of rows) {
    const number = month === 'Feb' ? 2 : 3
    assert.equal(Number(first), next)
    assert.equal(Number(last) - Number(first), day(number, Number(to)) - day(number, Number(from)))
    next = Number(last) + 1
  }
  assert.equal(next, 41)
})

// Each company's own pricing page, read 2027-01-01.
test('no page gives a former parental control price', () => {
  for (const { slug, text } of published) {
    for (const line of text.split('\n')) {
      if (/Covenant Eyes/.test(line)) assert.doesNotMatch(line, /\$1[5-7]\.99/, slug)
      if (/Canopy/.test(line)) assert.doesNotMatch(line, /\$7\.99/, slug)
      if (/Qustodio/.test(line)) assert.doesNotMatch(line, /\$5[45]\.95|\$96\.95/, slug)
    }
  }
})

// US App Store and Google Play reviews of May and December 2025.
test('the Pray Screen Time review tells readers about the ads', () => {
  const { text } = published.find((candidate) => candidate.slug === 'pray-screen-time-review')
  assert.match(text, /Free with ads/)
  assert.doesNotMatch(text, /no ads|No scheduling/i)
})

// Eleven pages used to show their drafting brief (measurement contract, event
// names, "ROI NON CALCULABLE") in the text or in an HTML comment.
test('no page shows an internal note, in the text or in an HTML comment', () => {
  const internal = /ROI NON|AppsFlyer|PostHog|faithlock_store_click|\b324483\b|measurement (?:contract|notes|limits|brief)|attributable (?:new payers|revenue)|answer-first variant|evidence-bounded|what (?:this page|it) does not (?:claim|prove)|not independently verified|\| TBD/i
  for (const { slug, text } of published) {
    assert.doesNotMatch(text, internal, slug)
    assert.doesNotMatch(text, /<!--/, `HTML comment in ${slug}`)
  }
})
