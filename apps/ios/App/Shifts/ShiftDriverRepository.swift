import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation

struct ActiveShift {
    let id: String
    let plate: String
    let startKm: Int
    let openedAt: Date?
}

struct DriverShiftHistoryEntry: Identifiable {
    let id: String
    let plate: String
    let startKm: Int
    let endKm: Int?
    let openedAt: Date
    let closedAt: Date?
}

enum DriverError: LocalizedError {
    case configuration, authorization, invalidShift, alreadyOpen, alreadyClosed

    var errorDescription: String? {
        switch self {
        case .configuration: "חיבור Firebase עדיין לא הוגדר."
        case .authorization: "לחשבון הזה אין הרשאת נהג."
        case .invalidShift: "נתוני המשמרת אינם תקינים."
        case .alreadyOpen: "כבר קיימת משמרת פתוחה. יש לרענן."
        case .alreadyClosed: "המשמרת אינה פתוחה. יש לרענן."
        }
    }
}

@MainActor
protocol ShiftDriverRepository {
    func signIn(email: String, password: String) async throws
    func signOut() throws
    func restoreSession() async -> Bool
    func activeShift() async throws -> ActiveShift?
    func shiftHistory() async throws -> [DriverShiftHistoryEntry]
    func open(plate: String, km: Int, note: String) async throws -> ActiveShift
    func close(_ shift: ActiveShift, km: Int, note: String) async throws
}

@MainActor
final class FirebaseShiftDriver: ShiftDriverRepository {
    private let auth: Auth
    private let db: Firestore

    static var usesEmulator: Bool {
        #if VEHICLE_FIREBASE_EMULATOR && targetEnvironment(simulator)
        true
        #elseif DEBUG && targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("--firebase-emulator")
        #else
        false
        #endif
    }

    static func connect() throws -> FirebaseShiftDriver {
        let useEmulator = usesEmulator
        if FirebaseApp.app() == nil {
            if useEmulator {
                let config = FirebaseOptions(googleAppID: "1:1234567890:ios:1234567890abcdef", gcmSenderID: "1234567890")
                config.projectID = "demo-vehiclelogbook"
                config.apiKey = "vehicle-logbook-emulator"
                FirebaseApp.configure(options: config)
            } else {
                guard let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
                      let config = FirebaseOptions(contentsOfFile: path),
                      config.projectID == "vehiclelogbook-netanel-dev" else { throw DriverError.configuration }
                FirebaseApp.configure(options: config)
            }
        }
        let driver = FirebaseShiftDriver(auth: Auth.auth(), db: Firestore.firestore())
        if useEmulator {
            driver.auth.useEmulator(withHost: "127.0.0.1", port: 9099)
            let settings = driver.db.settings
            settings.host = "127.0.0.1:8080"
            // The loopback emulator serves cleartext HTTP/2, unlike Cloud Firestore.
            settings.isSSLEnabled = false
            driver.db.settings = settings
        }
        return driver
    }

    private init(auth: Auth, db: Firestore) {
        self.auth = auth
        self.db = db
    }

    func restoreSession() async -> Bool {
        // currentUser may still be nil during Firebase Auth startup. Its first
        // callback runs asynchronously on the main queue after persistence loads.
        await withCheckedContinuation { continuation in
            var handle: NSObjectProtocol?
            handle = auth.addStateDidChangeListener { auth, user in
                guard let registered = handle else { return }
                handle = nil
                auth.removeStateDidChangeListener(registered)
                continuation.resume(returning: user != nil)
            }
        }
    }

    func signIn(email: String, password: String) async throws {
        _ = try await auth.signIn(withEmail: email, password: password)
    }

    func signOut() throws { try auth.signOut() }

    private func uid() throws -> String {
        guard let uid = auth.currentUser?.uid else { throw DriverError.authorization }
        return uid
    }

    func activeShift() async throws -> ActiveShift? {
        let uid = try uid()
        let role = try await db.collection("members").document(uid).getDocument(source: .server)
        guard role.data()?["role"] as? String == "driver" else { throw DriverError.authorization }
        let marker = try await db.collection("activeShifts").document(uid).getDocument(source: .server)
        guard marker.exists else { return nil }
        guard let id = marker.data()?["shiftId"] as? String else { throw DriverError.invalidShift }
        let row = try await db.collection("shifts").document(id).getDocument(source: .server)
        guard let data = row.data(), data["driverId"] as? String == uid,
              data["status"] as? String == "open", let plate = data["plate"] as? String,
              let startKm = data["startKm"] as? Int else { throw DriverError.invalidShift }
        return ActiveShift(id: id, plate: plate, startKm: startKm, openedAt: (data["openedAt"] as? Timestamp)?.dateValue())
    }

    func shiftHistory() async throws -> [DriverShiftHistoryEntry] {
        guard let user = auth.currentUser else { throw DriverError.authorization }
        let uid = user.uid
        // The existing rules authorize a driver only when every matching row
        // has that driver's UID. This equality also uses a single-field index.
        let result = try await db.collection("shifts")
            .whereField("driverId", isEqualTo: uid).getDocuments(source: .server)
        try Task.checkCancellation()
        guard auth.currentUser === user else { throw CancellationError() }
        return try result.documents.map { document in
            let row = document.data()
            guard row["driverId"] as? String == uid,
                  let plate = row["plate"] as? String,
                  let startKm = row["startKm"] as? Int,
                  let openedAt = row["openedAt"] as? Timestamp,
                  let status = row["status"] as? String else { throw DriverError.invalidShift }
            let endKm = row["endKm"] as? Int
            let closedAt = (row["closedAt"] as? Timestamp)?.dateValue()
            guard (status == "open" && endKm == nil && closedAt == nil)
                    || (status == "closed" && endKm != nil && closedAt != nil) else {
                throw DriverError.invalidShift
            }
            return DriverShiftHistoryEntry(
                id: document.documentID, plate: plate, startKm: startKm,
                endKm: endKm, openedAt: openedAt.dateValue(), closedAt: closedAt
            )
        }.sorted { lhs, rhs in
            lhs.openedAt == rhs.openedAt ? lhs.id < rhs.id : lhs.openedAt > rhs.openedAt
        }
    }

    func open(plate: String, km: Int, note: String) async throws -> ActiveShift {
        let uid = try uid()
        let marker = db.collection("activeShifts").document(uid)
        let row = db.collection("shifts").document()
        _ = try await db.runTransaction { transaction, error in
            do {
                let existing = try transaction.getDocument(marker)
                guard !existing.exists else { throw DriverError.alreadyOpen }
                transaction.setData([
                    "driverId": uid, "plate": plate, "startKm": km, "startNote": note,
                    "openedAt": FieldValue.serverTimestamp(), "status": "open"
                ], forDocument: row)
                transaction.setData(["shiftId": row.documentID], forDocument: marker)
                return nil
            } catch let cause {
                error?.pointee = cause as NSError
                return nil
            }
        }
        return ActiveShift(id: row.documentID, plate: plate, startKm: km, openedAt: nil)
    }

    func close(_ shift: ActiveShift, km: Int, note: String) async throws {
        let uid = try uid()
        let marker = db.collection("activeShifts").document(uid)
        let row = db.collection("shifts").document(shift.id)
        _ = try await db.runTransaction { transaction, error in
            do {
                let existing = try transaction.getDocument(marker)
                guard existing.data()?["shiftId"] as? String == shift.id else { throw DriverError.alreadyClosed }
                transaction.updateData([
                    "endKm": km, "endNote": note, "closedAt": FieldValue.serverTimestamp(), "status": "closed"
                ], forDocument: row)
                transaction.deleteDocument(marker)
                return nil
            } catch let cause {
                error?.pointee = cause as NSError
                return nil
            }
        }
    }
}

extension FirebaseShiftDriver: ServiceEventsRepository {
    func serviceEvents() async throws -> [ServiceEvent] {
        let user = try uid()
        let snapshot = try await db.collection("serviceEvents")
            .whereField("driverId", isEqualTo: user).getDocuments(source: .server)
        return try snapshot.documents.map { item in
            let row = item.data()
            guard let plate = row["plate"] as? String,
                  let type = row["kind"] as? String, let kind = ServiceKind(rawValue: type),
                  let place = row["place"] as? String, let note = row["note"] as? String,
                  let value = row["stage"] as? String, let stage = ServiceStage(rawValue: value),
                  let arrived = row["arrivedAt"] as? Timestamp else { throw ServiceEventError.invalidRecord }
            return ServiceEvent(
                id: item.documentID, plate: plate, kind: kind, place: place, note: note, stage: stage,
                arrivedAt: arrived.dateValue(), handedOverAt: (row["handedOverAt"] as? Timestamp)?.dateValue(),
                pickedUpAt: (row["pickedUpAt"] as? Timestamp)?.dateValue(),
                departedAt: (row["departedAt"] as? Timestamp)?.dateValue()
            )
        }.sorted { lhs, rhs in
            lhs.arrivedAt == rhs.arrivedAt ? lhs.id < rhs.id : lhs.arrivedAt > rhs.arrivedAt
        }
    }

    func recordArrival(_ draft: ServiceDraft) async throws {
        let user = try uid()
        let row = db.collection("serviceEvents").document()
        _ = try await db.runTransaction { @Sendable transaction, _ in
            transaction.setData([
                "driverId": user, "plate": draft.plate, "kind": draft.kind.rawValue,
                "place": draft.place, "note": draft.note, "stage": ServiceStage.arrived.rawValue,
                "arrivedAt": FieldValue.serverTimestamp()
            ], forDocument: row)
            return nil
        }
    }

    func updateServiceEvent(_ event: ServiceEvent, to stage: ServiceStage) async throws {
        guard event.stage.next.contains(stage) else { throw ServiceEventError.changed }
        let user = try uid()
        let row = db.collection("serviceEvents").document(event.id)
        let previous = event.stage.rawValue
        _ = try await db.runTransaction { @Sendable transaction, error in
            do {
                let existing = try transaction.getDocument(row)
                guard existing.data()?["driverId"] as? String == user,
                      existing.data()?["stage"] as? String == previous else { throw ServiceEventError.changed }
                transaction.updateData([
                    "stage": stage.rawValue, stage.timestampField: FieldValue.serverTimestamp()
                ], forDocument: row)
                return nil
            } catch let cause {
                error?.pointee = cause as NSError
                return nil
            }
        }
    }
}
