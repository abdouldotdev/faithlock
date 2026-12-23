/**
 * Contentful holds two entries for some competitors ("opal" and
 * "faithlock-vs-opal"), and both point to /compare/faithlock-vs-opal. Listing
 * the raw entries printed the same link twice in the footer and on /compare.
 */

const PREFIX = 'faithlock-vs-'

/** Route segment of a comparison page, whatever form the CMS slug takes. */
export function getCompareSlug(slug: string): string {
  return slug.startsWith(PREFIX) ? slug : `${PREFIX}${slug}`
}

/**
 * One entry per comparison page, in the original order. When both forms exist,
 * keep the unprefixed one: it is the entry /compare/[slug] renders.
 */
export function uniqueCompetitors<E extends { fields: Record<string, unknown> }>(entries: E[]): E[] {
  const byPage = new Map<string, E>()
  for (const entry of entries) {
    const slug = entry.fields.slug as string
    const page = getCompareSlug(slug)
    if (!byPage.has(page) || slug !== page) byPage.set(page, entry)
  }
  return Array.from(byPage.values())
}

/**
 * Imported entries without real data carry "See website" as a price and
 * "Compare FaithLock vs <slug>" as a tagline. Return '' for those, so a page
 * never shows them to a visitor.
 */
export function withoutPlaceholder(value: unknown): string {
  const text = typeof value === 'string' ? value.trim() : ''
  return /^(?:see website|compare faithlock vs\b.*)$/i.test(text) ? '' : text
}

/** False for the entries whose features were never filled in. */
export function hasFeatureData(features: object | null | undefined): boolean {
  return Object.values(features ?? {}).some((value) => value !== undefined && value !== null && value !== '')
}
