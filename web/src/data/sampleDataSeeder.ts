import { calendarDate, calendarDateRange, addDays, type CalendarDate } from '../core/foundation/calendarDate'
import { Currencies } from '../core/foundation/currency'
import { money } from '../core/foundation/money'
import { initialRanks } from '../core/foundation/lexoRank'
import { generateTTID, type RandomSource, type TTID } from '../core/foundation/ttid'
import { createdMetadata } from '../core/domain/recordMetadata'
import type { Trip, Membership, TripProfile } from '../core/domain/trip'
import type { ItineraryItem } from '../core/domain/itineraryItem'
import type { Expense } from '../core/domain/expense'
import type { Suggestion, Vote, Comment } from '../core/domain/suggestion'
import type { ChatMessage } from '../core/domain/chatMessage'
import type { TravelerID, TripID } from '../core/domain/identifiers'
import { splitShares } from '../core/expense-engine/splitCalculator'
import { TripRepository } from './repositories/tripRepository'
import { MembershipRepository } from './repositories/membershipRepository'
import { ItineraryRepository } from './repositories/itineraryRepository'
import { ExpenseRepository } from './repositories/expenseRepository'
import { SuggestionRepository } from './repositories/suggestionRepository'
import { ChatRepository } from './repositories/chatRepository'

class CounterRandomSource implements RandomSource {
  private state: bigint
  constructor(seed: bigint) {
    this.state = seed
  }
  nextBits(bits: number): bigint {
    this.state += 0x9e3779b97f4a7c15n
    const mask = (1n << BigInt(bits)) - 1n
    return this.state & mask
  }
}

function seededId<Tag extends string>(seed: bigint): TTID<Tag> {
  return generateTTID<Tag>(1_800_000_000_000n, new CounterRandomSource(seed))
}

/** The seeded trip's id — stable across app launches so the demo trip is always found
 * at the same identifier, mirroring `SampleTripSeeder.tripID` in the native app. */
export const SAMPLE_TRIP_ID: TripID = seededId<'Trip'>(1n)

/**
 * The signed-in traveller's id. Milestone 1 has a single, fixed local identity — there's
 * no account system yet — so this is a deterministic constant rather than a randomly
 * generated one, exactly mirroring the native app's `SampleData.traveler(9_001, name:
 * "You")`. `currentTravelerContext.tsx` reads this same constant.
 */
export const CURRENT_USER_ID: TravelerID = seededId<'Traveler'>(9001n)
const YOU = CURRENT_USER_ID
const MIA: TravelerID = seededId<'Traveler'>(2n)
const LEO: TravelerID = seededId<'Traveler'>(3n)
const AVA: TravelerID = seededId<'Traveler'>(4n)

export interface SeedRepositories {
  tripRepository: TripRepository
  membershipRepository: MembershipRepository
  itineraryRepository: ItineraryRepository
  expenseRepository: ExpenseRepository
  suggestionRepository: SuggestionRepository
  chatRepository: ChatRepository
}

/**
 * Builds a rich demo trip on first launch — members, a multi-day itinerary, expenses in
 * two currencies, suggestions with votes/comments, and a few chat messages — so the app
 * opens onto something explorable. Mirrors `SampleTripSeeder.swift`.
 *
 * Anchors the trip to real "today" (like the native seeder) so the countdown/status
 * chip demo always looks current: departs two days out, runs ten days.
 */
export async function seedSampleData(repos: SeedRepositories, now: Date = new Date()): Promise<void> {
  const existing = await repos.tripRepository.trips({ includeArchived: true })
  if (existing.length > 0) return

  const today = calendarDate(now.getUTCFullYear(), now.getUTCMonth() + 1, now.getUTCDate()) ?? calendarDate(2027, 6, 8)!
  const start = addDays(today, 2)
  const dateRange = calendarDateRange(start, addDays(start, 10))!

  const trip: Trip = {
    id: SAMPLE_TRIP_ID,
    name: 'Italy Adventure 2027',
    coverImage: {
      id: seededId<'Media'>(9_500n),
      remoteURL: 'https://images.unsplash.com/photo-1552832230-c0197dd311b5?auto=format&fit=crop&w=1200&q=80',
      contentType: 'image/jpeg',
    },
    dateRange,
    homeTimeZoneID: 'Europe/Rome',
    destinations: [
      { id: 'rome', name: 'Rome' },
      { id: 'florence', name: 'Florence' },
      { id: 'venice', name: 'Venice' },
    ],
    baseCurrency: Currencies.eur,
    summary: '',
    isArchived: false,
    isFavorite: false,
    metadata: createdMetadata(YOU, now),
  }
  await repos.tripRepository.upsert(trip)

  await seedMembers(repos, trip.id, now)
  await seedItinerary(repos, trip.id, start, now)
  await seedExpenses(repos, trip.id, start, now)
  await seedChat(repos, trip.id, now)
  await seedSuggestions(repos, trip.id, now)
}

async function seedMembers(repos: SeedRepositories, tripID: TripID, now: Date): Promise<void> {
  const roster: { traveler: TravelerID; nickname: string; role: Membership['role']; emoji: string; phone?: string }[] = [
    { traveler: YOU, nickname: 'You', role: 'owner', emoji: '🧭' },
    { traveler: MIA, nickname: 'Mia', role: 'traveler', emoji: '📷', phone: '+39 320 111 2233' },
    { traveler: LEO, nickname: 'Leo', role: 'traveler', emoji: '🍕', phone: '+1 415 555 0134' },
    { traveler: AVA, nickname: 'Ava', role: 'traveler', emoji: '🎉', phone: '+44 7700 900123' },
  ]
  for (const [index, entry] of roster.entries()) {
    const profile: TripProfile = { nickname: entry.nickname, favoriteEmoji: entry.emoji, phoneNumber: entry.phone }
    const membership: Membership = {
      id: seededId<'Membership'>(50_000n + BigInt(index)),
      tripID,
      travelerID: entry.traveler,
      role: entry.role,
      profile,
      joinedAt: new Date(now.getTime() + index * 1000),
      metadata: createdMetadata(YOU, now),
    }
    await repos.membershipRepository.upsert(membership)
  }
}

function instant(start: CalendarDate, dayOffset: number, hour: number, minute: number): Date {
  const base = addDays(start, dayOffset)
  // Anchor to UTC noon on the day, then apply hour/minute — a simplification of the
  // native seeder's timezone-aware startOfDay, adequate for demo data.
  return new Date(Date.UTC(base.year, base.month - 1, base.day, hour, minute))
}

async function seedItinerary(repos: SeedRepositories, tripID: TripID, start: CalendarDate, now: Date): Promise<void> {
  const everyone = [YOU, MIA, LEO, AVA]
  const subset = [YOU, MIA]

  const items: { title: string; kind: ItineraryItem['kind']; dayOffset: number; hour: number; minute: number; participants: TravelerID[] }[] = [
    { title: 'Flight to Rome', kind: { kind: 'flight', details: { airline: 'ITA', flightNumber: 'AZ601', departureAirport: 'JFK', arrivalAirport: 'FCO' } }, dayOffset: 0, hour: 8, minute: 0, participants: everyone },
    { title: 'Hotel Artemide', kind: { kind: 'lodging', details: { propertyName: 'Hotel Artemide' } }, dayOffset: 0, hour: 15, minute: 0, participants: everyone },
    { title: 'Colosseum tour', kind: { kind: 'attraction' }, dayOffset: 1, hour: 9, minute: 30, participants: everyone },
    { title: 'Lunch at Roscioli', kind: { kind: 'restaurant' }, dayOffset: 1, hour: 13, minute: 0, participants: subset },
    { title: 'Train to Florence', kind: { kind: 'train', details: { operatorName: 'Trenitalia', reference: 'FR9520' } }, dayOffset: 3, hour: 10, minute: 0, participants: everyone },
    { title: 'Uffizi Gallery', kind: { kind: 'attraction' }, dayOffset: 4, hour: 10, minute: 0, participants: subset },
  ]

  const ranks = initialRanks(items.length)
  const built: ItineraryItem[] = items.map((entry, index) => {
    const startsAt = instant(start, entry.dayOffset, entry.hour, entry.minute)
    return {
      id: seededId<'ItineraryItem'>(30_000n + BigInt(index)),
      tripID,
      kind: entry.kind,
      title: entry.title,
      startsAt,
      endsAt: new Date(startsAt.getTime() + 90 * 60 * 1000),
      timeZoneID: 'Europe/Rome',
      day: addDays(start, entry.dayOffset),
      notes: '',
      participants: entry.participants,
      orderKey: ranks[index],
      metadata: createdMetadata(YOU, now),
    }
  })
  await repos.itineraryRepository.upsert(built)
}

async function seedExpenses(repos: SeedRepositories, tripID: TripID, start: CalendarDate, now: Date): Promise<void> {
  const entries: { title: string; amount: bigint; currency: typeof Currencies.eur; paidBy: TravelerID; category: Expense['category'] }[] = [
    { title: 'Hotel Artemide (2 nights)', amount: 42_000n, currency: Currencies.eur, paidBy: YOU, category: 'lodging' },
    { title: 'Group dinner', amount: 18_600n, currency: Currencies.eur, paidBy: MIA, category: 'meals' },
    { title: 'Colosseum tickets', amount: 6_400n, currency: Currencies.eur, paidBy: YOU, category: 'activities' },
  ]
  const party = [YOU, MIA, LEO, AVA]

  for (const [index, entry] of entries.entries()) {
    const method = { kind: 'equal' as const, participants: party }
    const originalAmount = money(entry.amount, entry.currency)
    const shares = splitShares(originalAmount, method, BigInt(index))
    const expense: Expense = {
      id: seededId<'Expense'>(40_000n + BigInt(index)),
      tripID,
      title: entry.title,
      originalAmount,
      paidBy: entry.paidBy,
      method,
      shares,
      incurredOn: addDays(start, index),
      category: entry.category,
      receipts: [],
      notes: '',
      metadata: createdMetadata(entry.paidBy, now),
    }
    await repos.expenseRepository.upsert(expense)
  }
}

async function seedChat(repos: SeedRepositories, tripID: TripID, now: Date): Promise<void> {
  const messages: { author: TravelerID; body: string; offsetSeconds: number }[] = [
    { author: MIA, body: 'So excited for Rome! 🇮🇹', offsetSeconds: -7200 },
    { author: LEO, body: "Same! Who's up for pizza the first night? 🍕", offsetSeconds: -6900 },
    { author: MIA, body: "Obviously 😄 I'll find a good spot near the hotel", offsetSeconds: -6600 },
  ]
  for (const [index, entry] of messages.entries()) {
    const sentAt = new Date(now.getTime() + entry.offsetSeconds * 1000)
    const message: ChatMessage = {
      id: seededId<'ChatMessage'>(60_000n + BigInt(index)),
      tripID,
      authorID: entry.author,
      body: entry.body,
      sentAt,
      metadata: createdMetadata(entry.author, sentAt),
    }
    await repos.chatRepository.send(message)
  }
}

async function seedSuggestions(repos: SeedRepositories, tripID: TripID, now: Date): Promise<void> {
  const gelato: Suggestion = {
    id: seededId<'Suggestion'>(70_000n),
    tripID,
    authorID: MIA,
    kind: 'hiddenGem',
    title: 'Gelateria dei Gracchi',
    details: 'Tiny place near the Vatican, incredible pistachio 🍨',
    photos: [],
    estimatedCost: money(500n, Currencies.eur),
    estimatedDuration: 1200,
    place: { name: 'Gelateria dei Gracchi, Rome', latitude: 0, longitude: 0 },
    status: { kind: 'open' },
    metadata: createdMetadata(MIA, now),
  }
  const market: Suggestion = {
    id: seededId<'Suggestion'>(70_001n),
    tripID,
    authorID: LEO,
    kind: 'shopping',
    title: "Campo de' Fiori Market",
    details: 'Morning market for produce and souvenirs',
    photos: [],
    estimatedDuration: 3600,
    place: { name: "Campo de' Fiori, Rome", latitude: 0, longitude: 0 },
    status: { kind: 'open' },
    metadata: createdMetadata(LEO, now),
  }
  const sunset: Suggestion = {
    id: seededId<'Suggestion'>(70_002n),
    tripID,
    authorID: AVA,
    kind: 'scenicRoute',
    title: 'Sunset at Gianicolo Hill',
    details: 'Best skyline view in Rome, free!',
    photos: [],
    estimatedDuration: 2700,
    status: { kind: 'open' },
    metadata: createdMetadata(AVA, now),
  }
  for (const suggestion of [gelato, market, sunset]) {
    await repos.suggestionRepository.upsert(suggestion)
  }

  const votes: { suggestion: Suggestion; traveler: TravelerID; value: Vote['value'] }[] = [
    { suggestion: gelato, traveler: YOU, value: 'up' }, { suggestion: gelato, traveler: LEO, value: 'up' }, { suggestion: gelato, traveler: AVA, value: 'up' },
    { suggestion: market, traveler: YOU, value: 'up' },
    { suggestion: sunset, traveler: YOU, value: 'up' }, { suggestion: sunset, traveler: MIA, value: 'up' }, { suggestion: sunset, traveler: LEO, value: 'down' },
  ]
  for (const [index, entry] of votes.entries()) {
    const vote: Vote = {
      id: seededId<'Vote'>(71_000n + BigInt(index)),
      suggestionID: entry.suggestion.id,
      travelerID: entry.traveler,
      value: entry.value,
      metadata: createdMetadata(entry.traveler, now),
    }
    await repos.suggestionRepository.upsertVote(vote)
  }

  const comment: Comment = {
    id: seededId<'Comment'>(72_000n),
    suggestionID: gelato.id,
    authorID: LEO,
    body: "Yes! Been there before, it's amazing",
    metadata: createdMetadata(LEO, now),
  }
  await repos.suggestionRepository.upsertComment(comment)
}
