/**
 * Corrections applied to Contentful entries when they are read.
 *
 * Some live pages exist only in Contentful and still carry FaithLock's former
 * prices, describe the Bible verse quiz as mandatory, or show broken links and
 * working notes. Until those entries are edited in Contentful, they are fixed
 * here (facts: seo-content/rules/FAITHLOCK_FACTS.md). Delete a correction once
 * its entry is fixed at the source.
 */

type Replacement = readonly [former: string, current: string]

// No other app on the site uses these amount/period pairs, nor this sentence.
const FORMER_FACTS: ReadonlyArray<Replacement> = [
  ['$4.99/week', '$6.99/week'],
  ['$24.99/year', '$39.99/year'],
  ['requires you to read a Bible verse', 'asks you to answer a Bible verse quiz or pray'],
]

/** Applies the replacements, in order, to every string of a value, rich text included. */
function replaceInStrings<T>(value: T, replacements: ReadonlyArray<Replacement>): T {
  if (typeof value === 'string') {
    return replacements.reduce(
      (text, [former, current]) => text.split(former).join(current),
      value as string
    ) as unknown as T
  }
  if (Array.isArray(value)) {
    return value.map((item) => replaceInStrings(item, replacements)) as unknown as T
  }
  // Plain objects only: leave dates and SDK class instances untouched.
  if (value && Object.getPrototypeOf(value) === Object.prototype) {
    return Object.fromEntries(
      Object.entries(value).map(([key, item]) => [key, replaceInStrings(item, replacements)])
    ) as T
  }
  return value
}

/** Replaces the former facts in every string of a value, rich text included. */
export function correctFormerFacts<T>(value: T): T {
  return replaceInStrings(value, FORMER_FACTS)
}

// These four articles link to each other through the path of their draft file.
const DRAFT_LINKS: ReadonlyArray<Replacement> = [
  ['## Internal Links', '## Related Resources'],
  ...['doomscrolling', 'instagram-addiction', 'tiktok-addiction', 'youtube-addiction'].map(
    (slug): Replacement => [
      `(/sessions/zen-ecstatic-mayer/mnt/outputs/faithlock-seo/day24-glossary/${slug}.md)`,
      `(/resources/${slug})`,
    ]
  ),
]

const DIGITAL_SABBATH_DEFINITION =
  'A digital sabbath is a weekly, intentional break from digital devices—smartphones, computers, tablets, and social media—rooted in the biblical principle of Sabbath rest.'

/** Broken links to replace in an article, by slug. */
const ARTICLE_REPLACEMENTS: Record<string, ReadonlyArray<Replacement>> = {
  doomscrolling: DRAFT_LINKS,
  'instagram-addiction': DRAFT_LINKS,
  'tiktok-addiction': DRAFT_LINKS,
  'youtube-addiction': DRAFT_LINKS,
  'social-media-addiction': [
    [
      '[How to Reduce Screen Time: A Faith-Based Approach](#)',
      '[How to Break Phone Addiction](/resources/how-to-break-phone-addiction)',
    ],
    [
      '[Bible Verses on Self-Control and Discipline](#)',
      '[Bible Verses About Self-Control](/resources/bible-verses-about-self-control)',
    ],
    [
      '[Digital Detox: Taking a Break from Social Media](#)',
      '[Christian Digital Detox: A Faith-Based Guide to Unplugging](/resources/digital-detox-christian)',
    ],
    ['[FaithLock Premium Features: Accountability and Tracking](#)', '[FaithLock Features](/features)'],
  ],
  nomophobia: [
    [
      '[Screen Time: Finding Balance in a Digital World](#)',
      '[Prayer for Technology Balance](/resources/prayer-for-technology-balance)',
    ],
    [
      '[Digital Detox: A Christian Guide](#)',
      '[Christian Digital Detox: A Faith-Based Guide to Unplugging](/resources/digital-detox-christian)',
    ],
    [
      '[Anxiety and Scripture: Biblical Perspectives](#)',
      '[Bible Verses About Anxiety](/resources/bible-verses-about-anxiety)',
    ],
    [
      '[Building Healthy Tech Habits](#)',
      '[How to Break Phone Addiction](/resources/how-to-break-phone-addiction)',
    ],
  ],
  'digital-sabbath': [
    [
      '- Understanding Digital Wellness and Scripture',
      '- [Prayer for Sabbath Rest](/resources/prayer-for-sabbath-rest)',
    ],
    [
      '- Screen Time and Spiritual Health',
      '- [How to Do a Digital Fast as a Christian](/resources/digital-fast-christian-guide)',
    ],
    [
      '- Building a Family Technology Plan',
      '- [Screen Time Guide for Christian Parents](/resources/screen-time-christian-parents)',
    ],
    [
      '- Prayer Practices for Modern Life',
      '- [Prayer for Technology Balance](/resources/prayer-for-technology-balance)',
    ],
  ],
}

type RichTextNode = { value?: string; content?: RichTextNode[] }

const nodeText = (node: RichTextNode): string =>
  (node.value ?? '') + (node.content ?? []).map(nodeText).join('')

/** Drops the working notes of an article, and the separator they leave at its end. */
function withoutWorkingNotes<B>(blocks: B[], textOf: (block: B) => string): B[] {
  const kept = blocks.filter((block) => !/^(?:## Metadata\n|\*\*Word Count:\*\*)/.test(textOf(block)))
  while (kept.length > 0 && textOf(kept[kept.length - 1]).trim() === '---') kept.pop()
  return kept
}

/** The article is either Markdown or a Rich Text document with one Markdown block per paragraph. */
function removeWorkingNotes(article: unknown): unknown {
  if (typeof article === 'string') {
    return withoutWorkingNotes(article.split('\n\n'), (block) => block).join('\n\n')
  }
  const content = (article as RichTextNode | undefined)?.content
  return Array.isArray(content)
    ? { ...(article as RichTextNode), content: withoutWorkingNotes(content, nodeText) }
    : article
}

/** Corrects a /resources entry: former facts, broken links and working notes. */
export function correctGlossaryFields(fields: Record<string, unknown>): Record<string, unknown> {
  const slug = fields.slug as string
  const corrected = replaceInStrings(correctFormerFacts(fields), ARTICLE_REPLACEMENTS[slug] ?? [])
  if (slug !== 'digital-sabbath') return corrected
  return {
    ...corrected,
    detailedExplanation: removeWorkingNotes(corrected.detailedExplanation),
    // This summary was cut from the top of the article, working notes included.
    shortDefinition: DIGITAL_SABBATH_DEFINITION,
  }
}

const FEATURE_CORRECTIONS: Record<string, Record<string, unknown>> = {
  'app-blocks-instagram-bible': {
    description:
      "<p>FaithLock uses Apple's Screen Time technology to block Instagram, TikTok, or any other app you select. To open a blocked app, you choose how to unlock it: answer a Bible verse quiz, or pray with a guided audio or written prayer.</p><p>FaithLock is free to download. Premium is $6.99/week or $39.99/year in the US App Store.</p>",
    benefits: [
      'You choose which apps to block',
      'Unlock with a Bible verse quiz or a prayer',
      'Schedule lock times for devotion, work, or family time',
      'Track your prayer streak and the verses you read',
    ],
    seoDescription:
      'FaithLock blocks Instagram, TikTok and other apps you choose on iPhone. Answer a Bible verse quiz or pray to unlock them.',
  },
  'bible-quiz-unlock-phone': {
    tagline: 'Answer a Bible verse quiz to open a blocked app',
    description:
      "<p>When you open an app you've blocked, FaithLock lets you choose how to unlock it. One way is the Bible verse quiz: a short moment with a verse before the app opens. The other is a prayer, guided in audio or written.</p><p>The quiz is optional. You can choose each time, or save your choice and change it later in your profile.</p>",
    howItWorks:
      '<h3>How the Bible Quiz Works:</h3><ol><li><strong>Open a blocked app</strong>: FaithLock asks how you would like to unlock it</li><li><strong>Choose the quiz</strong>: A Bible verse appears for you to read</li><li><strong>Reflect</strong>: Write a short thought about the verse</li><li><strong>Fill in the missing word</strong>: Complete the verse</li><li><strong>Unlock</strong>: Choose how long the app stays open</li></ol>',
    benefits: [
      'Read and reflect on a verse before you scroll',
      'Prefer to pray? Unlock with an audio or written prayer instead',
      'Save your favorite method, or choose each time',
      'Track the verses you read',
    ],
    seoDescription:
      'See how the FaithLock Bible verse quiz works: read a verse, reflect, and fill in the missing word to unlock an app. Prefer to pray? You can do that instead.',
  },
}

/** Overrides the inaccurate fields of a feature entry, and keeps all the others. */
export function correctFeature<E extends { fields: Record<string, unknown> }>(entry: E): E {
  const corrections = FEATURE_CORRECTIONS[entry.fields.slug as string]
  return corrections ? { ...entry, fields: { ...entry.fields, ...corrections } } : entry
}
