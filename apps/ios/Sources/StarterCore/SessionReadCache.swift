import Foundation

/// A bounded, in-memory read-through cache. The repository owns its session lifetime.
/// Concurrent waiters share the load; request failures are never cached.
@MainActor
public final class SessionReadCache<Key: Hashable, Value: Sendable> {
    private struct Entry {
        let value: Value
        let cost: Int
        let expires: ContinuousClock.Instant
        var lastUsed: ContinuousClock.Instant
    }

    private struct Flight {
        let id: UUID
        let task: Task<Value, Error>
    }

    private let ttl: Duration
    private let maxEntries: Int
    private let maxCost: Int
    private let now: () -> ContinuousClock.Instant
    private var entries: [Key: Entry] = [:]
    private var flights: [Key: Flight] = [:]
    private var totalCost = 0

    public init(ttl: Duration, maxEntries: Int, maxCost: Int,
                now: @escaping () -> ContinuousClock.Instant = { .now }) {
        precondition(maxEntries > 0 && maxCost > 0 && ttl >= .zero)
        self.ttl = ttl
        self.maxEntries = maxEntries
        self.maxCost = maxCost
        self.now = now
    }

    public func value(for key: Key, cost: (Value) -> Int = { _ in 1 },
                      load: @escaping @MainActor () async throws -> Value) async throws -> Value {
        try Task.checkCancellation()
        let instant = now()
        if var entry = entries[key], entry.expires > instant {
            entry.lastUsed = instant
            entries[key] = entry
            return entry.value
        }
        removeEntry(key)

        let flight: Flight
        if let existing = flights[key] {
            flight = existing
        } else {
            flight = Flight(id: UUID(), task: Task { try await load() })
            flights[key] = flight
        }

        let value: Value
        do { value = try await flight.task.value }
        catch {
            if flights[key]?.id == flight.id { flights.removeValue(forKey: key) }
            throw error
        }
        // An upload/sign-out can invalidate a pending read. Never store its old result.
        guard !flight.task.isCancelled else { throw CancellationError() }
        if flights[key]?.id == flight.id {
            flights.removeValue(forKey: key)
            insert(value, for: key, cost: cost(value))
        }
        try Task.checkCancellation()
        return value
    }

    public func invalidate(_ key: Key) {
        removeEntry(key)
        flights.removeValue(forKey: key)?.task.cancel()
    }

    public func clear() {
        entries.removeAll()
        totalCost = 0
        for flight in flights.values { flight.task.cancel() }
        flights.removeAll()
    }

    private func removeEntry(_ key: Key) {
        if let removed = entries.removeValue(forKey: key) { totalCost -= removed.cost }
    }

    private func insert(_ value: Value, for key: Key, cost: Int) {
        guard cost > 0, cost <= maxCost, ttl > .zero else { return }
        let instant = now()
        // Drop expired entries before evicting live entries by least recent use.
        for stale in entries.compactMap({ $0.value.expires <= instant ? $0.key : nil }) { removeEntry(stale) }
        while entries.count >= maxEntries || totalCost > maxCost - cost {
            guard let oldest = entries.min(by: { $0.value.lastUsed < $1.value.lastUsed })?.key else { break }
            removeEntry(oldest)
        }
        entries[key] = Entry(value: value, cost: cost, expires: instant.advanced(by: ttl), lastUsed: instant)
        totalCost += cost
    }
}
