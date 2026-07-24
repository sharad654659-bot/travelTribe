import Foundation
import TTDomain

/// Records local writes so they can later be pushed to a server.
///
/// Nothing drains this queue in milestone 1 — there is no server yet. It exists now
/// because the alternative is catastrophic: adding an outbox *after* shipping means
/// rewriting every write path, and every record written before the retrofit would have no
/// mutation record and so could never be synced. Capturing mutations from the first write
/// is cheap insurance against an impossible-to-recover data-loss scenario.
public protocol MutationOutbox: Sendable {
    /// Appends a mutation. In a real backend-connected build this happens in the same
    /// transaction as the local write, so a write is never recorded without its mutation.
    func enqueue(_ mutation: Mutation) async throws(RepositoryError)

    /// The oldest pending mutations, up to `limit`, in logical-clock order.
    func pending(limit: Int) async throws(RepositoryError) -> [Mutation]

    /// Removes mutations the server has confirmed.
    func acknowledge(_ ids: [MutationID]) async throws(RepositoryError)

    func pendingCount() async throws(RepositoryError) -> Int
}
