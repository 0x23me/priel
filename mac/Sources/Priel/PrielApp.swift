import JuistKit
import SwiftUI

@main
struct PrielApp: App {
    @State private var monitor: Monitor
    @State private var updater: Updater

    init() {
        let monitor = Monitor()
        _monitor = State(initialValue: monitor)
        _updater = State(initialValue: Updater(monitor: monitor))
    }

    var body: some Scene {
        MenuBarExtra {
            JuistWindow(monitor: monitor, updater: updater)
                .onAppear { monitor.open = true }
                .onDisappear { monitor.open = false }
        } label: {
            Image(systemName: monitor.phase.symbol)
                .accessibilityLabel("juist, \(monitor.phase.label)")
                #if DEBUG
                .onAppear { Shot.take(monitor) }
                #endif
        }
        .menuBarExtraStyle(.window)
    }
}
