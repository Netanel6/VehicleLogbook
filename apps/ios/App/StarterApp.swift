import SwiftUI

@main
@MainActor
struct VehicleLogbookApp: App {
    @State private var model: ShiftDriverModel
    private let serviceRepository: (any ServiceEventsRepository)?

    init() {
        let repository = try? FirebaseShiftDriver.connect()
        _model = State(initialValue: ShiftDriverModel(repository: repository))
        serviceRepository = repository
    }

    var body: some Scene {
        WindowGroup { ShiftDriverView(model: model, serviceRepository: serviceRepository) }
    }
}
