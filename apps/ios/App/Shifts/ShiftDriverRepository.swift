import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseStorage
import Foundation
import OSLog
import StarterCore

struct ActiveShift: Sendable {
    let id: String
    let plate: String
    let startKm: Int
    let openedAt: Date?
}

struct DriverShiftHistoryEntry: Identifiable, Sendable {
    let id: String
    let plate: String
    let startKm: Int
    let endKm: Int?
    let openedAt: Date
    let closedAt: Date?
}

enum DriverError: LocalizedError {
    case configuration, authorization, invalidShift, alreadyOpen, alreadyClosed, invalidProfile

    var errorDescription: String? {
        switch self {
        case .configuration: "חיבור Firebase עדיין לא הוגדר."
        case .authorization: "לחשבון הזה אין הרשאת נהג."
        case .invalidShift: "נתוני המשמרת אינם תקינים."
        case .invalidProfile: "יש להזין שם תקין, עד 100 תווים."
        case .alreadyOpen: "כבר קיימת משמרת פתוחה. יש לרענן."
        case .alreadyClosed: "המשמרת אינה פתוחה. יש לרענן."
        }
    }
}

enum DriverSignInError: LocalizedError {
    case credentials, emailFormat, network, throttled, disabled, configuration, unknown

    var errorDescription: String? {
        switch self {
        case .credentials: "השירות לא הצליח לאמת את האימייל והסיסמה בסביבה הזו. בדוק ששניהם שייכים לחשבון הנהג."
        case .emailFormat: "כתובת האימייל שהוזנה אינה בפורמט תקין."
        case .network: "לא ניתן להגיע לשירות ההתחברות. בדוק את החיבור ונסה שוב."
        case .throttled: "השירות הגביל זמנית את ניסיונות הכניסה. המתן ונסה שוב מאוחר יותר."
        case .disabled: "חשבון הנהג מושבת. פנה למנהל."
        case .configuration: "שירות ההתחברות לא מוגדר לאפליקציה בסביבה הזו."
        case .unknown: "שירות ההתחברות לא השלים את הכניסה. נסה שוב."
        }
    }

    static func from(_ error: NSError) -> Self {
        guard error.domain == AuthErrors.domain else { return .unknown }
        switch AuthErrorCode(rawValue: error.code) {
        case .invalidCredential, .wrongPassword, .userNotFound: return .credentials
        case .invalidEmail: return .emailFormat
        case .networkError: return .network
        case .tooManyRequests: return .throttled
        case .userDisabled: return .disabled
        case .operationNotAllowed, .invalidAPIKey, .appNotAuthorized: return .configuration
        default: return .unknown
        }
    }
}

@MainActor
protocol ShiftDriverRepository {
    func signIn(email: String, password: String) async throws
    func signOut() throws
    func restoreSession() async -> Bool
    func activeShift() async throws -> ActiveShift?
    func driverDisplayName() async throws -> String?
    func createDriverProfile(displayName: String) async throws -> String
    func shiftHistory() async throws -> [DriverShiftHistoryEntry]
    func open(plate: String, km: Int, note: String) async throws -> ActiveShift
    func close(_ shift: ActiveShift, km: Int, note: String) async throws
}

@MainActor
final class FirebaseShiftDriver: ShiftDriverRepository {
    private let auth: Auth
    private let db: Firestore
    private var photoStorage: Storage?
    private weak var photoCacheUser: User?
    private let photoSideCache = SessionReadCache<String, [ServicePhotoSide]>(
        ttl: .seconds(120), maxEntries: 128, maxCost: 128
    )
    private struct PhotoKey: Hashable {
        let eventID: String
        let side: ServicePhotoSide
    }
    private let photoDataCache = SessionReadCache<PhotoKey, Data>(
        ttl: .seconds(300), maxEntries: 32, maxCost: 24 * 1024 * 1024
    )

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
        do {
            _ = try await auth.signIn(withEmail: email, password: password)
        } catch {
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            let issue = error as NSError
            #if DEBUG
            let backend = Self.usesEmulator ? "emulator" : "dev"
            Logger(subsystem: "com.netanelamar.vehiclelogbook", category: "SignIn")
                .error("Sign-in failed [\(backend, privacy: .public)] \(issue.domain, privacy: .public) \(issue.code, privacy: .public)")
            #endif
            throw DriverSignInError.from(issue)
        }
    }

    func signOut() throws {
        try auth.signOut()
        clearPhotoCache()
    }

    private func clearPhotoCache() {
        photoSideCache.clear()
        photoDataCache.clear()
        photoCacheUser = nil
    }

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

    func driverDisplayName() async throws -> String? {
        guard let user = auth.currentUser else { throw DriverError.authorization }
        let profile = try await db.collection("driverProfiles").document(user.uid).getDocument(source: .server)
        try Task.checkCancellation()
        guard auth.currentUser === user else { throw CancellationError() }
        guard profile.exists else { return nil }
        guard let name = profile.data()?["displayName"] as? String,
              let clean = DriverDisplayName.normalized(name) else { throw DriverError.invalidProfile }
        return clean
    }

    func createDriverProfile(displayName: String) async throws -> String {
        guard let user = auth.currentUser else { throw DriverError.authorization }
        guard let name = DriverDisplayName.normalized(displayName) else { throw DriverError.invalidProfile }
        let profile = db.collection("driverProfiles").document(user.uid)
        let result = try await db.runTransaction { transaction, error in
            do {
                let existing = try transaction.getDocument(profile)
                if existing.exists {
                    guard let saved = existing.data()?["displayName"] as? String,
                          let clean = DriverDisplayName.normalized(saved) else { throw DriverError.invalidProfile }
                    return clean
                }
                transaction.setData(["displayName": name], forDocument: profile)
                return name
            } catch let cause {
                error?.pointee = cause as NSError
                return nil
            }
        }
        try Task.checkCancellation()
        guard auth.currentUser === user else { throw CancellationError() }
        guard let saved = result as? String else { throw DriverError.invalidProfile }
        return saved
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
        guard let user = auth.currentUser else { throw DriverError.authorization }
        let snapshot = try await db.collection("serviceEvents")
            .whereField("driverId", isEqualTo: user.uid).getDocuments(source: .server)
        try checkSession(user)
        return try snapshot.documents.map { try decodeServiceEvent($0, uid: user.uid) }.sorted { lhs, rhs in
            lhs.arrivedAt == rhs.arrivedAt ? lhs.id < rhs.id : lhs.arrivedAt > rhs.arrivedAt
        }
    }

    func serviceEvent(id: String) async throws -> ServiceEvent {
        guard let user = auth.currentUser else { throw DriverError.authorization }
        let item = try await db.collection("serviceEvents").document(id).getDocument(source: .server)
        try checkSession(user)
        return try decodeServiceEvent(item, uid: user.uid)
    }

    private func decodeServiceEvent(_ item: DocumentSnapshot, uid: String) throws -> ServiceEvent {
        guard let row = item.data(), row["driverId"] as? String == uid,
              let plate = row["plate"] as? String,
              let type = row["kind"] as? String, let kind = ServiceKind(rawValue: type),
              let place = row["place"] as? String, let note = row["note"] as? String,
              let value = row["stage"] as? String, let stage = ServiceStage(rawValue: value),
              let arrived = row["arrivedAt"] as? Timestamp else { throw ServiceEventError.invalidRecord }
        return ServiceEvent(
            id: item.documentID, plate: plate, kind: kind, place: place, note: note, stage: stage,
            arrivedAt: arrived.dateValue(), handedOverAt: (row["handedOverAt"] as? Timestamp)?.dateValue(),
            pickedUpAt: (row["pickedUpAt"] as? Timestamp)?.dateValue(),
            departedAt: (row["departedAt"] as? Timestamp)?.dateValue(),
            arrivalKm: row["arrivalKm"] as? Int, departureKm: row["departureKm"] as? Int
        )
    }

    func recordArrival(_ draft: ServiceDraft, id: String) async throws {
        guard let user = auth.currentUser else { throw DriverError.authorization }
        guard id.utf8.count == 20, id.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
        }) else { throw ServiceEventError.invalidRecord }
        let row = db.collection("serviceEvents").document(id)
        let driverID = user.uid
        do {
            _ = try await db.runTransaction { @Sendable transaction, _ in
                var fields: [String: Any] = [
                    "driverId": driverID, "plate": draft.plate, "kind": draft.kind.rawValue,
                    "place": draft.place, "note": draft.note, "stage": ServiceStage.arrived.rawValue,
                    "arrivedAt": FieldValue.serverTimestamp()
                ]
                if let km = draft.arrivalKm { fields["arrivalKm"] = km }
                transaction.setData(fields, forDocument: row)
                return nil
            }
        } catch {
            // A stable ID makes retry safe even if an earlier attempt committed but
            // lost its acknowledgement. Rules disallow rewriting an existing arrival.
            try checkSession(user)
            if let existing = try? await serviceEvent(id: id), draft.matches(existing) {
                try checkSession(user)
                return
            }
            throw error
        }
        try checkSession(user)
    }

    func uploadServicePhoto(_ jpeg: Data, side: ServicePhotoSide, eventID: String) async throws {
        guard jpeg.count >= 4, jpeg.count <= ServicePhotoSide.maxJPEGBytes,
              jpeg.starts(with: [0xff, 0xd8, 0xff]), jpeg.suffix(2).elementsEqual([0xff, 0xd9]) else {
            throw ServiceEventError.invalidPhoto
        }
        let (user, folder) = try photoFolder(eventID: eventID)
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"
        metadata.cacheControl = "private, no-store"
        // Every side has one stable path, including on retry.
        let upload = CancellableServicePhotoUpload()
        try await upload.put(jpeg, into: folder.child("\(side.rawValue).jpg"), metadata: metadata)
        guard auth.currentUser === user else { throw CancellationError() }
        photoSideCache.invalidate(eventID)
        photoDataCache.invalidate(PhotoKey(eventID: eventID, side: side))
        try Task.checkCancellation()
    }

    func servicePhotoSides(eventID: String) async throws -> [ServicePhotoSide] {
        let (user, folder) = try photoFolder(eventID: eventID)
        let sides = try await photoSideCache.value(for: eventID) { [self] in
            async let front = hasServicePhoto(.front, in: folder)
            async let right = hasServicePhoto(.right, in: folder)
            async let left = hasServicePhoto(.left, in: folder)
            async let rear = hasServicePhoto(.rear, in: folder)
            let saved = try await [front, right, left, rear]
            try checkSession(user)
            return zip(ServicePhotoSide.displayOrder, saved).compactMap { $0.1 ? $0.0 : nil }
        }
        try checkSession(user)
        return sides
    }

    func downloadServicePhoto(_ side: ServicePhotoSide, eventID: String) async throws -> Data {
        let (user, folder) = try photoFolder(eventID: eventID)
        let key = PhotoKey(eventID: eventID, side: side)
        let bytes = try await photoDataCache.value(for: key, cost: { $0.count }) { [self] in
            let data = try await folder.child("\(side.rawValue).jpg")
                .data(maxSize: Int64(ServicePhotoSide.maxJPEGBytes))
            try checkSession(user)
            guard data.starts(with: [0xff, 0xd8, 0xff]), data.suffix(2).elementsEqual([0xff, 0xd9]) else {
                throw ServiceEventError.invalidPhoto
            }
            return data
        }
        try checkSession(user)
        return bytes
    }

    private func hasServicePhoto(_ side: ServicePhotoSide, in folder: StorageReference) async throws -> Bool {
        do {
            let metadata = try await folder.child("\(side.rawValue).jpg").getMetadata()
            return metadata.size > 0
        } catch let error as NSError where error.domain == StorageErrorDomain
            && error.code == StorageErrorCode.objectNotFound.rawValue {
            return false
        }
    }

    private func checkSession(_ user: User) throws {
        try Task.checkCancellation()
        guard auth.currentUser === user else { throw CancellationError() }
    }

    private func photoFolder(eventID: String) throws -> (User, StorageReference) {
        guard let user = auth.currentUser else { throw DriverError.authorization }
        guard eventID.utf8.count == 20, eventID.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
        }) else { throw ServiceEventError.invalidRecord }
        try Task.checkCancellation()
        if photoCacheUser !== user {
            clearPhotoCache()
            photoCacheUser = user
        }
        if photoStorage == nil {
            if Self.usesEmulator {
                let storage = Storage.storage(url: "gs://demo-vehiclelogbook.appspot.com")
                storage.useEmulator(withHost: "127.0.0.1", port: 9199)
                photoStorage = storage
            } else {
                guard FirebaseApp.app()?.options.storageBucket?.isEmpty == false else {
                    throw ServiceEventError.photoStorageUnavailable
                }
                photoStorage = Storage.storage()
            }
        }
        guard let photoStorage else { throw ServiceEventError.photoStorageUnavailable }
        photoStorage.maxUploadRetryTime = 30
        photoStorage.maxDownloadRetryTime = 15
        photoStorage.maxOperationRetryTime = 15
        return (user, photoStorage.reference().child("serviceEventPhotos").child(user.uid).child(eventID))
    }

    func updateServiceEvent(_ event: ServiceEvent, to stage: ServiceStage, departureKm: Int?) async throws {
        guard event.stage.next.contains(stage) else { throw ServiceEventError.changed }
        guard (stage == .departed || departureKm == nil),
              ServiceMileage.valid(arrival: event.arrivalKm, departure: departureKm)
        else { throw ServiceEventError.invalidMileage }
        let user = try uid()
        let row = db.collection("serviceEvents").document(event.id)
        let previous = event.stage.rawValue
        _ = try await db.runTransaction { @Sendable transaction, error in
            do {
                let existing = try transaction.getDocument(row)
                guard existing.data()?["driverId"] as? String == user,
                      existing.data()?["stage"] as? String == previous,
                      existing.data()?["arrivalKm"] as? Int == event.arrivalKm else { throw ServiceEventError.changed }
                var fields: [String: Any] = [
                    "stage": stage.rawValue, stage.timestampField: FieldValue.serverTimestamp()
                ]
                if let departureKm { fields["departureKm"] = departureKm }
                transaction.updateData(fields, forDocument: row)
                return nil
            } catch let cause {
                error?.pointee = cause as NSError
                return nil
            }
        }
    }
    func editServiceEvent(_ event: ServiceEvent, details: ServiceDraft, departureKm: Int?) async throws {
        guard event.plate == details.plate else { throw ServiceEventError.changed }
        guard (event.stage == .departed || departureKm == nil),
              ServiceMileage.valid(arrival: details.arrivalKm, departure: departureKm)
        else { throw ServiceEventError.invalidMileage }
        let user = try uid()
        let row = db.collection("serviceEvents").document(event.id)
        _ = try await db.runTransaction { @Sendable transaction, error in
            do {
                let snapshot = try transaction.getDocument(row)
                guard let data = snapshot.data(), data["driverId"] as? String == user,
                      data["stage"] as? String == event.stage.rawValue,
                      data["plate"] as? String == event.plate, data["kind"] as? String == event.kind.rawValue,
                      data["place"] as? String == event.place, data["note"] as? String == event.note,
                      data["arrivalKm"] as? Int == event.arrivalKm, data["departureKm"] as? Int == event.departureKm
                else { throw ServiceEventError.changed }
                var fields: [String: Any] = ["kind": details.kind.rawValue, "place": details.place, "note": details.note]
                if let km = details.arrivalKm { fields["arrivalKm"] = km }
                else if event.arrivalKm != nil { fields["arrivalKm"] = FieldValue.delete() }
                if let departureKm { fields["departureKm"] = departureKm }
                else if event.departureKm != nil { fields["departureKm"] = FieldValue.delete() }
                transaction.updateData(fields, forDocument: row)
                return nil
            } catch let cause {
                error?.pointee = cause as NSError
                return nil
            }
        }
    }
}


/// Cancel the SDK task as well as the Swift waiter. The callback and cancellation
/// are serialized on MainActor so only one resumes the continuation.
@MainActor
private final class CancellableServicePhotoUpload {
    private var task: StorageUploadTask?
    private var waiter: CheckedContinuation<Void, Error>?

    func put(_ data: Data, into reference: StorageReference, metadata: StorageMetadata) async throws {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { continuation in
                waiter = continuation
                task = reference.putData(data, metadata: metadata) { [weak self] _, error in
                    Task { @MainActor in
                        if let error { self?.complete(.failure(error)) }
                        else { self?.complete(.success(())) }
                    }
                }
            }
        } onCancel: {
            Task { @MainActor in
                self.task?.cancel()
                self.complete(.failure(CancellationError()))
            }
        }
    }

    private func complete(_ result: Result<Void, Error>) {
        let continuation = waiter
        waiter = nil
        task = nil
        continuation?.resume(with: result)
    }
}
