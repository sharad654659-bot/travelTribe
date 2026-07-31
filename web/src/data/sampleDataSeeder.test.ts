import { describe, expect, it } from 'vitest'
import { freshTestDb } from './testSupport'
import { TripRepository } from './repositories/tripRepository'
import { MembershipRepository } from './repositories/membershipRepository'
import { ItineraryRepository } from './repositories/itineraryRepository'
import { ExpenseRepository } from './repositories/expenseRepository'
import { SuggestionRepository } from './repositories/suggestionRepository'
import { ChatRepository } from './repositories/chatRepository'
import { SAMPLE_TRIP_ID, seedSampleData } from './sampleDataSeeder'

describe('seedSampleData', () => {
  it('seeds a trip with members, itinerary, expenses, suggestions, and chat', async () => {
    const database = freshTestDb()
    const repos = {
      tripRepository: new TripRepository(database),
      membershipRepository: new MembershipRepository(database),
      itineraryRepository: new ItineraryRepository(database),
      expenseRepository: new ExpenseRepository(database),
      suggestionRepository: new SuggestionRepository(database),
      chatRepository: new ChatRepository(database),
    }

    await seedSampleData(repos, new Date('2027-06-01T12:00:00Z'))

    const trip = await repos.tripRepository.trip(SAMPLE_TRIP_ID)
    expect(trip?.name).toBe('Italy Adventure 2027')

    expect((await repos.membershipRepository.members(SAMPLE_TRIP_ID)).length).toBe(4)
    expect((await repos.itineraryRepository.items(SAMPLE_TRIP_ID)).length).toBe(6)
    expect((await repos.expenseRepository.expenses(SAMPLE_TRIP_ID)).length).toBe(3)
    expect((await repos.suggestionRepository.suggestions(SAMPLE_TRIP_ID)).length).toBe(3)
    expect((await repos.suggestionRepository.votes(SAMPLE_TRIP_ID)).length).toBe(7)
    expect((await repos.suggestionRepository.comments(SAMPLE_TRIP_ID)).length).toBe(1)
    expect((await repos.chatRepository.messages(SAMPLE_TRIP_ID)).length).toBe(3)
  })

  it('is idempotent — seeding twice does not duplicate the trip', async () => {
    const database = freshTestDb()
    const repos = {
      tripRepository: new TripRepository(database),
      membershipRepository: new MembershipRepository(database),
      itineraryRepository: new ItineraryRepository(database),
      expenseRepository: new ExpenseRepository(database),
      suggestionRepository: new SuggestionRepository(database),
      chatRepository: new ChatRepository(database),
    }

    await seedSampleData(repos)
    await seedSampleData(repos)

    expect((await repos.tripRepository.trips({ includeArchived: true })).length).toBe(1)
  })
})
