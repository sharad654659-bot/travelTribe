import Foundation
import SwiftData
import TTDomain
import TTFoundation
import TTRepositoryInterfaces

/// SwiftData-backed `MutationOutbox`, using the `MutationEntity` model.
///
/// Every existing repository's write methods enqueue directly (via `modelContext.insert`
/// on their own actor-isolated context, in the same transaction as the entity write —
/// see `SwiftDataRepositories.swift`) rather than calling this type's `enqueue(_:)`. This
/// actor exists for the read side: the sync engine's drainer calls `pending`/
/// `acknowledge`/`pendingCount` to work the queue. `enqueue(_:)` is still implemented, both
/// for protocol conformance and so this type is independently usable/testable exactly like
/// `InMemoryMutationOutbox`.
@ModelActor
actor SwiftDataMutationOutbox: MutationOutbox {
    func enqueue(_ mutation: Mutation) throws(RepositoryError) {
        do {
            modelContext.insert(try Mapping.entity(from: mutation))
            try modelContext.save()
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    func pending(limit: Int) throws(RepositoryError) -> [Mutation] {
        do {
            var descriptor = FetchDescriptor<MutationEntity>(
                sortBy: [SortDescriptor(\.lamport, order: .forward)]
            )
            descriptor.fetchLimit = limit
            return try modelContext.fetch(descriptor).map { try Mapping.mutation(from: $0) }
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    func acknowledge(_ ids: [MutationID]) throws(RepositoryError) {
        do {
            let idStrings = Set(ids.map(\.uuidString))
            let descriptor = FetchDescriptor<MutationEntity>(
                predicate: #Predicate { idStrings.contains($0.mutationID) }
            )
            for entity in try modelContext.fetch(descriptor) {
                modelContext.delete(entity)
            }
            try modelContext.save()
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    func pendingCount() throws(RepositoryError) -> Int {
        do {
            return try modelContext.fetchCount(FetchDescriptor<MutationEntity>())
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }
}
