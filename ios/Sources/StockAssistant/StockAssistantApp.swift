import SwiftUI

@main
struct StockAssistantApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
#if os(macOS)
        WindowGroup { RootView().environmentObject(model) }
            .defaultSize(width: 393, height: 852)
            .windowResizability(.contentSize)
#else
        WindowGroup { RootView().environmentObject(model) }
#endif
    }
}
