import Foundation

/// Fans a value out to all current `AsyncStream` subscribers, replaying the latest value
/// to anyone who joins late.
///
/// The same broadcasting need as the in-memory fakes' `StreamHub`; kept here as its own
/// type because the two packages do not share code. `@unchecked Sendable` is justified by
/// the internal `NSLock` guarding every access to mutable state.
final class StreamBroadcaster<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuations: [UUID: AsyncStream<Value>.Continuation] = [:]
    private var latest: Value?

    func stream() -> AsyncStream<Value> {
        AsyncStream { continuation in
            let id = UUID()
            lock.withLock {
                continuations[id] = continuation
                if let latest { continuation.yield(latest) }
            }
            continuation.onTermination = { [weak self] _ in
                self?.lock.withLock { _ = self?.continuations.removeValue(forKey: id) }
            }
        }
    }

    func broadcast(_ value: Value) {
        lock.withLock {
            latest = value
            for continuation in continuations.values { continuation.yield(value) }
        }
    }
}
