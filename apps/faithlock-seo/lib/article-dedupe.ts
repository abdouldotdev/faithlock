/**
 * Keeps the /resources template from printing the same text twice.
 *
 * `shortDefinition` and `faqs` are extracted from the article body (see
 * lib/local-content.ts), so rendering them around that body repeated the first
 * section and the whole FAQ on almost every page. The template asks here what
 * the body already says, and only shows what would otherwise be missing.
 *
 * No runtime imports: tests load this module with
 * `node --experimental-strip-types`.
 */

interface Faq {
  question: string
  answer: string
}

/** Text as a reader sees it: no markup, punctuation, case or line breaks. */
function toComparable(text: string): string {
  return text
    .replace(/!?\[([^\]]*)\]\([^)]*\)/g, '$1') // links and images: keep the label
    .replace(/<[^>]*>/g, ' ') // HTML tags
    .replace(/&(?:#x?[0-9a-f]+|[a-z]+);/gi, '') // HTML entities
    .toLowerCase()
    .replace(/['’]/g, '')
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim()
}

/**
 * Extracts are cut to a length, so they can end in the middle of a link or a
 * word. Drop that last fragment before comparing.
 */
function withoutCutEnd(text: string): string {
  return text.replace(/\[[^\]]*(?:\]\([^)]*)?$/, '').replace(/\S+\s*$/, '')
}

function bodyContains(comparableBody: string, extract: string): boolean {
  const comparable = toComparable(withoutCutEnd(extract)) || toComparable(extract)
  return comparable.length > 0 && comparableBody.includes(comparable)
}

/** True when the article body already contains the whole summary. */
export function bodyRepeatsSummary(summary: string, body: string): boolean {
  return bodyContains(toComparable(body), summary)
}

/** The FAQs a reader would miss if only the article body were shown. */
export function faqsMissingFromBody<T extends Faq>(faqs: T[], body: string): T[] {
  const comparableBody = toComparable(body)
  return faqs.filter(
    (faq) =>
      !comparableBody.includes(toComparable(faq.question)) ||
      !bodyContains(comparableBody, faq.answer)
  )
}

const FAQ_TITLE = '(?:Frequently Asked Questions|FAQs?\\b)'

/** True when the body has its own FAQ section, in Markdown or in HTML. */
export function hasFaqHeading(body: string): boolean {
  return new RegExp(`^## +\\**${FAQ_TITLE}|<h2>\\s*(?:<strong>)?${FAQ_TITLE}`, 'im').test(body)
}

/**
 * Gives that FAQ heading, once rendered, the `faqs` anchor the table of
 * contents points to. HTML without a FAQ heading is returned unchanged.
 */
export function anchorFaqHeading(html: string): string {
  return html.replace(new RegExp(`<h2>(?=\\s*(?:<strong>)?${FAQ_TITLE})`, 'i'), '<h2 id="faqs">')
}
