import SwiftUI

@main
struct QuickLabelApp: App {
    @State private var bluetooth = BluetoothPrinter()

    init() {
        AppSettingsMigration.migrate()
    }

    var body: some Scene {
        WindowGroup("Quick Label") {
            ContentView()
                .environment(bluetooth)
                .frame(minWidth: 850, minHeight: 660)
        }
        .windowResizability(.contentSize)
    }
}
