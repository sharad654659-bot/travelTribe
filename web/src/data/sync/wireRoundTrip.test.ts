import { describe, expect, it } from 'vitest'
import { deterministicId } from '../../core/test-support/deterministicIds'
import { createdMetadata } from '../../core/domain/recordMetadata'
import { currencyCode, type Currency } from '../../core/foundation/currency'
import type { Trip, Membership, Traveler } from '../../core/domain/trip'
import type { ItineraryItem } from '../../core/domain/itineraryItem'
import type { Expense, Settlement } from '../../core/domain/expense'
import type { Suggestion, Vote, Comment } from '../../core/domain/suggestion'
import type { ChatMessage } from '../../core/domain/chatMessage'
import { stringifyForSync } from './syncCoding'
import { toWireValue } from './wirePayload'
import {
  decodeChatMessage, decodeComment, decodeExpense, decodeItineraryItem, decodeMembership,
  decodeSettlement, decodeSuggestion, decodeTraveler, decodeTrip, decodeVote,
} from './wireDecode'

/**
 * Proves the push encoder (`toWireValue` + `stringifyForSync`) and the pull decoder
 * (`wireDecode.ts`) are exact inverses of each other for every entity kind — self-
 * consistency for what this app itself writes and reads, exercised without a live
 * Supabase project (mirrors native's `SupabaseSyncEngineWireRowTests`, which is likewise
 * a pure/offline test of the wire-row shape). This does NOT prove native and web produce
 * byte-identical payloads for the same logical entity — see `wirePayload.ts`'s doc
 * comment on that being a documented, accepted trade-off — only that a round trip
 * through this platform's own encode/decode pair is lossless.
 */
function roundTrip<T>(value: T): unknown {
  return JSON.parse(stringifyForSync(toWireValue(value))) as unknown
}

const now = new Date('2027-06-12T09:30:00.500Z')
const author = deterministicId<'Traveler'>(1n)

function currency(code: string, minorUnitScale = 2): Currency {
  return { code: currencyCode(code)!, minorUnitScale }
}
const eur = currency('EUR')
const usd = currency('USD')

describe('wire round trip', () => {
  it('Trip', () => {
    const trip: Trip = {
      id: deterministicId<'Trip'>(1n),
      name: 'Italy Adventure',
      coverImage: { id: deterministicId<'Media'>(1n), remoteURL: 'https://example.com/a.jpg', contentType: 'image/jpeg' },
      dateRange: { start: { year: 2027, month: 6, day: 10 }, end: { year: 2027, month: 6, day: 20 } },
      homeTimeZoneID: 'Europe/Rome',
      destinations: [{ id: 'rome', name: 'Rome', arrival: { year: 2027, month: 6, day: 10 } }],
      baseCurrency: eur,
      budget: { minorUnits: 500_000n, currency: eur },
      summary: 'A trip through Italy',
      isArchived: false,
      isFavorite: true,
      groupChatLink: 'https://chat.example.com/x',
      metadata: createdMetadata(author, now),
    }
    expect(decodeTrip(roundTrip(trip))).toEqual(trip)
  })

  it('Membership', () => {
    const membership: Membership = {
      id: deterministicId<'Membership'>(1n),
      tripID: deterministicId<'Trip'>(1n),
      travelerID: author,
      role: 'organizer',
      profile: { nickname: 'Al', favoriteEmoji: '🧭', travelRole: { kind: 'custom', title: 'Snacc Officer' } },
      joinedAt: now,
      metadata: createdMetadata(author, now),
    }
    expect(decodeMembership(roundTrip(membership))).toEqual(membership)
  })

  it('Traveler', () => {
    const traveler: Traveler = {
      id: author,
      displayName: 'Alex',
      email: 'alex@example.com',
      preferredCurrency: usd,
      metadata: createdMetadata(author, now),
    }
    expect(decodeTraveler(roundTrip(traveler))).toEqual(traveler)
  })

  it('ItineraryItem (flight kind)', () => {
    const item: ItineraryItem = {
      id: deterministicId<'ItineraryItem'>(1n),
      tripID: deterministicId<'Trip'>(1n),
      kind: {
        kind: 'flight',
        details: { airline: 'ITA', flightNumber: 'AZ100', departureAirport: 'JFK', arrivalAirport: 'FCO' },
      },
      title: 'Flight to Rome',
      startsAt: now,
      endsAt: new Date(now.getTime() + 3600_000),
      timeZoneID: 'Europe/Rome',
      day: { year: 2027, month: 6, day: 10 },
      place: { name: 'FCO', latitude: 41.8, longitude: 12.25 },
      cost: { minorUnits: 45_000n, currency: eur },
      notes: 'Window seat',
      participants: [author, deterministicId<'Traveler'>(2n)],
      orderKey: 'M' as ItineraryItem['orderKey'],
      originSuggestionID: deterministicId<'Suggestion'>(1n),
      metadata: createdMetadata(author, now),
    }
    expect(decodeItineraryItem(roundTrip(item))).toEqual(item)
  })

  it('Expense (itemized split)', () => {
    const expense: Expense = {
      id: deterministicId<'Expense'>(1n),
      tripID: deterministicId<'Trip'>(1n),
      title: 'Group dinner',
      originalAmount: { minorUnits: 12_000n, currency: eur },
      rateToTripCurrency: {
        from: usd.code, to: eur.code, numerator: 9n, denominator: 10n, asOf: now,
        source: { kind: 'provider', name: 'ecb' },
      },
      tripCurrencyAmount: { minorUnits: 10_800n, currency: eur },
      paidBy: author,
      method: {
        kind: 'itemized',
        lines: [{ id: 'pasta', label: 'Pasta', minorUnits: 6_000n, participants: [author] }],
        taxMinorUnits: 500n,
        tipMinorUnits: 1_000n,
      },
      shares: [{
        traveler: author,
        amount: { minorUnits: 12_000n, currency: eur },
        basis: { kind: 'itemized', subtotalMinorUnits: 6_000n, taxMinorUnits: 500n, tipMinorUnits: 1_000n },
      }],
      incurredOn: { year: 2027, month: 6, day: 12 },
      category: 'meals',
      receipts: [{ id: deterministicId<'Media'>(2n), contentType: 'image/jpeg' }],
      notes: '',
      metadata: createdMetadata(author, now),
    }
    expect(decodeExpense(roundTrip(expense))).toEqual(expense)
  })

  it('Settlement', () => {
    const settlement: Settlement = {
      id: deterministicId<'Settlement'>(1n),
      tripID: deterministicId<'Trip'>(1n),
      from: author,
      to: deterministicId<'Traveler'>(2n),
      amount: { minorUnits: 3_000n, currency: eur },
      settledOn: { year: 2027, month: 6, day: 15 },
      method: { kind: 'app', name: 'Venmo' },
      note: 'Dinner split',
      metadata: createdMetadata(author, now),
    }
    expect(decodeSettlement(roundTrip(settlement))).toEqual(settlement)
  })

  it('Suggestion (accepted status)', () => {
    const suggestion: Suggestion = {
      id: deterministicId<'Suggestion'>(1n),
      tripID: deterministicId<'Trip'>(1n),
      authorID: author,
      kind: 'restaurant',
      title: 'Try this trattoria',
      details: 'Great carbonara',
      photos: [{ id: deterministicId<'Media'>(3n), contentType: 'image/jpeg' }],
      estimatedCost: { minorUnits: 4_000n, currency: eur },
      place: { name: 'Trattoria', latitude: 41.9, longitude: 12.5 },
      proposedDay: { year: 2027, month: 6, day: 13 },
      status: { kind: 'accepted', itemID: deterministicId<'ItineraryItem'>(1n) },
      metadata: createdMetadata(author, now),
    }
    expect(decodeSuggestion(roundTrip(suggestion))).toEqual(suggestion)
  })

  it('Vote', () => {
    const vote: Vote = {
      id: deterministicId<'Vote'>(1n),
      suggestionID: deterministicId<'Suggestion'>(1n),
      travelerID: author,
      value: 'up',
      metadata: createdMetadata(author, now),
    }
    expect(decodeVote(roundTrip(vote))).toEqual(vote)
  })

  it('Comment', () => {
    const comment: Comment = {
      id: deterministicId<'Comment'>(1n),
      suggestionID: deterministicId<'Suggestion'>(1n),
      authorID: author,
      body: 'Sounds great!',
      metadata: createdMetadata(author, now),
    }
    expect(decodeComment(roundTrip(comment))).toEqual(comment)
  })

  it('ChatMessage', () => {
    const message: ChatMessage = {
      id: deterministicId<'ChatMessage'>(1n),
      tripID: deterministicId<'Trip'>(1n),
      authorID: author,
      body: 'See you at the airport!',
      sentAt: now,
      metadata: createdMetadata(author, now),
    }
    expect(decodeChatMessage(roundTrip(message))).toEqual(message)
  })
})
