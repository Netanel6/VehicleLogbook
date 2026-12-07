import Foundation

enum ServiceKind: String, CaseIterable, Identifiable, Sendable {
    case garage, wash, tires, fuelDevice, other
    var id: Self { self }
    var title: String {
        switch self {
        case .garage: "מוסך"
        case .wash: "שטיפה"
        case .tires: "פנצ׳ריה"
        case .fuelDevice: "דלקן"
        case .other: "אחר"
        }
    }
}

enum ServicePhotoSide: String, CaseIterable, Identifiable, Sendable {
    case front, right, rear, left
    var id: Self { self }
    static let maxJPEGBytes = 8 * 1024 * 1024
    static let displayOrder: [Self] = [.front, .right, .left, .rear]

    var title: String {
        switch self {
        case .front: "קדימה"
        case .right: "ימין"
        case .rear: "אחורה"
        case .left: "שמאל"
        }
    }
}

enum ServiceStage: String, Sendable {
    case arrived, handedOver, pickedUp, departed
    var title: String {
        switch self {
        case .arrived: "הגעה"
        case .handedOver: "מסירת הרכב"
        case .pickedUp: "קבלת הרכב"
        case .departed: "יציאת הרכב"
        }
    }
    var timestampField: String {
        switch self {
        case .arrived: "arrivedAt"
        case .handedOver: "handedOverAt"
        case .pickedUp: "pickedUpAt"
        case .departed: "departedAt"
        }
    }
    var next: [Self] {
        switch self {
        case .arrived: [.handedOver, .departed]
        case .handedOver: [.pickedUp]
        case .pickedUp: [.departed]
        case .departed: []
        }
    }
}

struct ServiceEvent: Identifiable, Sendable {
    let id: String
    let plate: String
    let kind: ServiceKind
    let place: String
    let note: String
    let stage: ServiceStage
    let arrivedAt: Date
    let handedOverAt: Date?
    let pickedUpAt: Date?
    let departedAt: Date?
    let arrivalKm: Int?
    let departureKm: Int?

    var historyDate: Date { departedAt ?? arrivedAt }

    static func completedHistory(in events: [Self]) -> [Self] {
        events.filter { $0.stage == .departed }.sorted { lhs, rhs in
            lhs.historyDate == rhs.historyDate ? lhs.id < rhs.id : lhs.historyDate > rhs.historyDate
        }
    }
}

enum ServiceMileage {
    static let range = 0...9_999_999

    static func parse(_ text: String) throws -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.utf8.allSatisfy({ (48...57).contains($0) }),
              let value = Int(trimmed), range.contains(value) else { throw ServiceEventError.invalidMileage }
        return value
    }

    static func valid(arrival: Int?, departure: Int?) -> Bool {
        (arrival.map { range.contains($0) } ?? true)
            && (departure.map { range.contains($0) } ?? true)
            && (departure.map { $0 >= (arrival ?? 0) } ?? true)
    }
}

struct ServiceDraft: Sendable, Equatable {
    let plate: String
    let kind: ServiceKind
    let place: String
    let note: String

    let arrivalKm: Int?

    func matches(_ event: ServiceEvent) -> Bool {
        plate == event.plate && kind == event.kind && place == event.place && note == event.note
            && arrivalKm == event.arrivalKm
    }

    init?(plate: String, kind: ServiceKind, place: String, note: String, arrivalKm: Int? = nil) {
        let plate = plate.filter { !$0.isWhitespace && $0 != "-" }
        let place = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (7...8).contains(plate.utf8.count),
              plate.utf8.allSatisfy({ (48...57).contains($0) }),
              !place.isEmpty, place.utf16.count <= 120, note.utf16.count <= 500,
              ServiceMileage.valid(arrival: arrivalKm, departure: nil) else { return nil }
        self.plate = plate
        self.kind = kind
        self.place = place
        self.note = note
        self.arrivalKm = arrivalKm
    }
}

@MainActor
protocol ServiceEventsRepository {
    func serviceEvents() async throws -> [ServiceEvent]
    func serviceEvent(id: String) async throws -> ServiceEvent
    func recordArrival(_ draft: ServiceDraft, id: String) async throws
    func uploadServicePhoto(_ jpeg: Data, side: ServicePhotoSide, eventID: String) async throws
    func servicePhotoSides(eventID: String) async throws -> [ServicePhotoSide]
    func downloadServicePhoto(_ side: ServicePhotoSide, eventID: String) async throws -> Data
    func updateServiceEvent(_ event: ServiceEvent, to stage: ServiceStage, departureKm: Int?) async throws
    func editServiceEvent(_ event: ServiceEvent, details: ServiceDraft, departureKm: Int?) async throws
}

enum ServiceEventError: LocalizedError {
    case invalidRecord, changed, invalidPhoto, photoStorageUnavailable, invalidMileage
    var errorDescription: String? {
        switch self {
        case .invalidMileage: "יש להזין מד אוץ תקין. ק״מ ביציאה לא יכול להיות נמוך מהק״מ בהגעה."
        case .invalidRecord: "לא ניתן לקרוא את אירוע השירות."
        case .invalidPhoto: "התמונה אינה תקינה או גדולה מ־8 MB."
        case .photoStorageUnavailable: "שמירת תמונות לא זמינה בחיבור הזה."
        case .changed: "מצב האירוע השתנה מאז שנפתח. רענן לפני ניסיון נוסף."
        }
    }
}
