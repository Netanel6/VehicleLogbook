import Foundation
import Observation
import OSLog

@MainActor
@Observable
final class ShiftDriverModel {
    enum State { case connecting, unavailable, signedOut, ready, blocked }

    private let repository: (any ShiftDriverRepository)?
    private(set) var state: State = .connecting
    private(set) var active: ActiveShift?
    private(set) var busy = false
    private(set) var message: String?
    private var localFailure: String?

    init(repository: (any ShiftDriverRepository)?) { self.repository = repository }

    func refresh() async {
        guard !busy else { return }
        guard let repository else { state = .unavailable; return }
        guard repository.hasSession() else { state = .signedOut; return }
        await run { try await self.load(repository) }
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
            self.active = nil
            self.state = .signedOut
        }
    }

    func start(plate: String, odometer: String, note: String) async {
        guard let repository, state == .ready, active == nil else { return }
        let clean = plate.filter { !$0.isWhitespace && $0 != "-" }
        guard clean.utf8.allSatisfy({ (48...57).contains($0) }), (7...8).contains(clean.count),
              let km = Int(odometer), (0...9_999_999).contains(km), note.utf16.count <= 500 else {
            message = "יש להזין לוחית עם 7–8 ספרות, מד אוץ תקין והערה עד 500 תווים."
            return
        }
        await run {
            self.active = try await repository.open(plate: clean, km: km, note: note)
            self.message = "המשמרת נשמרה בשרת."
        }
    }

    func end(odometer: String, note: String) async {
        guard let repository, state == .ready, let active else { return }
        guard let km = Int(odometer), (active.startKm...9_999_999).contains(km), note.utf16.count <= 500 else {
            message = "ק״מ בסיום חייב להיות לפחות כמו בפתיחה, והערה עד 500 תווים."
            return
        }
        await run {
            try await repository.close(active, km: km, note: note)
            self.active = nil
            self.message = "סגירת המשמרת נשמרה בשרת."
        }
    }

    private func load(_ repository: any ShiftDriverRepository) async throws {
        do {
            let shift = try await repository.activeShift()
            try Task.checkCancellation()
            active = shift
            state = .ready
        } catch {
            if !Task.isCancelled {
                recordLocalFailure("Firestore", error)
                active = nil
                state = .blocked
            }
            throw error
        }
    }

    private func run(_ operation: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        message = nil
        localFailure = nil
        defer { busy = false }
        do { try await operation() }
        catch is CancellationError {}
        catch let error as DriverError { message = error.localizedDescription }
        catch {
            let fallback = "הפעולה לא אומתה מול השרת. בדוק את החיבור ורענן לפני ניסיון נוסף."
            message = localFailure.map { fallback + "\n" + $0 } ?? fallback
        }
    }

    private func recordLocalFailure(_ stage: String, _ error: any Error) {
        #if DEBUG
        guard !Task.isCancelled,
              ProcessInfo.processInfo.arguments.contains("--firebase-emulator") else { return }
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
