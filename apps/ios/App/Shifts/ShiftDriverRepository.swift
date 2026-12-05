import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation

struct ActiveShift {
    let id: String
    let plate: String
    let startKm: Int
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
    func hasSession() -> Bool
    func activeShift() async throws -> ActiveShift?
    func open(plate: String, km: Int, note: String) async throws -> ActiveShift
    func close(_ shift: ActiveShift, km: Int, note: String) async throws
}

@MainActor
final class FirebaseShiftDriver: ShiftDriverRepository {
    private let auth: Auth
    private let db: Firestore

    static func connect() throws -> FirebaseShiftDriver {
        let useEmulator = ProcessInfo.processInfo.arguments.contains("--firebase-emulator")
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
            driver.db.useEmulator(withHost: "127.0.0.1", port: 8080)
        }
        return driver
    }

    private init(auth: Auth, db: Firestore) {
        self.auth = auth
        self.db = db
    }

    func hasSession() -> Bool { auth.currentUser != nil }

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
        return ActiveShift(id: id, plate: plate, startKm: startKm)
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
        return ActiveShift(id: row.documentID, plate: plate, startKm: km)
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
