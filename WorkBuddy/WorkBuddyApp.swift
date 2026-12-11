import SwiftUI

@main
struct WorkBuddyApp: App {

    @State private var model = BrowserModel()

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .onOpenURL { url in
                    model.handleDeepLink(url)
                }
        }
    }
}
