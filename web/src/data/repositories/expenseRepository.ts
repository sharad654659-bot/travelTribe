import { markDeleted } from '../../core/domain/recordMetadata'
import type { Expense, Settlement } from '../../core/domain/expense'
import type { ExpenseID, TravelerID, TripID } from '../../core/domain/identifiers'
import { ttidToString } from '../../core/foundation/ttid'
import { enqueueMutation } from '../sync/enqueueMutation'
import { db, type TravelTribeDB } from '../db'
import { fromStoredExpense, fromStoredSettlement, toStoredExpense, toStoredSettlement } from '../mapping'

/** Expenses and settlements delivered together, as one consistent snapshot — a screen
 * that read them as two independent live queries could momentarily compute a balance
 * from new expenses against stale settlements, a visibly wrong number flickering by. */
export interface TripLedger {
  readonly tripID: TripID
  readonly expenses: Expense[]
  readonly settlements: Settlement[]
}

export class ExpenseRepository {
  private readonly database: TravelTribeDB
  constructor(database: TravelTribeDB = db()) {
    this.database = database
  }

  async expenses(tripId: TripID): Promise<Expense[]> {
    const rows = await this.database.expenses.where('tripID').equals(ttidToString(tripId)).toArray()
    return rows.map(fromStoredExpense)
  }

  async settlements(tripId: TripID): Promise<Settlement[]> {
    const rows = await this.database.settlements.where('tripID').equals(ttidToString(tripId)).toArray()
    return rows.map(fromStoredSettlement)
  }

  async ledger(tripId: TripID): Promise<TripLedger> {
    const [expenses, settlements] = await Promise.all([this.expenses(tripId), this.settlements(tripId)])
    return { tripID: tripId, expenses, settlements }
  }

  async upsert(expense: Expense): Promise<void> {
    const key = ttidToString(expense.id)
    const existing = await this.database.expenses.get(key)
    if (existing !== undefined && existing.metadata.lamport > expense.metadata.lamport) return
    await this.database.expenses.put(toStoredExpense(expense))
    await enqueueMutation(this.database, expense, 'expense', key, { tripID: ttidToString(expense.tripID) })
  }

  async upsertSettlement(settlement: Settlement): Promise<void> {
    const key = ttidToString(settlement.id)
    const existing = await this.database.settlements.get(key)
    if (existing !== undefined && existing.metadata.lamport > settlement.metadata.lamport) return
    await this.database.settlements.put(toStoredSettlement(settlement))
    await enqueueMutation(this.database, settlement, 'settlement', key, { tripID: ttidToString(settlement.tripID) })
  }

  async softDeleteExpense(expenseId: ExpenseID, author: TravelerID, instant: Date): Promise<void> {
    const key = ttidToString(expenseId)
    const row = await this.database.expenses.get(key)
    if (row === undefined) return
    const expense = fromStoredExpense(row)
    const deleted = { ...expense, metadata: markDeleted(expense.metadata, author, instant) }
    await this.database.expenses.put(toStoredExpense(deleted))
    await enqueueMutation(this.database, deleted, 'expense', key, { tripID: ttidToString(deleted.tripID) })
  }
}
