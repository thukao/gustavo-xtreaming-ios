import SwiftUI

@main
struct GustavoXtreamingApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var store = LocalStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .environmentObject(store)
                .task { await model.start() }
        }
    }
}
