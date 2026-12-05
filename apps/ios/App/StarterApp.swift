import SwiftUI
import StarterCore

@main
struct StarterApp: App {
    var body: some Scene {
        WindowGroup { RootView(repository: DemoCatalogRepository()) }
    }
}

struct RootView: View {
    let repository: any CatalogRepository
    @AppStorage("appearance") private var appearance = "system"
    var body: some View {
        TabView {
            NavigationStack { CatalogView(repository: repository) }
                .tabItem { Label("Catalog", systemImage: "square.grid.2x2") }
            NavigationStack {
                Form {
                    Picker("Appearance", selection: $appearance) {
                        Text("System").tag("system")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }
                    Text("Demo mode — no account or backend required.")
                }.navigationTitle("Settings")
            }.tabItem { Label("Settings", systemImage: "gearshape") }
        }.preferredColorScheme(appearance == "system" ? nil : appearance == "dark" ? .dark : .light)
    }
}
