import SwiftUI

@main
struct AndroidOffloadManagerApp: App {
    @StateObject private var root = RootState()

    var body: some Scene {
        WindowGroup("Android Offload Manager") {
            ContentView()
                .environmentObject(root)
        }
        .windowResizability(.contentMinSize)
    }
}
