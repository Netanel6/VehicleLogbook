import Foundation

/// Bounds a caller's wait even when an SDK callback ignores task cancellation.
public enum VehicleDeadline: Error {
    case expired

    @MainActor
    public static func run<Value: Sendable>(
        after duration: Duration,
        operation: @escaping @MainActor () async throws -> Value
    ) async throws -> Value {
        let race = DeadlineRace<Value>()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                race.start(continuation, duration: duration, operation: operation)
            }
        } onCancel: {
            Task { @MainActor in race.finish(.failure(CancellationError())) }
        }
    }
}

@MainActor
private final class DeadlineRace<Value: Sendable> {
    private var continuation: CheckedContinuation<Value, Error>?
    private var work: Task<Void, Never>?
    private var timer: Task<Void, Never>?

    func start(
        _ continuation: CheckedContinuation<Value, Error>,
        duration: Duration,
        operation: @escaping @MainActor () async throws -> Value
    ) {
        self.continuation = continuation
        work = Task { [weak self] in
            do {
                let value = try await operation()
                self?.finish(.success(value))
            } catch {
                self?.finish(.failure(error))
            }
        }
        timer = Task { [weak self] in
            do { try await Task.sleep(for: duration) }
            catch { return }
            self?.finish(.failure(VehicleDeadline.expired))
        }
    }

    func finish(_ result: Result<Value, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        work?.cancel()
        timer?.cancel()
        work = nil
        timer = nil
        continuation.resume(with: result)
    }
}
