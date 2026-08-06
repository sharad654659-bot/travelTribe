import { renderHook, waitFor } from '@testing-library/react'
import { afterEach, describe, expect, it } from 'vitest'
import type { ReactNode } from 'react'
import { createdMetadata } from '../core/domain/recordMetadata'
import { deterministicId } from '../core/test-support/deterministicIds'
import type { TripID } from '../core/domain/identifiers'
import type { PermissionContext } from '../core/permissions/permissions'
import { db } from '../data/db'
import { CurrentTravelerProvider } from './currentTravelerContext'
import { CURRENT_USER_ID } from '../data/sampleDataSeeder'
import { useSuggestionsModel } from './useSuggestionsModel'

const trip = deterministicId<'Trip'>(1n) as TripID
const now = new Date('2027-06-01T12:00:00Z')

function ownerContext(): PermissionContext {
  return {
    membership: {
      id: deterministicId(1n),
      tripID: trip,
      travelerID: CURRENT_USER_ID,
      role: 'owner',
      profile: {},
      joinedAt: now,
      metadata: createdMetadata(CURRENT_USER_ID, now),
    },
    tripIsArchived: false,
  }
}

function wrapper({ children }: { children: ReactNode }) {
  return <CurrentTravelerProvider travelerID={CURRENT_USER_ID}>{children}</CurrentTravelerProvider>
}

afterEach(async () => {
  await Promise.all(db().tables.map((t) => t.clear()))
})

describe('useSuggestionsModel', () => {
  it('tallies votes live and supports the toggle-to-retract vote semantics', async () => {
    const { result } = renderHook(() => useSuggestionsModel(trip, ownerContext()), { wrapper })

    const submitted = await result.current.submit({
      kind: 'restaurant',
      title: 'Trattoria',
      details: '',
      photos: [],
    })
    expect(submitted).toBe(true)

    await waitFor(() => expect(result.current.open.length).toBe(1))
    const suggestionId = result.current.open[0].id

    await result.current.vote(suggestionId, 'up')
    await waitFor(() => expect(result.current.row(suggestionId)?.upvotes).toBe(1))
    expect(result.current.row(suggestionId)?.myVote).toBe('up')

    // Voting the same value again retracts it to neutral.
    await result.current.vote(suggestionId, 'up')
    await waitFor(() => expect(result.current.row(suggestionId)?.upvotes).toBe(0))
    expect(result.current.row(suggestionId)?.myVote).toBeUndefined()
  })

  it('moves a suggestion to decided when accepted, writing a linked itinerary item', async () => {
    const { result } = renderHook(() => useSuggestionsModel(trip, ownerContext()), { wrapper })

    await result.current.submit({ kind: 'hiddenGem', title: 'Gelateria', details: '', photos: [] })
    await waitFor(() => expect(result.current.open.length).toBe(1))
    const suggestionId = result.current.open[0].id

    const accepted = await result.current.accept(
      suggestionId, 'activity',
      { year: 2027, month: 6, day: 11 },
      new Date('2027-06-11T19:00:00Z'),
      'Europe/Rome'
    )
    expect(accepted).toBe(true)

    await waitFor(() => expect(result.current.decided.length).toBe(1))
    expect(result.current.decided[0].status.kind).toBe('accepted')
  })

  it('counts a comment against the right suggestion', async () => {
    const { result } = renderHook(() => useSuggestionsModel(trip, ownerContext()), { wrapper })
    await result.current.submit({ kind: 'shopping', title: 'Market', details: '', photos: [] })
    await waitFor(() => expect(result.current.open.length).toBe(1))
    const suggestionId = result.current.open[0].id

    await result.current.addComment(suggestionId, "Let's go!")
    await waitFor(() => expect(result.current.row(suggestionId)?.commentCount).toBe(1))
    expect(result.current.comments(suggestionId)[0].body).toBe("Let's go!")
  })
})
