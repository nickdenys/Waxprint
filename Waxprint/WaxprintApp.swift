import SwiftUI

@main
struct WaxprintApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let board = UserDefaults.standard.string(forKey: "demo") {
                DemoRoot(board: board).environment(model)
            } else {
                ContentView().environment(model).tint(.accentText)
            }
            #else
            ContentView().environment(model).tint(.accentText)
            #endif
        }
    }
}
