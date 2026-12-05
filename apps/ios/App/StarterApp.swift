import SwiftUI

@main
@MainActor
struct VehicleLogbookApp: App {
    @State private var model = ShiftDriverModel(repository: try? FirebaseShiftDriver.connect())

    var body: some Scene {
        WindowGroup { ShiftDriverView(model: model) }
    }
}
