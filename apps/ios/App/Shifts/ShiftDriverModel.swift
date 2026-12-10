import Foundation
import Observation
import OSLog
import StarterCore

enum DriverDisplayName {
    nonisolated static func normalized(_ value: String) -> String? {
        let clean = value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !clean.isEmpty, clean.utf16.count <= 100,
              !clean.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        return clean
    }
}

struct VehicleNotice {
    enum Style { case success, warning, error }
    let message: String
    let style: Style
}

@MainActor
@Observable
final class ShiftDriverModel {
    enum State { case connecting, unavailable, signedOut, needsDisplayName, ready, blocked }

    private let repository: (any ShiftDriverRepository)?
    private(set) var state: State = .connecting
    private(set) var active: ActiveShift?
    private(set) var displayName: String?
    private(set) var profileUnavailable = false
    private(set) var shiftNeedsRefresh = false
    private(set) var historyRevision = 0
    var canRetryServer: Bool {
        state == .blocked || (state == .ready && (shiftNeedsRefresh || profileUnavailable))
    }
    private(set) var busy = false
    private(set) var notice: VehicleNotice?
    private var localFailure: String?

    init(repository: (any ShiftDriverRepository)?) { self.repository = repository }

    func refresh() async {
        guard !busy else { return }
        guard let repository else { state = .unavailable; return }
        await run {
            let signedIn = await repository.restoreSession()
            try Task.checkCancellation()
            guard signedIn else {
                self.clearSession()
                self.state = .signedOut
                return
            }
            try await self.load(repository)
        }
    }

    func retryServer() async {
        guard !busy, canRetryServer else { return }
        if state == .ready, profileUnavailable, !shiftNeedsRefresh, let repository {
            await run { try await self.loadProfile(repository) }
        } else {
            await refresh()
        }
    }

    func loadShiftHistory() async throws -> [DriverShiftHistoryEntry] {
        guard let repository, state == .ready else { throw DriverError.authorization }
        return try await VehicleDeadline.run(after: .seconds(12)) {
            try await repository.shiftHistory()
        }
    }

    func signIn(email: String, password: String) async {
        guard let repository else { return }
        await run {
            do {
                try await repository.signIn(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
            } catch {
                self.recordLocalFailure("Auth", error)
                throw error
            }
            try await self.load(repository)
        }
    }

    func signOut() async {
        guard let repository else { return }
        await run {
            try repository.signOut()
            self.clearSession()
            self.state = .signedOut
        }
    }

    func saveDisplayName(_ value: String) async {
        guard let repository, state == .needsDisplayName else { return }
        guard let name = DriverDisplayName.normalized(value) else {
            notice = .init(message: DriverError.invalidProfile.localizedDescription, style: .warning)
            return
        }
        await run {
            self.displayName = try await repository.createDriverProfile(displayName: name)
            self.profileUnavailable = false
            self.state = .ready
        }
    }

    private func clearSession() {
        active = nil
        displayName = nil
        profileUnavailable = false
        shiftNeedsRefresh = false
    }

    func start(plate: String, odometer: String, note: String) async {
        guard let repository, state == .ready, !shiftNeedsRefresh, active == nil else { return }
        let clean = plate.filter { !$0.isWhitespace && $0 != "-" }
        guard clean.utf8.allSatisfy({ (48...57).contains($0) }), (7...8).contains(clean.count),
              let km = Int(odometer), (0...9_999_999).contains(km), note.utf16.count <= 500 else {
            notice = .init(message: "יש להזין לוחית עם 7–8 ספרות, מד אוץ תקין והערה עד 500 תווים.", style: .warning)
            return
        }
        await run {
            let shift = try await self.confirmShiftWrite {
                try await repository.open(plate: clean, km: km, note: note)
            }
            self.active = shift
            self.historyRevision += 1
            self.notice = .init(message: "המשמרת נפתחה ונשמרה.", style: .success)
            if shift.openedAt == nil { self.loadOpeningTime(repository, for: shift.id) }
        }
    }

    func end(odometer: String, note: String) async {
        guard let repository, state == .ready, !shiftNeedsRefresh, let active else { return }
        guard let km = Int(odometer), (active.startKm...9_999_999).contains(km), note.utf16.count <= 500 else {
            notice = .init(message: "ק״מ בסיום חייב להיות לפחות כמו בפתיחה, והערה עד 500 תווים.", style: .warning)
            return
        }
        await run {
            try await self.confirmShiftWrite {
                try await repository.close(active, km: km, note: note)
            }
            self.active = nil
            self.historyRevision += 1
            self.notice = .init(message: "המשמרת נסגרה והעדכון נשמר.", style: .success)
        }
    }

    private func confirmShiftWrite<Value: Sendable>(
        _ operation: @escaping @MainActor () async throws -> Value
    ) async throws -> Value {
        do { return try await VehicleDeadline.run(after: .seconds(15), operation: operation) }
        catch {
            if !(error is CancellationError) && !Task.isCancelled { shiftNeedsRefresh = true }
            throw error
        }
    }

    private func loadProfile(_ repository: any ShiftDriverRepository) async throws {
        do {
            let name = try await repository.driverDisplayName()
            try Task.checkCancellation()
            displayName = name
            profileUnavailable = false
            state = name == nil ? .needsDisplayName : .ready
        } catch {
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            // A profile error is not evidence of a missing name. Let shift work continue.
            profileUnavailable = true
            state = .ready
        }
    }

    private func load(_ repository: any ShiftDriverRepository) async throws {
        do {
            let shift = try await VehicleDeadline.run(after: .seconds(12)) {
                try await repository.activeShift()
            }
            try Task.checkCancellation()
            if active?.id != shift?.id || active?.openedAt != shift?.openedAt { historyRevision += 1 }
            active = shift
            shiftNeedsRefresh = false
            try await loadProfile(repository)
        } catch {
            if !Task.isCancelled && !(error is CancellationError) {
                recordLocalFailure("Firestore", error)
                clearSession()
                state = .blocked
            }
            throw error
        }
    }

    private func loadOpeningTime(_ repository: any ShiftDriverRepository, for id: String) {
        // The transaction already succeeded. A display-only read must not delay
        // acknowledgment or overwrite another shift after refresh or sign-out.
        Task { [weak self] in
            guard let updated = try? await repository.activeShift(), updated.id == id,
                  updated.openedAt != nil, let self,
                  self.state == .ready, self.active?.id == id else { return }
            self.active = updated
        }
    }

    private func run(_ operation: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        notice = nil
        localFailure = nil
        defer { busy = false }
        do { try await operation() }
        catch is CancellationError {}
        catch let error as DriverSignInError { notice = .init(message: error.localizedDescription, style: .error) }
        catch let error as DriverError { notice = .init(message: error.localizedDescription, style: .error) }
        catch {
            let fallback = "הפעולה לא אומתה מול השרת. בדוק את החיבור ורענן לפני ניסיון נוסף."
            notice = .init(message: localFailure.map { fallback + "\n" + $0 } ?? fallback, style: .error)
        }
    }

    private func recordLocalFailure(_ stage: String, _ error: any Error) {
        #if DEBUG
        guard !Task.isCancelled,
              FirebaseShiftDriver.usesEmulator else { return }
        let issue = error as NSError
        let cause = issue.userInfo[NSUnderlyingErrorKey] as? NSError
        let suffix = cause.map { " (\($0.domain) \($0.code))" } ?? ""
        let diagnostic = "\(stage): \(issue.domain) \(issue.code)\(suffix)"
        localFailure = diagnostic
        Logger(subsystem: "com.netanelamar.vehiclelogbook", category: "LocalDiagnostics")
            .error("[VehicleLogbook] \(diagnostic, privacy: .public)")
        #endif
    }
}
