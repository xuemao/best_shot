import Foundation

struct TimeoutError: Error, CustomStringConvertible {
    let seconds: Double
    var description: String { "timed out after \(Int(seconds))s" }
}

/// Runs `operation` and returns its result, or throws `TimeoutError` after `seconds`.
///
/// Unlike a task-group race, this returns on time even if `operation` ignores cancellation
/// (e.g. a PhotoKit download or a Vision/Foundation Models call that doesn't check for it):
/// the operation is cancelled and its late result is dropped.
func withTimeout<T: Sendable>(seconds: Double, _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
    let state = TimeoutState<T>()
    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { continuation in
            guard state.install(continuation) else { return }
            let work = Task {
                do { state.finish(.success(try await operation())) } catch { state.finish(.failure(error)) }
            }
            let timer = Task {
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled else { return }
                state.finish(.failure(TimeoutError(seconds: seconds)))
            }
            state.attach(work: work, timer: timer)
        }
    } onCancel: {
        state.finish(.failure(CancellationError()))
    }
}

private final class TimeoutState<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?
    private var pending: Result<T, Error>?
    private var work: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var finished = false

    /// Returns false if the result already arrived (e.g. cancelled before start); resumes immediately then.
    func install(_ c: CheckedContinuation<T, Error>) -> Bool {
        let early: Result<T, Error>? = lock.withLock {
            if let pending { return pending }
            continuation = c
            return nil
        }
        if let early {
            c.resume(with: early)
            return false
        }
        return true
    }

    func attach(work: Task<Void, Never>, timer: Task<Void, Never>) {
        let alreadyDone: Bool = lock.withLock {
            self.work = work
            self.timer = timer
            return finished
        }
        if alreadyDone {
            work.cancel()
            timer.cancel()
        }
    }

    func finish(_ result: Result<T, Error>) {
        let (c, w, t): (CheckedContinuation<T, Error>?, Task<Void, Never>?, Task<Void, Never>?) = lock.withLock {
            guard !finished else { return (nil, nil, nil) }
            finished = true
            let c = continuation
            continuation = nil
            if c == nil { pending = result }
            return (c, work, timer)
        }
        w?.cancel()
        t?.cancel()
        c?.resume(with: result)
    }
}
