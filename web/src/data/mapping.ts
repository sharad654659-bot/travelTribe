import { calendarDate, daysSinceEpoch, calendarDateFromDaysSinceEpoch, type CalendarDate } from '../core/foundation/calendarDate'
import type { Currency, CurrencyCode } from '../core/foundation/currency'
import { money } from '../core/foundation/money'
import type { LexoRank } from '../core/foundation/lexoRank'
import { ttidFromString, ttidToString, type TTID } from '../core/foundation/ttid'
import type { RecordMetadata } from '../core/domain/recordMetadata'
import type { Trip, Traveler } from '../core/domain/trip'
import type { Membership } from '../core/domain/trip'
import type { ItineraryItem } from '../core/domain/itineraryItem'
import type { Expense, Settlement } from '../core/domain/expense'
import type { Suggestion, Vote, Comment } from '../core/domain/suggestion'
import type { ChatMessage } from '../core/domain/chatMessage'
import type { Mutation, EntityKind, MutationOperation } from '../core/domain/mutation'
import type { MutationID } from '../core/domain/identifiers'
import type {
  StoredChatMessage, StoredComment, StoredExpense, StoredItineraryItem, StoredMembership,
  StoredMetadata, StoredMutation, StoredSettlement, StoredSuggestion, StoredTraveler, StoredTrip,
  StoredVote,
} from './db'

function id<Tag extends string>(value: TTID<Tag>): string {
  return ttidToString(value)
}
function parseId<Tag extends string>(value: string): TTID<Tag> {
  const parsed = ttidFromString<Tag>(value)
  if (parsed === undefined) throw new Error(`Malformed stored id: ${value}`)
  return parsed
}

export function toStoredMetadata(m: RecordMetadata): StoredMetadata {
  return {
    createdAt: m.createdAt,
    lastModifiedAt: m.lastModifiedAt,
    lastModifiedBy: id(m.lastModifiedBy),
    lamport: m.lamport,
    deletedAt: m.deletedAt,
  }
}

export function fromStoredMetadata(s: StoredMetadata): RecordMetadata {
  return {
    createdAt: s.createdAt,
    lastModifiedAt: s.lastModifiedAt,
    lastModifiedBy: parseId(s.lastModifiedBy),
    lamport: s.lamport,
    deletedAt: s.deletedAt,
  }
}

function currencyOf(code: string, scale: number): Currency {
  return { code: code as CurrencyCode, minorUnitScale: scale }
}

function dayToParts(day: CalendarDate): { year: number; month: number; day: number } {
  return { year: day.year, month: day.month, day: day.day }
}
function partsToDay(year: number, month: number, day: number): CalendarDate {
  return calendarDate(year, month, day) ?? calendarDateFromDaysSinceEpoch(daysSinceEpoch({ year, month, day }))
}

// --- Trip --------------------------------------------------------------------------

export function toStoredTrip(trip: Trip): StoredTrip {
  return {
    id: id(trip.id),
    name: trip.name,
    coverImage: trip.coverImage,
    dateRangeStartDays: daysSinceEpoch(trip.dateRange.start),
    dateRangeEndDays: daysSinceEpoch(trip.dateRange.end),
    homeTimeZoneID: trip.homeTimeZoneID,
    destinations: trip.destinations,
    baseCurrencyCode: trip.baseCurrency.code,
    baseCurrencyScale: trip.baseCurrency.minorUnitScale,
    budgetMinorUnits: trip.budget?.minorUnits,
    summary: trip.summary,
    isArchived: trip.isArchived,
    isFavorite: trip.isFavorite,
    groupChatLink: trip.groupChatLink,
    metadata: toStoredMetadata(trip.metadata),
  }
}

export function fromStoredTrip(s: StoredTrip): Trip {
  const baseCurrency = currencyOf(s.baseCurrencyCode, s.baseCurrencyScale)
  return {
    id: parseId(s.id),
    name: s.name,
    coverImage: s.coverImage as Trip['coverImage'],
    dateRange: {
      start: calendarDateFromDaysSinceEpoch(s.dateRangeStartDays),
      end: calendarDateFromDaysSinceEpoch(s.dateRangeEndDays),
    },
    homeTimeZoneID: s.homeTimeZoneID,
    destinations: s.destinations as Trip['destinations'],
    baseCurrency,
    budget: s.budgetMinorUnits !== undefined ? money(s.budgetMinorUnits, baseCurrency) : undefined,
    summary: s.summary,
    isArchived: s.isArchived,
    isFavorite: s.isFavorite,
    groupChatLink: s.groupChatLink,
    metadata: fromStoredMetadata(s.metadata),
  }
}

// --- Traveler --------------------------------------------------------------------------

export function toStoredTraveler(t: Traveler): StoredTraveler {
  return {
    id: id(t.id),
    displayName: t.displayName,
    email: t.email,
    avatar: t.avatar,
    homeCountry: t.homeCountry,
    preferredCurrency: t.preferredCurrency,
    preferredLanguage: t.preferredLanguage,
    metadata: toStoredMetadata(t.metadata),
  }
}

export function fromStoredTraveler(s: StoredTraveler): Traveler {
  return {
    id: parseId(s.id),
    displayName: s.displayName,
    email: s.email,
    avatar: s.avatar as Traveler['avatar'],
    homeCountry: s.homeCountry as Traveler['homeCountry'],
    preferredCurrency: s.preferredCurrency as Traveler['preferredCurrency'],
    preferredLanguage: s.preferredLanguage,
    metadata: fromStoredMetadata(s.metadata),
  }
}

// --- Membership ----------------------------------------------------------------------

export function toStoredMembership(m: Membership): StoredMembership {
  return {
    id: id(m.id),
    tripID: id(m.tripID),
    travelerID: id(m.travelerID),
    role: m.role,
    profile: m.profile,
    joinedAt: m.joinedAt,
    metadata: toStoredMetadata(m.metadata),
  }
}

export function fromStoredMembership(s: StoredMembership): Membership {
  return {
    id: parseId(s.id),
    tripID: parseId(s.tripID),
    travelerID: parseId(s.travelerID),
    role: s.role as Membership['role'],
    profile: s.profile as Membership['profile'],
    joinedAt: s.joinedAt,
    metadata: fromStoredMetadata(s.metadata),
  }
}

// --- ItineraryItem ---------------------------------------------------------------------

export function toStoredItineraryItem(item: ItineraryItem): StoredItineraryItem {
  const dayParts = dayToParts(item.day)
  return {
    id: id(item.id),
    tripID: id(item.tripID),
    kind: item.kind,
    title: item.title,
    startsAt: item.startsAt,
    endsAt: item.endsAt,
    timeZoneID: item.timeZoneID,
    dayYear: dayParts.year,
    dayMonth: dayParts.month,
    dayDay: dayParts.day,
    place: item.place,
    costMinorUnits: item.cost?.minorUnits,
    costCurrencyCode: item.cost?.currency.code,
    costCurrencyScale: item.cost?.currency.minorUnitScale,
    notes: item.notes,
    participants: item.participants.map((p) => id(p)),
    orderKey: item.orderKey,
    originSuggestionID: item.originSuggestionID !== undefined ? id(item.originSuggestionID) : undefined,
    metadata: toStoredMetadata(item.metadata),
  }
}

export function fromStoredItineraryItem(s: StoredItineraryItem): ItineraryItem {
  const cost = s.costMinorUnits !== undefined && s.costCurrencyCode !== undefined && s.costCurrencyScale !== undefined
    ? money(s.costMinorUnits, currencyOf(s.costCurrencyCode, s.costCurrencyScale))
    : undefined
  return {
    id: parseId(s.id),
    tripID: parseId(s.tripID),
    kind: s.kind as ItineraryItem['kind'],
    title: s.title,
    startsAt: s.startsAt,
    endsAt: s.endsAt,
    timeZoneID: s.timeZoneID,
    day: partsToDay(s.dayYear, s.dayMonth, s.dayDay),
    place: s.place as ItineraryItem['place'],
    cost,
    notes: s.notes,
    participants: s.participants.map((p) => parseId(p)),
    orderKey: s.orderKey as LexoRank,
    originSuggestionID: s.originSuggestionID !== undefined ? parseId(s.originSuggestionID) : undefined,
    metadata: fromStoredMetadata(s.metadata),
  }
}

// --- Expense / Settlement ----------------------------------------------------------------

export function toStoredExpense(expense: Expense): StoredExpense {
  const incurred = dayToParts(expense.incurredOn)
  return {
    id: id(expense.id),
    tripID: id(expense.tripID),
    title: expense.title,
    originalAmountMinorUnits: expense.originalAmount.minorUnits,
    originalAmountCurrencyCode: expense.originalAmount.currency.code,
    originalAmountCurrencyScale: expense.originalAmount.currency.minorUnitScale,
    rateToTripCurrency: expense.rateToTripCurrency,
    tripCurrencyAmountMinorUnits: expense.tripCurrencyAmount?.minorUnits,
    tripCurrencyAmountCurrencyCode: expense.tripCurrencyAmount?.currency.code,
    tripCurrencyAmountCurrencyScale: expense.tripCurrencyAmount?.currency.minorUnitScale,
    paidBy: id(expense.paidBy),
    method: expense.method,
    shares: expense.shares.map((s) => ({ ...s, traveler: id(s.traveler) })),
    incurredOnYear: incurred.year,
    incurredOnMonth: incurred.month,
    incurredOnDay: incurred.day,
    category: expense.category,
    receipts: expense.receipts,
    notes: expense.notes,
    metadata: toStoredMetadata(expense.metadata),
  }
}

export function fromStoredExpense(s: StoredExpense): Expense {
  const originalAmount = money(s.originalAmountMinorUnits, currencyOf(s.originalAmountCurrencyCode, s.originalAmountCurrencyScale))
  const tripCurrencyAmount = s.tripCurrencyAmountMinorUnits !== undefined
    && s.tripCurrencyAmountCurrencyCode !== undefined && s.tripCurrencyAmountCurrencyScale !== undefined
    ? money(s.tripCurrencyAmountMinorUnits, currencyOf(s.tripCurrencyAmountCurrencyCode, s.tripCurrencyAmountCurrencyScale))
    : undefined
  return {
    id: parseId(s.id),
    tripID: parseId(s.tripID),
    title: s.title,
    originalAmount,
    rateToTripCurrency: s.rateToTripCurrency as Expense['rateToTripCurrency'],
    tripCurrencyAmount,
    paidBy: parseId(s.paidBy),
    method: s.method as Expense['method'],
    shares: (s.shares as Array<Record<string, unknown>>).map((share) => ({
      ...share,
      traveler: parseId(share.traveler as string),
    })) as Expense['shares'],
    incurredOn: partsToDay(s.incurredOnYear, s.incurredOnMonth, s.incurredOnDay),
    category: s.category as Expense['category'],
    receipts: s.receipts as Expense['receipts'],
    notes: s.notes,
    metadata: fromStoredMetadata(s.metadata),
  }
}

export function toStoredSettlement(settlement: Settlement): StoredSettlement {
  const settledOn = dayToParts(settlement.settledOn)
  return {
    id: id(settlement.id),
    tripID: id(settlement.tripID),
    from: id(settlement.from),
    to: id(settlement.to),
    amountMinorUnits: settlement.amount.minorUnits,
    amountCurrencyCode: settlement.amount.currency.code,
    amountCurrencyScale: settlement.amount.currency.minorUnitScale,
    rateToTripCurrency: settlement.rateToTripCurrency,
    tripCurrencyAmountMinorUnits: settlement.tripCurrencyAmount?.minorUnits,
    tripCurrencyAmountCurrencyCode: settlement.tripCurrencyAmount?.currency.code,
    tripCurrencyAmountCurrencyScale: settlement.tripCurrencyAmount?.currency.minorUnitScale,
    settledOnYear: settledOn.year,
    settledOnMonth: settledOn.month,
    settledOnDay: settledOn.day,
    method: settlement.method,
    note: settlement.note,
    metadata: toStoredMetadata(settlement.metadata),
  }
}

export function fromStoredSettlement(s: StoredSettlement): Settlement {
  const amount = money(s.amountMinorUnits, currencyOf(s.amountCurrencyCode, s.amountCurrencyScale))
  const tripCurrencyAmount = s.tripCurrencyAmountMinorUnits !== undefined
    && s.tripCurrencyAmountCurrencyCode !== undefined && s.tripCurrencyAmountCurrencyScale !== undefined
    ? money(s.tripCurrencyAmountMinorUnits, currencyOf(s.tripCurrencyAmountCurrencyCode, s.tripCurrencyAmountCurrencyScale))
    : undefined
  return {
    id: parseId(s.id),
    tripID: parseId(s.tripID),
    from: parseId(s.from),
    to: parseId(s.to),
    amount,
    rateToTripCurrency: s.rateToTripCurrency as Settlement['rateToTripCurrency'],
    tripCurrencyAmount,
    settledOn: partsToDay(s.settledOnYear, s.settledOnMonth, s.settledOnDay),
    method: s.method as Settlement['method'],
    note: s.note,
    metadata: fromStoredMetadata(s.metadata),
  }
}

// --- Suggestion / Vote / Comment --------------------------------------------------------

export function toStoredSuggestion(suggestion: Suggestion): StoredSuggestion {
  const proposedDay = suggestion.proposedDay !== undefined ? dayToParts(suggestion.proposedDay) : undefined
  return {
    id: id(suggestion.id),
    tripID: id(suggestion.tripID),
    authorID: id(suggestion.authorID),
    kind: suggestion.kind,
    title: suggestion.title,
    details: suggestion.details,
    photos: suggestion.photos,
    estimatedCostMinorUnits: suggestion.estimatedCost?.minorUnits,
    estimatedCostCurrencyCode: suggestion.estimatedCost?.currency.code,
    estimatedCostCurrencyScale: suggestion.estimatedCost?.currency.minorUnitScale,
    estimatedDuration: suggestion.estimatedDuration,
    place: suggestion.place,
    proposedDayYear: proposedDay?.year,
    proposedDayMonth: proposedDay?.month,
    proposedDayDay: proposedDay?.day,
    status: suggestion.status.kind === 'accepted'
      ? { kind: 'accepted', itemID: id(suggestion.status.itemID) }
      : suggestion.status,
    metadata: toStoredMetadata(suggestion.metadata),
  }
}

export function fromStoredSuggestion(s: StoredSuggestion): Suggestion {
  const estimatedCost = s.estimatedCostMinorUnits !== undefined && s.estimatedCostCurrencyCode !== undefined
    && s.estimatedCostCurrencyScale !== undefined
    ? money(s.estimatedCostMinorUnits, currencyOf(s.estimatedCostCurrencyCode, s.estimatedCostCurrencyScale))
    : undefined
  const proposedDay = s.proposedDayYear !== undefined && s.proposedDayMonth !== undefined && s.proposedDayDay !== undefined
    ? partsToDay(s.proposedDayYear, s.proposedDayMonth, s.proposedDayDay)
    : undefined
  const rawStatus = s.status as { kind: string; itemID?: string }
  const status: Suggestion['status'] = rawStatus.kind === 'accepted'
    ? { kind: 'accepted', itemID: parseId(rawStatus.itemID!) }
    : (rawStatus as Suggestion['status'])
  return {
    id: parseId(s.id),
    tripID: parseId(s.tripID),
    authorID: parseId(s.authorID),
    kind: s.kind as Suggestion['kind'],
    title: s.title,
    details: s.details,
    photos: s.photos as Suggestion['photos'],
    estimatedCost,
    estimatedDuration: s.estimatedDuration,
    place: s.place as Suggestion['place'],
    proposedDay,
    status,
    metadata: fromStoredMetadata(s.metadata),
  }
}

export function toStoredVote(vote: Vote, tripID: string): StoredVote {
  return {
    id: id(vote.id),
    suggestionID: id(vote.suggestionID),
    tripID,
    travelerID: id(vote.travelerID),
    value: vote.value,
    metadata: toStoredMetadata(vote.metadata),
  }
}

export function fromStoredVote(s: StoredVote): Vote {
  return {
    id: parseId(s.id),
    suggestionID: parseId(s.suggestionID),
    travelerID: parseId(s.travelerID),
    value: s.value as Vote['value'],
    metadata: fromStoredMetadata(s.metadata),
  }
}

export function toStoredComment(comment: Comment, tripID: string): StoredComment {
  return {
    id: id(comment.id),
    suggestionID: id(comment.suggestionID),
    tripID,
    authorID: id(comment.authorID),
    body: comment.body,
    metadata: toStoredMetadata(comment.metadata),
  }
}

export function fromStoredComment(s: StoredComment): Comment {
  return {
    id: parseId(s.id),
    suggestionID: parseId(s.suggestionID),
    authorID: parseId(s.authorID),
    body: s.body,
    metadata: fromStoredMetadata(s.metadata),
  }
}

// --- ChatMessage -------------------------------------------------------------------------

export function toStoredChatMessage(message: ChatMessage): StoredChatMessage {
  return {
    id: id(message.id),
    tripID: id(message.tripID),
    authorID: id(message.authorID),
    body: message.body,
    sentAt: message.sentAt,
    metadata: toStoredMetadata(message.metadata),
  }
}

export function fromStoredChatMessage(s: StoredChatMessage): ChatMessage {
  return {
    id: parseId(s.id),
    tripID: parseId(s.tripID),
    authorID: parseId(s.authorID),
    body: s.body,
    sentAt: s.sentAt,
    metadata: fromStoredMetadata(s.metadata),
  }
}

// --- Mutation (outbox) ---------------------------------------------------------------

export function toStoredMutation(m: Mutation): StoredMutation {
  return {
    id: id(m.id),
    entityKind: m.entityKind,
    entityID: m.entityID,
    operation: m.operation,
    payload: m.payload,
    lamport: m.lamport,
    createdAt: m.createdAt,
    tripID: m.tripID,
    lastModifiedBy: m.lastModifiedBy,
    deletedAt: m.deletedAt,
    extraColumns: m.extraColumns,
  }
}

export function fromStoredMutation(s: StoredMutation): Mutation {
  return {
    id: parseId<'Mutation'>(s.id) as MutationID,
    entityKind: s.entityKind as EntityKind,
    entityID: s.entityID,
    operation: s.operation as MutationOperation,
    payload: s.payload,
    lamport: s.lamport,
    createdAt: s.createdAt,
    tripID: s.tripID,
    lastModifiedBy: s.lastModifiedBy,
    deletedAt: s.deletedAt,
    extraColumns: s.extraColumns,
  }
}
