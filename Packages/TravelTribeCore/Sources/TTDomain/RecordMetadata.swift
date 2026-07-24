import Foundation
import TTFoundation

/// Bookkeeping attached to every synchronisable record.
///
/// This ships in the very first schema even though nothing syncs yet in milestone 1.
/// Adding it later would mean a migration over live user data, and — worse — every
/// record written before the migration would have no logical clock and no tombstone, so
/// it could never be merged safely. It is the cheapest insurance in the system.
public struct RecordMetadata: Hashable, Sendable, Codable {
    public var createdAt: Date
    public var lastModifiedAt: Date
    public var lastModifiedBy: TravelerID

    /// A logical clock, incremented on every local edit.
    ///
    /// Merges key on this rather than on `lastModifiedAt` because device wall clocks
    /// genuinely lie — and travellers cross time zones and change their clocks constantly,
    /// which is exactly the population most likely to have a phone hours out of step.
    /// Ordering by wall time would let a stale edit from a wrongly-set phone overwrite a
    /// newer one.
    public var lamport: UInt64

    /// Soft-delete marker. Records are never physically removed.
    ///
    /// If device A hard-deleted a row while device B edited it offline, the row is simply
    /// absent from A on merge and B's edit silently resurrects it. A tombstone carrying a
    /// logical clock resolves that deterministically instead.
    public var deletedAt: Date?

    public init(
        createdAt: Date,
        lastModifiedAt: Date,
        lastModifiedBy: TravelerID,
        lamport: UInt64 = 1,
        deletedAt: Date? = nil
    ) {
        self.createdAt = createdAt
        self.lastModifiedAt = lastModifiedAt
        self.lastModifiedBy = lastModifiedBy
        self.lamport = lamport
        self.deletedAt = deletedAt
    }

    /// Metadata for a brand-new record.
    public static func created(by author: TravelerID, at instant: Date) -> RecordMetadata {
        RecordMetadata(
            createdAt: instant, lastModifiedAt: instant, lastModifiedBy: author, lamport: 1
        )
    }

    public var isDeleted: Bool { deletedAt != nil }

    /// Advances the logical clock for a local edit.
    public mutating func touch(by author: TravelerID, at instant: Date) {
        lastModifiedAt = instant
        lastModifiedBy = author
        lamport += 1
    }

    /// Marks the record deleted without destroying it.
    public mutating func markDeleted(by author: TravelerID, at instant: Date) {
        touch(by: author, at: instant)
        deletedAt = instant
    }

    /// Advances past a remote clock so a subsequent local edit is ordered after it.
    public mutating func observe(remoteLamport: UInt64) {
        lamport = Swift.max(lamport, remoteLamport)
    }
}

/// A record that can be reconciled with a concurrently-edited copy of itself.
public protocol SyncableRecord: Sendable, Codable, Hashable, Identifiable {
    var metadata: RecordMetadata { get set }

    /// Reconciles two versions of the same record into one.
    ///
    /// Implemented as a *pure function* on purpose. It means the entire conflict
    /// resolution story is unit-testable today, long before any sync engine exists — and
    /// when that engine is written, it calls semantics that are already proven.
    static func merge(_ lhs: Self, _ rhs: Self) -> Self
}

extension SyncableRecord {
    /// Whole-record last-writer-wins, ordered by logical clock.
    ///
    /// The tiebreak on `lastModifiedBy` is not cosmetic: without it, two devices with
    /// equal Lamport values could each pick themselves as the winner and never converge.
    /// Any deterministic total order works; the point is that both sides compute the same
    /// one.
    public static func mergeLastWriterWins(_ lhs: Self, _ rhs: Self) -> Self {
        if lhs.metadata.lamport != rhs.metadata.lamport {
            return lhs.metadata.lamport > rhs.metadata.lamport ? lhs : rhs
        }
        if lhs.metadata.lastModifiedBy != rhs.metadata.lastModifiedBy {
            return lhs.metadata.lastModifiedBy > rhs.metadata.lastModifiedBy ? lhs : rhs
        }
        // Fully identical clocks: prefer the deleted copy, so a delete is not lost to a
        // simultaneous edit.
        return lhs.metadata.isDeleted ? lhs : rhs
    }
}
