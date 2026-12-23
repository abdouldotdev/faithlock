/**
 * Factual corrections applied to Contentful entries when they are read.
 *
 * Some live pages exist only in Contentful and still carry FaithLock's former
 * prices, or describe the Bible verse quiz as mandatory. Until those entries
 * are edited in Contentful, the facts from seo-content/rules/FAITHLOCK_FACTS.md
 * are applied here. Delete a correction once its entry is fixed at the source.
 */

// No other app on the site uses these amount/period pairs, nor this sentence.
const FORMER_FACTS: ReadonlyArray<readonly [string, string]> = [
  ['$4.99/week', '$6.99/week'],
  ['$24.99/year', '$39.99/year'],
  ['requires you to read a Bible verse', 'asks you to answer a Bible verse quiz or pray'],
]

/** Replaces the former facts in every string of a value, rich text included. */
export function correctFormerFacts<T>(value: T): T {
  if (typeof value === 'string') {
    return FORMER_FACTS.reduce(
      (text, [former, current]) => text.split(former).join(current),
      value as string
    ) as unknown as T
  }
  if (Array.isArray(value)) return value.map((item) => correctFormerFacts(item)) as unknown as T
  // Plain objects only: leave dates and SDK class instances untouched.
  if (value && Object.getPrototypeOf(value) === Object.prototype) {
    return Object.fromEntries(
      Object.entries(value).map(([key, item]) => [key, correctFormerFacts(item)])
    ) as T
  }
  return value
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
