import { compareTTID } from '../foundation/ttid'
import { roleAtLeast, type Membership, type TripRole } from '../domain/trip'
import type { TravelerID } from '../domain/identifiers'
import { ALL_CAPABILITIES, type Capability } from './capability'

/**
 * The static grant table: which capabilities each role holds.
 *
 * Two opinionated calls, both easier to loosen later than to tighten: guest sees no
 * money (a guest is often a two-day plus-one; exposing the full ledger is a privacy
 * leak), and a traveler may record settlements they're party to without chasing an
 * organiser, but may not edit others' expenses.
 */
export function capabilitiesFor(role: TripRole): Set<Capability> {
  switch (role) {
    case 'owner':
      return new Set(ALL_CAPABILITIES)

    case 'organizer': {
      // An organizer may delete the trip (they run it day-to-day), but only the owner
      // may hand ownership to someone else.
      const caps = new Set(ALL_CAPABILITIES)
      caps.delete('tripTransferOwnership')
      return caps
    }

    case 'traveler':
      return new Set<Capability>([
        'memberEditOwnProfile',
        'itineraryCreate', 'itineraryReorder', 'itineraryEditOwn', 'itineraryDeleteOwn',
        'suggestionCreate', 'suggestionVote', 'suggestionComment',
        'expenseView', 'expenseCreate', 'expenseEditOwn', 'expenseDeleteOwn',
        'settlementRecord', 'expenseReportExport',
        'chatPost', 'photoUpload',
      ])

    case 'guest':
      return new Set<Capability>([
        'memberEditOwnProfile',
        'suggestionCreate', 'suggestionVote', 'suggestionComment',
        'chatPost', 'photoUpload',
      ])
  }
}

export function hasCapability(capability: Capability, role: TripRole): boolean {
  return capabilitiesFor(role).has(capability)
}

// --- Action evaluation -----------------------------------------------------------------

/**
 * A concrete thing someone is trying to do, carrying the context needed to judge it.
 * Each variant bundles its SUBJECT — the author of the thing being edited, whether an
 * expense is already settled, how many owners remain — so the "own vs any" decision is
 * made once, inside the pure evaluator, rather than re-derived at every call site.
 */
export type TripAction =
  | { kind: 'editTrip' }
  | { kind: 'archiveTrip' }
  | { kind: 'deleteTrip' }
  | { kind: 'transferOwnership' }
  | { kind: 'inviteMember' }
  | { kind: 'removeMember'; target: TravelerID }
  | { kind: 'changeRole'; target: TravelerID; to: TripRole; currentOwnerCount: number }
  | { kind: 'editOwnProfile' }
  | { kind: 'createItineraryItem' }
  | { kind: 'reorderItinerary' }
  | { kind: 'editItineraryItem'; authorID: TravelerID }
  | { kind: 'deleteItineraryItem'; authorID: TravelerID }
  | { kind: 'createSuggestion' }
  | { kind: 'voteOnSuggestion' }
  | { kind: 'commentOnSuggestion' }
  | { kind: 'decideSuggestion' }
  | { kind: 'viewExpenses' }
  | { kind: 'createExpense' }
  | { kind: 'editExpense'; authorID: TravelerID; isSettled: boolean }
  | { kind: 'deleteExpense'; authorID: TravelerID; isSettled: boolean }
  | { kind: 'recordSettlement'; from: TravelerID; to: TravelerID }
  | { kind: 'exportReport' }
  | { kind: 'postChat' }
  | { kind: 'uploadPhoto' }

/** Why an action was refused, so the UI can explain rather than show a dead control. */
export type DenialReason =
  | { kind: 'insufficientRole'; needs: Capability }
  | { kind: 'notAuthor' }
  | { kind: 'tripArchived' }
  | { kind: 'expenseAlreadySettled' }
  | { kind: 'lastOwner' }
  | { kind: 'notAParty' }

export type PermissionDecision = { allowed: true } | { allowed: false; reason: DenialReason }

export const ALLOWED: PermissionDecision = { allowed: true }
export function denied(reason: DenialReason): PermissionDecision {
  return { allowed: false, reason }
}

/** Everything the evaluator needs beyond the action itself. */
export interface PermissionContext {
  readonly membership: Membership
  readonly tripIsArchived: boolean
}

export function contextRole(context: PermissionContext): TripRole {
  return context.membership.role
}
export function contextTravelerID(context: PermissionContext): TravelerID {
  return context.membership.travelerID
}

export class PermissionError extends Error {
  readonly action: string
  readonly reason: DenialReason
  constructor(action: string, reason: DenialReason) {
    super(`Permission error: ${action}`)
    this.name = 'PermissionError'
    this.action = action
    this.reason = reason
  }
}

/** Whether the action changes state (as opposed to reading). */
function isMutating(action: TripAction): boolean {
  return action.kind !== 'viewExpenses'
}

/** The handful of actions still permitted on an archived (read-only) trip: personal
 * profile tweaks and social interaction on the record of a finished journey. */
function isAllowedWhenArchived(action: TripAction): boolean {
  switch (action.kind) {
    case 'editOwnProfile':
    case 'postChat':
    case 'uploadPhoto':
    case 'voteOnSuggestion':
    case 'commentOnSuggestion':
    case 'exportReport':
      return true
    default:
      return false
  }
}

/**
 * The single decision point. Pure, total, and closed over a finite action union, so the
 * whole policy is one exhaustively-testable table — enforcement and UI enabling/disabling
 * both call this SAME function, so they cannot drift apart.
 *
 * Note: in a local-first app these checks are advisory — a modified client can write
 * what it likes to its own store. Authoritative enforcement is server-side once sync
 * exists; keeping this a pure function of (role, action) means the identical logic can
 * run there later.
 */
export function evaluate(action: TripAction, context: PermissionContext): PermissionDecision {
  const role = contextRole(context)
  const me = contextTravelerID(context)

  // Writes to an archived trip are refused wholesale — read-only and personal actions
  // still work, so a finished trip can be browsed and left.
  if (context.tripIsArchived && isMutating(action) && !isAllowedWhenArchived(action)) {
    return denied({ kind: 'tripArchived' })
  }

  function require(capability: Capability): PermissionDecision {
    return hasCapability(capability, role) ? ALLOWED : denied({ kind: 'insufficientRole', needs: capability })
  }

  /** Grants when the actor holds the "any" power, or holds the "own" power and is in
   * fact the author. */
  function requireOwnOrAny(author: TravelerID, own: Capability, any: Capability): PermissionDecision {
    if (hasCapability(any, role)) return ALLOWED
    if (hasCapability(own, role)) {
      return compareTTID(author, me) === 0 ? ALLOWED : denied({ kind: 'notAuthor' })
    }
    return denied({ kind: 'insufficientRole', needs: own })
  }

  switch (action.kind) {
    case 'editTrip':
      return require('tripEdit')
    case 'archiveTrip':
      return require('tripArchive')
    case 'deleteTrip':
      return require('tripDelete')
    case 'transferOwnership':
      return require('tripTransferOwnership')

    case 'inviteMember':
      return require('memberInvite')

    case 'removeMember': {
      const base = require('memberRemove')
      if (!base.allowed) return base
      // Removing the sole owner would orphan the trip.
      return compareTTID(action.target, me) === 0 && role === 'owner' ? denied({ kind: 'lastOwner' }) : ALLOWED
    }

    case 'changeRole': {
      const base = require('memberChangeRole')
      if (!base.allowed) return base
      // Demoting the last owner leaves the trip ownerless.
      if (
        compareTTID(action.target, me) === 0 &&
        role === 'owner' &&
        !roleAtLeast(action.to, 'owner') &&
        action.currentOwnerCount <= 1
      ) {
        return denied({ kind: 'lastOwner' })
      }
      return ALLOWED
    }

    case 'editOwnProfile':
      return require('memberEditOwnProfile')

    case 'createItineraryItem':
      return require('itineraryCreate')
    case 'reorderItinerary':
      return require('itineraryReorder')
    case 'editItineraryItem':
      return requireOwnOrAny(action.authorID, 'itineraryEditOwn', 'itineraryEditAny')
    case 'deleteItineraryItem':
      return requireOwnOrAny(action.authorID, 'itineraryDeleteOwn', 'itineraryDeleteAny')

    case 'createSuggestion':
      return require('suggestionCreate')
    case 'voteOnSuggestion':
      return require('suggestionVote')
    case 'commentOnSuggestion':
      return require('suggestionComment')
    case 'decideSuggestion':
      return require('suggestionDecide')

    case 'viewExpenses':
      return require('expenseView')
    case 'createExpense':
      return require('expenseCreate')
    case 'editExpense':
      if (action.isSettled) return denied({ kind: 'expenseAlreadySettled' })
      return requireOwnOrAny(action.authorID, 'expenseEditOwn', 'expenseEditAny')
    case 'deleteExpense':
      if (action.isSettled) return denied({ kind: 'expenseAlreadySettled' })
      return requireOwnOrAny(action.authorID, 'expenseDeleteOwn', 'expenseDeleteAny')

    case 'recordSettlement': {
      const base = require('settlementRecord')
      if (!base.allowed) return base
      // A traveler may only record settlements they're actually part of; an organiser
      // or owner may record anyone's.
      if (roleAtLeast(role, 'organizer')) return ALLOWED
      return compareTTID(action.from, me) === 0 || compareTTID(action.to, me) === 0
        ? ALLOWED
        : denied({ kind: 'notAParty' })
    }

    case 'exportReport':
      return require('expenseReportExport')

    case 'postChat':
      return require('chatPost')
    case 'uploadPhoto':
      return require('photoUpload')
  }
}

/** Throwing form for use at the top of a mutating use case. */
export function requirePermission(action: TripAction, context: PermissionContext): void {
  const decision = evaluate(action, context)
  if (!decision.allowed) {
    throw new PermissionError(action.kind, decision.reason)
  }
}
