import { generateTTIDNow } from '../core/foundation/ttid'
import type { MediaRef } from '../core/domain/identifiers'

interface WikipediaSummary {
  originalimage?: { source: string }
  thumbnail?: { source: string }
}

/** Looks up a representative photo for a destination via Wikipedia's key-free REST
 * summary API. Resolves to `undefined` on any error, timeout, or missing image — callers
 * fall back to the existing placeholder tile, no special-casing needed. */
export async function fetchDestinationImage(name: string): Promise<MediaRef | undefined> {
  const trimmed = name.trim()
  if (trimmed.length === 0) return undefined

  try {
    const response = await fetch(
      `https://en.wikipedia.org/api/rest_v1/page/summary/${encodeURIComponent(trimmed)}`,
      { signal: AbortSignal.timeout(5000) }
    )
    if (!response.ok) return undefined

    const data = (await response.json()) as WikipediaSummary
    const source = data.originalimage?.source ?? data.thumbnail?.source
    if (source === undefined) return undefined

    return {
      id: generateTTIDNow<'Media'>(),
      remoteURL: source,
      contentType: 'image/jpeg',
    }
  } catch {
    return undefined
  }
}
