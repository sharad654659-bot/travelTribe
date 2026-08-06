import type { CalendarDate, CalendarDateRange } from '../../core/foundation/calendarDate'
import type { Currency, CurrencyCode } from '../../core/foundation/currency'
import type { Money } from '../../core/foundation/money'
import type { ExchangeRate } from '../../core/foundation/exchangeRate'
import { ttidFromString, type TTID } from '../../core/foundation/ttid'
import type { RecordMetadata } from '../../core/domain/recordMetadata'
import type { Destination, Trip, TripProfile, Membership, Traveler } from '../../core/domain/trip'
import type { ItineraryItem, ItineraryKind } from '../../core/domain/itineraryItem'
import type { Expense, Settlement, SettlementMethod } from '../../core/domain/expense'
import type { SplitMethod, SplitShare, ShareBasis } from '../../core/domain/splitMethod'
import type { Suggestion, SuggestionStatus, Vote, Comment } from '../../core/domain/suggestion'
import type { ChatMessage } from '../../core/domain/chatMessage'
import type { MediaRef, PlaceRef } from '../../core/domain/identifiers'

/**
 * Reconstructs typed domain objects from a pulled Supabase row's `payload` — the inverse
 * of `wirePayload.ts`'s `toWireValue`, applied per entity kind rather than generically
 * (unlike the push direction, a plain wire value doesn't self-announce "I'm a TTID" the
 * way a Swift field's static type does for `SyncCoding`'s decoder, so each field's
 * conversion has to be spelled out here once per entity — see the sync engine's pull
 * path, which calls exactly one of these per `EntityKind`).
 *
 * One genuine ambiguity: `Destination.id` is a plain random string, not a `TravelerID`-
 * style `TTID` — unlike every other `id`/`*ID` field in the domain model, it must NOT be
 * parsed as a TTID (`decodeDestination` below passes it through as a string, exactly
 * because a blanket "any field literally named `id` is a TTID" rule would wrongly parse
 * it and appear to succeed, since it happens to also be a valid uuid string).
 */

function isNullish(value: unknown): value is null | undefined {
  return value === null || value === undefined
}

function parseTTID<Tag extends string>(value: unknown): TTID<Tag> {
  if (typeof value !== 'string') throw new Error('Expected a TTID string on the wire')
  const parsed = ttidFromString<Tag>(value)
  if (parsed === undefined) throw new Error(`Malformed wire id: ${value}`)
  return parsed
}
function parseOptionalTTID<Tag extends string>(value: unknown): TTID<Tag> | undefined {
  return isNullish(value) ? undefined : parseTTID<Tag>(value)
}
function parseBigInt(value: unknown): bigint {
  if (typeof value !== 'number') throw new Error('Expected a number for a bigint wire field')
  return BigInt(value)
}
function parseDate(value: unknown): Date {
  if (typeof value !== 'string') throw new Error('Expected an ISO date string on the wire')
  return new Date(value)
}
function parseOptionalDate(value: unknown): Date | undefined {
  return isNullish(value) ? undefined : parseDate(value)
}

// --- Shared nested shapes ----------------------------------------------------------

function decodeMetadata(w: any): RecordMetadata {
  return {
    createdAt: parseDate(w.createdAt),
    lastModifiedAt: parseDate(w.lastModifiedAt),
    lastModifiedBy: parseTTID<'Traveler'>(w.lastModifiedBy),
    lamport: parseBigInt(w.lamport),
    deletedAt: parseOptionalDate(w.deletedAt),
  }
}

function decodeCurrency(w: any): Currency {
  return { code: w.code as CurrencyCode, minorUnitScale: w.minorUnitScale }
}

function decodeMoney(w: any): Money {
  return { minorUnits: parseBigInt(w.minorUnits), currency: decodeCurrency(w.currency) }
}
function decodeOptionalMoney(w: any): Money | undefined {
  return isNullish(w) ? undefined : decodeMoney(w)
}

function decodeCalendarDate(w: any): CalendarDate {
  return { year: w.year, month: w.month, day: w.day }
}
function decodeOptionalCalendarDate(w: any): CalendarDate | undefined {
  return isNullish(w) ? undefined : decodeCalendarDate(w)
}
function decodeCalendarDateRange(w: any): CalendarDateRange {
  return { start: decodeCalendarDate(w.start), end: decodeCalendarDate(w.end) }
}

function decodeMediaRef(w: any): MediaRef {
  return { id: parseTTID<'Media'>(w.id), remoteURL: w.remoteURL, contentType: w.contentType }
}
function decodeOptionalMediaRef(w: any): MediaRef | undefined {
  return isNullish(w) ? undefined : decodeMediaRef(w)
}

function decodePlaceRef(w: any): PlaceRef {
  return { name: w.name, latitude: w.latitude, longitude: w.longitude, address: w.address, externalID: w.externalID }
}
function decodeOptionalPlaceRef(w: any): PlaceRef | undefined {
  return isNullish(w) ? undefined : decodePlaceRef(w)
}

function decodeExchangeRate(w: any): ExchangeRate {
  return {
    from: w.from, to: w.to,
    numerator: parseBigInt(w.numerator), denominator: parseBigInt(w.denominator),
    asOf: parseDate(w.asOf), source: w.source,
  }
}
function decodeOptionalExchangeRate(w: any): ExchangeRate | undefined {
  return isNullish(w) ? undefined : decodeExchangeRate(w)
}

function decodeDestination(w: any): Destination {
  return {
    id: w.id as string, // NOT a TTID — see the module doc comment.
    name: w.name,
    countryCode: w.countryCode,
    place: decodeOptionalPlaceRef(w.place),
    arrival: decodeOptionalCalendarDate(w.arrival),
    departure: decodeOptionalCalendarDate(w.departure),
  }
}

function decodeTripProfile(w: any): TripProfile {
  return {
    nickname: w.nickname,
    avatar: decodeOptionalMediaRef(w.avatar),
    favoriteEmoji: w.favoriteEmoji,
    countryFlag: w.countryFlag,
    travelRole: w.travelRole,
    phoneNumber: w.phoneNumber,
  }
}

function decodeSplitMethod(w: any): SplitMethod {
  switch (w.kind) {
    case 'equal':
      return { kind: 'equal', participants: (w.participants as unknown[]).map((p) => parseTTID<'Traveler'>(p)) }
    case 'percentage':
      return {
        kind: 'percentage',
        shares: (w.shares as any[]).map((s) => ({ traveler: parseTTID<'Traveler'>(s.traveler), basisPoints: s.basisPoints })),
      }
    case 'custom':
      return {
        kind: 'custom',
        shares: (w.shares as any[]).map((s) => ({ traveler: parseTTID<'Traveler'>(s.traveler), minorUnits: parseBigInt(s.minorUnits) })),
      }
    case 'itemized':
      return {
        kind: 'itemized',
        lines: (w.lines as any[]).map((l) => ({
          id: l.id, label: l.label, minorUnits: parseBigInt(l.minorUnits),
          participants: (l.participants as unknown[]).map((p) => parseTTID<'Traveler'>(p)),
        })),
        taxMinorUnits: parseBigInt(w.taxMinorUnits),
        tipMinorUnits: parseBigInt(w.tipMinorUnits),
      }
    default:
      throw new Error(`Unknown split method kind: ${String(w.kind)}`)
  }
}

function decodeShareBasis(w: any): ShareBasis {
  switch (w.kind) {
    case 'equal': return { kind: 'equal', weight: parseBigInt(w.weight) }
    case 'percentage': return { kind: 'percentage', basisPoints: w.basisPoints }
    case 'exact': return { kind: 'exact' }
    case 'itemized':
      return {
        kind: 'itemized',
        subtotalMinorUnits: parseBigInt(w.subtotalMinorUnits),
        taxMinorUnits: parseBigInt(w.taxMinorUnits),
        tipMinorUnits: parseBigInt(w.tipMinorUnits),
      }
    default:
      throw new Error(`Unknown share basis kind: ${String(w.kind)}`)
  }
}

function decodeSplitShare(w: any): SplitShare {
  return { traveler: parseTTID<'Traveler'>(w.traveler), amount: decodeMoney(w.amount), basis: decodeShareBasis(w.basis) }
}

function decodeSettlementMethod(w: any): SettlementMethod {
  return w
}

function decodeItineraryKind(w: any): ItineraryKind {
  // FlightDetails/LodgingDetails/TransportDetails are all plain strings — no TTID,
  // bigint, or Date fields anywhere in this union, so it passes through unchanged.
  return w
}

function decodeSuggestionStatus(w: any): SuggestionStatus {
  if (w.kind === 'accepted') return { kind: 'accepted', itemID: parseTTID<'ItineraryItem'>(w.itemID) }
  return w
}

// --- Entities ------------------------------------------------------------------------

export function decodeTrip(w: any): Trip {
  return {
    id: parseTTID<'Trip'>(w.id),
    name: w.name,
    coverImage: decodeOptionalMediaRef(w.coverImage),
    dateRange: decodeCalendarDateRange(w.dateRange),
    homeTimeZoneID: w.homeTimeZoneID,
    destinations: ((w.destinations as any[]) ?? []).map(decodeDestination),
    baseCurrency: decodeCurrency(w.baseCurrency),
    budget: decodeOptionalMoney(w.budget),
    summary: w.summary,
    isArchived: w.isArchived,
    isFavorite: w.isFavorite,
    groupChatLink: w.groupChatLink,
    metadata: decodeMetadata(w.metadata),
  }
}

export function decodeMembership(w: any): Membership {
  return {
    id: parseTTID<'Membership'>(w.id),
    tripID: parseTTID<'Trip'>(w.tripID),
    travelerID: parseTTID<'Traveler'>(w.travelerID),
    role: w.role,
    profile: decodeTripProfile(w.profile ?? {}),
    joinedAt: parseDate(w.joinedAt),
    metadata: decodeMetadata(w.metadata),
  }
}

export function decodeTraveler(w: any): Traveler {
  return {
    id: parseTTID<'Traveler'>(w.id),
    displayName: w.displayName,
    email: w.email,
    avatar: decodeOptionalMediaRef(w.avatar),
    homeCountry: w.homeCountry,
    preferredCurrency: isNullish(w.preferredCurrency) ? undefined : decodeCurrency(w.preferredCurrency),
    preferredLanguage: w.preferredLanguage,
    metadata: decodeMetadata(w.metadata),
  }
}

export function decodeItineraryItem(w: any): ItineraryItem {
  return {
    id: parseTTID<'ItineraryItem'>(w.id),
    tripID: parseTTID<'Trip'>(w.tripID),
    kind: decodeItineraryKind(w.kind),
    title: w.title,
    startsAt: parseDate(w.startsAt),
    endsAt: parseOptionalDate(w.endsAt),
    timeZoneID: w.timeZoneID,
    day: decodeCalendarDate(w.day),
    place: decodeOptionalPlaceRef(w.place),
    cost: decodeOptionalMoney(w.cost),
    notes: w.notes,
    participants: ((w.participants as unknown[]) ?? []).map((p) => parseTTID<'Traveler'>(p)),
    orderKey: w.orderKey,
    originSuggestionID: parseOptionalTTID<'Suggestion'>(w.originSuggestionID),
    metadata: decodeMetadata(w.metadata),
  }
}

export function decodeExpense(w: any): Expense {
  return {
    id: parseTTID<'Expense'>(w.id),
    tripID: parseTTID<'Trip'>(w.tripID),
    title: w.title,
    originalAmount: decodeMoney(w.originalAmount),
    rateToTripCurrency: decodeOptionalExchangeRate(w.rateToTripCurrency),
    tripCurrencyAmount: decodeOptionalMoney(w.tripCurrencyAmount),
    paidBy: parseTTID<'Traveler'>(w.paidBy),
    method: decodeSplitMethod(w.method),
    shares: ((w.shares as any[]) ?? []).map(decodeSplitShare),
    incurredOn: decodeCalendarDate(w.incurredOn),
    category: w.category,
    receipts: ((w.receipts as any[]) ?? []).map(decodeMediaRef),
    notes: w.notes,
    metadata: decodeMetadata(w.metadata),
  }
}

export function decodeSettlement(w: any): Settlement {
  return {
    id: parseTTID<'Settlement'>(w.id),
    tripID: parseTTID<'Trip'>(w.tripID),
    from: parseTTID<'Traveler'>(w.from),
    to: parseTTID<'Traveler'>(w.to),
    amount: decodeMoney(w.amount),
    rateToTripCurrency: decodeOptionalExchangeRate(w.rateToTripCurrency),
    tripCurrencyAmount: decodeOptionalMoney(w.tripCurrencyAmount),
    settledOn: decodeCalendarDate(w.settledOn),
    method: decodeSettlementMethod(w.method),
    note: w.note,
    metadata: decodeMetadata(w.metadata),
  }
}

export function decodeSuggestion(w: any): Suggestion {
  return {
    id: parseTTID<'Suggestion'>(w.id),
    tripID: parseTTID<'Trip'>(w.tripID),
    authorID: parseTTID<'Traveler'>(w.authorID),
    kind: w.kind,
    title: w.title,
    details: w.details,
    photos: ((w.photos as any[]) ?? []).map(decodeMediaRef),
    estimatedCost: decodeOptionalMoney(w.estimatedCost),
    estimatedDuration: w.estimatedDuration,
    place: decodeOptionalPlaceRef(w.place),
    proposedDay: decodeOptionalCalendarDate(w.proposedDay),
    status: decodeSuggestionStatus(w.status),
    metadata: decodeMetadata(w.metadata),
  }
}

export function decodeVote(w: any): Vote {
  return {
    id: parseTTID<'Vote'>(w.id),
    suggestionID: parseTTID<'Suggestion'>(w.suggestionID),
    travelerID: parseTTID<'Traveler'>(w.travelerID),
    value: w.value,
    metadata: decodeMetadata(w.metadata),
  }
}

export function decodeComment(w: any): Comment {
  return {
    id: parseTTID<'Comment'>(w.id),
    suggestionID: parseTTID<'Suggestion'>(w.suggestionID),
    authorID: parseTTID<'Traveler'>(w.authorID),
    body: w.body,
    metadata: decodeMetadata(w.metadata),
  }
}

export function decodeChatMessage(w: any): ChatMessage {
  return {
    id: parseTTID<'ChatMessage'>(w.id),
    tripID: parseTTID<'Trip'>(w.tripID),
    authorID: parseTTID<'Traveler'>(w.authorID),
    body: w.body,
    sentAt: parseDate(w.sentAt),
    metadata: decodeMetadata(w.metadata),
  }
}
