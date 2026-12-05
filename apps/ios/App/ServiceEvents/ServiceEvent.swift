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

struct ServiceEvent: Identifiable {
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
}

struct ServiceDraft: Sendable {
    let plate: String
    let kind: ServiceKind
    let place: String
    let note: String

    init?(plate: String, kind: ServiceKind, place: String, note: String) {
        let plate = plate.filter { !$0.isWhitespace && $0 != "-" }
        let place = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (7...8).contains(plate.utf8.count),
              plate.utf8.allSatisfy({ (48...57).contains($0) }),
              !place.isEmpty, place.utf16.count <= 120, note.utf16.count <= 500 else { return nil }
        self.plate = plate
        self.kind = kind
        self.place = place
        self.note = note
    }
}

@MainActor
protocol ServiceEventsRepository {
    func serviceEvents() async throws -> [ServiceEvent]
    func recordArrival(_ draft: ServiceDraft) async throws
    func updateServiceEvent(_ event: ServiceEvent, to stage: ServiceStage) async throws
}

enum ServiceEventError: LocalizedError {
    case invalidRecord, changed
    var errorDescription: String? {
        switch self {
        case .invalidRecord: "לא ניתן לקרוא את אירוע השירות."
        case .changed: "מצב האירוע השתנה מאז שנפתח. רענן לפני ניסיון נוסף."
        }
    }
}
