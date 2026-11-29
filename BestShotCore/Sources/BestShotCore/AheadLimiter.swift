import Foundation

/// Backpressure for the pipeline (§7.4): the producer may be at most `limit` items ahead of the consumer.
///
/// Producer calls `acquire()` before yielding a batch; the consumer calls `release()` when it
/// finishes with one (skip/confirm). `cancel()` wakes any waiter so a cancelled scan can exit.
public actor AheadLimiter {
    private let limit: Int
    private var inFlight = 0
    private var waiters: [CheckedContinuation<Bool, Never>] = []
    private var cancelled = false

    public init(limit: Int) {
        self.limit = max(1, limit)
    }

    /// Returns false if cancelled.
    public func acquire() async -> Bool {
        if cancelled { return false }
        if inFlight < limit {
            inFlight += 1
            return true
        }
        let ok = await withCheckedContinuation { waiters.append($0) }
        return ok
    }

    public func release() {
        if !waiters.isEmpty && !cancelled {
            // Hand the slot directly to the next waiter; inFlight stays the same.
            waiters.removeFirst().resume(returning: true)
        } else {
            inFlight = max(0, inFlight - 1)
        }
    }

    public func cancel() {
        cancelled = true
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume(returning: false) }
    }

    public var currentInFlight: Int { inFlight }
}
