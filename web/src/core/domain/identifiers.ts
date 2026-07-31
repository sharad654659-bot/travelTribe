import type { TTID } from '../foundation/ttid'

// Tagged aliases — each gives TTID a distinct type, so an expense identifier cannot be
// passed where a trip identifier is expected.
export type TripID = TTID<'Trip'>
export type TravelerID = TTID<'Traveler'>
export type MembershipID = TTID<'Membership'>
export type ItineraryItemID = TTID<'ItineraryItem'>
export type SuggestionID = TTID<'Suggestion'>
export type VoteID = TTID<'Vote'>
export type CommentID = TTID<'Comment'>
export type ExpenseID = TTID<'Expense'>
export type SettlementID = TTID<'Settlement'>
export type ChatMessageID = TTID<'ChatMessage'>
export type MediaID = TTID<'Media'>
export type MutationID = TTID<'Mutation'>

/**
 * A handle to a photo, receipt scan, or avatar. Deliberately opaque: the domain never
 * holds raw image bytes, which keeps these types small enough to sync cheaply and makes
 * swapping local storage for a CDN a change in one layer.
 */
export interface MediaRef {
  readonly id: MediaID
  /** Populated once the asset has been uploaded; undefined while it exists only locally. */
  readonly remoteURL?: string
  readonly contentType: string
}

/** A point on the map, stored as plain coordinates — no map-SDK type in the domain. */
export interface PlaceRef {
  readonly name: string
  readonly latitude: number
  readonly longitude: number
  readonly address?: string
  /** Provider identifier (Apple or Google), kept for deep links and refreshes. */
  readonly externalID?: string
}

/** An ISO 3166-1 alpha-2 country code. */
export type CountryCode = string & { readonly __brand: 'CountryCode' }

export function countryCode(raw: string): CountryCode | undefined {
  const normalized = raw.toUpperCase()
  if (normalized.length !== 2) return undefined
  for (let i = 0; i < 2; i++) {
    const c = normalized.charCodeAt(i)
    if (c < 65 || c > 90) return undefined
  }
  return normalized as CountryCode
}

/** Regional-indicator pair, e.g. "IT" -> the Italian flag. */
export function countryFlagEmoji(code: CountryCode): string {
  return Array.from(code)
    .map((c) => String.fromCodePoint(c.charCodeAt(0) + 127_397))
    .join('')
}
