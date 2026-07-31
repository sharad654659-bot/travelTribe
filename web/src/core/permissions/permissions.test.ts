import { describe, expect, it } from 'vitest'
import { context, me, other, traveler } from '../test-support/permissionFixtures'
import { ALL_CAPABILITIES, type Capability } from './capability'
import {
  PermissionError,
  capabilitiesFor,
  evaluate,
  requirePermission,
  type TripAction,
} from './permissions'
import type { TripRole } from '../domain/trip'

describe('Capability grants', () => {
  it('gives the owner every capability', () => {
    expect(capabilitiesFor('owner')).toEqual(new Set(ALL_CAPABILITIES))
  })

  it('lets the organizer delete the trip but not transfer ownership', () => {
    const caps = capabilitiesFor('organizer')
    expect(caps.has('tripDelete')).toBe(true)
    expect(caps.has('tripTransferOwnership')).toBe(false)
    expect(caps.has('tripEdit')).toBe(true)
    expect(caps.has('expenseEditAny')).toBe(true)
    expect(caps.has('memberInvite')).toBe(true)
  })

  it("lets the traveler manage their own things but not others'", () => {
    const caps = capabilitiesFor('traveler')
    expect(caps.has('expenseEditOwn')).toBe(true)
    expect(caps.has('expenseEditAny')).toBe(false)
    expect(caps.has('itineraryEditOwn')).toBe(true)
    expect(caps.has('itineraryEditAny')).toBe(false)
    expect(caps.has('expenseView')).toBe(true)
    expect(caps.has('suggestionDecide')).toBe(false)
  })

  it('gives the guest no financial visibility at all', () => {
    const caps = capabilitiesFor('guest')
    expect(caps.has('expenseView')).toBe(false)
    expect(caps.has('expenseCreate')).toBe(false)
    expect(caps.has('settlementRecord')).toBe(false)
    expect(caps.has('expenseReportExport')).toBe(false)
    // But can still take part socially.
    expect(caps.has('suggestionVote')).toBe(true)
    expect(caps.has('chatPost')).toBe(true)
  })

  it('is monotonic by privilege: a senior role never has fewer capabilities', () => {
    const ordered: TripRole[] = ['guest', 'traveler', 'organizer', 'owner']
    for (let i = 0; i < ordered.length - 1; i++) {
      const juniorCaps = capabilitiesFor(ordered[i])
      const seniorCaps = capabilitiesFor(ordered[i + 1])
      for (const cap of juniorCaps) {
        expect(seniorCaps.has(cap)).toBe(true)
      }
    }
  })
})

describe('Permission evaluation', () => {
  const roles: TripRole[] = ['guest', 'traveler', 'organizer', 'owner']

  it.each(roles)('matches the capability grants for role=%s', (role) => {
    const ctx = context(role)
    const caps = capabilitiesFor(role)

    const checks: [TripAction, Capability][] = [
      [{ kind: 'editTrip' }, 'tripEdit'],
      [{ kind: 'archiveTrip' }, 'tripArchive'],
      [{ kind: 'deleteTrip' }, 'tripDelete'],
      [{ kind: 'transferOwnership' }, 'tripTransferOwnership'],
      [{ kind: 'inviteMember' }, 'memberInvite'],
      [{ kind: 'createItineraryItem' }, 'itineraryCreate'],
      [{ kind: 'reorderItinerary' }, 'itineraryReorder'],
      [{ kind: 'createSuggestion' }, 'suggestionCreate'],
      [{ kind: 'voteOnSuggestion' }, 'suggestionVote'],
      [{ kind: 'decideSuggestion' }, 'suggestionDecide'],
      [{ kind: 'viewExpenses' }, 'expenseView'],
      [{ kind: 'createExpense' }, 'expenseCreate'],
      [{ kind: 'exportReport' }, 'expenseReportExport'],
      [{ kind: 'postChat' }, 'chatPost'],
      [{ kind: 'uploadPhoto' }, 'photoUpload'],
    ]

    for (const [action, capability] of checks) {
      const decision = evaluate(action, ctx)
      expect(decision.allowed).toBe(caps.has(capability))
    }
  })

  it("follows own/any grants when editing your own vs someone else's expense", () => {
    const travelerCtx = context('traveler')
    expect(evaluate({ kind: 'editExpense', authorID: me, isSettled: false }, travelerCtx).allowed).toBe(true)
    const denied = evaluate({ kind: 'editExpense', authorID: other, isSettled: false }, travelerCtx)
    expect(denied).toEqual({ allowed: false, reason: { kind: 'notAuthor' } })

    const organizerCtx = context('organizer')
    expect(evaluate({ kind: 'editExpense', authorID: other, isSettled: false }, organizerCtx).allowed).toBe(true)
  })

  it('locks a settled expense against edit or delete, even for the owner', () => {
    const ownerCtx = context('owner')
    expect(evaluate({ kind: 'editExpense', authorID: me, isSettled: true }, ownerCtx)).toEqual({
      allowed: false, reason: { kind: 'expenseAlreadySettled' },
    })
    expect(evaluate({ kind: 'deleteExpense', authorID: other, isSettled: true }, ownerCtx)).toEqual({
      allowed: false, reason: { kind: 'expenseAlreadySettled' },
    })
  })

  it('lets a traveler record only settlements they are party to', () => {
    const travelerCtx = context('traveler')
    expect(evaluate({ kind: 'recordSettlement', from: me, to: other }, travelerCtx).allowed).toBe(true)
    expect(
      evaluate({ kind: 'recordSettlement', from: other, to: traveler(3n) }, travelerCtx)
    ).toEqual({ allowed: false, reason: { kind: 'notAParty' } })

    // An organiser may record anyone's.
    const organizerCtx = context('organizer')
    expect(
      evaluate({ kind: 'recordSettlement', from: other, to: traveler(3n) }, organizerCtx).allowed
    ).toBe(true)
  })

  it('does not let the last owner demote themselves', () => {
    const ownerCtx = context('owner')
    expect(
      evaluate({ kind: 'changeRole', target: me, to: 'organizer', currentOwnerCount: 1 }, ownerCtx)
    ).toEqual({ allowed: false, reason: { kind: 'lastOwner' } })
    // Fine when another owner remains.
    expect(
      evaluate({ kind: 'changeRole', target: me, to: 'organizer', currentOwnerCount: 2 }, ownerCtx).allowed
    ).toBe(true)
  })

  it('blocks writes on an archived trip but not reads or personal actions', () => {
    const ownerCtx = context('owner', true)
    expect(evaluate({ kind: 'createExpense' }, ownerCtx)).toEqual({
      allowed: false, reason: { kind: 'tripArchived' },
    })
    expect(evaluate({ kind: 'editTrip' }, ownerCtx)).toEqual({
      allowed: false, reason: { kind: 'tripArchived' },
    })
    // Still allowed on a finished trip:
    expect(evaluate({ kind: 'editOwnProfile' }, ownerCtx).allowed).toBe(true)
    expect(evaluate({ kind: 'exportReport' }, ownerCtx).allowed).toBe(true)
    expect(evaluate({ kind: 'postChat' }, ownerCtx).allowed).toBe(true)
  })

  it('surfaces the denial reason in the throwing form', () => {
    const guestCtx = context('guest')
    expect(() => requirePermission({ kind: 'createExpense' }, guestCtx)).toThrowError(
      expect.objectContaining({
        action: 'createExpense',
        reason: { kind: 'insufficientRole', needs: 'expenseCreate' },
      } satisfies Partial<PermissionError>)
    )
    expect(() => requirePermission({ kind: 'voteOnSuggestion' }, guestCtx)).not.toThrow()
  })
})
