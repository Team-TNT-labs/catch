import SwiftUI

@main
struct CatchApp: App {
    init() { Analytics.start() }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
