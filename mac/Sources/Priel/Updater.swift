import AppKit
import JuistKit
import Observation
import Sparkle

/// Updates of the app through Sparkle, which owns its windows, its schedule and the two choices.
/// Replacing the app does not touch juistd, which runs from the copy root owns, so the VPN stays
/// up. An install waits only while Priel runs something as root, which may read the app's own
/// files, and one nobody asked for also until Priel's window is closed.
@MainActor @Observable
final class Updater: NSObject {
    /// False in builds without a feed, anything but a release: no update items at all.
    private(set) var enabled = false
    private(set) var canCheck = false
    private(set) var checksAutomatically = false
    private(set) var installsAutomatically = false
    private(set) var lastCheck: Date?
    /// Why the last check failed; Sparkle tells nobody when a scheduled one does.
    private(set) var lastError: String?
    /// The version of an update that was found and is not installed yet.
    private(set) var found: String?

    private let monitor: Monitor
    /// The build's own feed. Sparkle by itself would first take an address from the app's saved
    /// settings, which any program of the user can write.
    private let feed: UpdateFeed?
    private var controller: SPUStandardUpdaterController?
    private var observers: [NSKeyValueObservation] = []
    private var waiting: Task<Void, Never>?

    init(monitor: Monitor, info: [String: Any] = Bundle.main.infoDictionary ?? [:]) {
        self.monitor = monitor
        feed = UpdateFeed(info: info)
        super.init()
        guard feed != nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        self.controller = controller
        enabled = true
        let updater = controller.updater
        observers = [
            updater.observe(\.canCheckForUpdates) { [weak self] _, _ in self?.read() },
            updater.observe(\.automaticallyChecksForUpdates) { [weak self] _, _ in self?.read() },
            updater.observe(\.automaticallyDownloadsUpdates) { [weak self] _, _ in self?.read() },
            updater.observe(\.lastUpdateCheckDate) { [weak self] _, _ in self?.read() },
        ]
        read()
        // Once the app runs: Sparkle may open its question about automatic checks.
        Task { controller.startUpdater() }
    }

    /// Sparkle's properties change on the main thread; what SwiftUI shows is read a turn later.
    private nonisolated func read() {
        Task { @MainActor in
            guard let updater = controller?.updater else { return }
            canCheck = updater.canCheckForUpdates
            checksAutomatically = updater.automaticallyChecksForUpdates
            installsAutomatically = updater.automaticallyDownloadsUpdates
            lastCheck = updater.lastUpdateCheckDate
        }
    }

    /// Looks for an update now, or brings the window of the one that was found to the front.
    func check() { controller?.checkForUpdates(nil) }

    func setChecksAutomatically(_ on: Bool) { controller?.updater.automaticallyChecksForUpdates = on }
    func setInstallsAutomatically(_ on: Bool) { controller?.updater.automaticallyDownloadsUpdates = on }

    private func busy(automatic: Bool) -> Bool {
        monitor.asking || monitor.switching != nil || automatic && monitor.open
    }

    /// Calls install once nothing is in its way.
    private func whenIdle(automatic: Bool, _ install: @escaping () -> Void) {
        waiting?.cancel()
        waiting = Task {
            while busy(automatic: automatic) {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            install()
        }
    }
}

// Sparkle calls its delegates on the main thread.
extension Updater: SPUUpdaterDelegate {
    func feedURLString(for updater: SPUUpdater) -> String? { feed?.url }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        found = item.displayVersionString
        lastError = nil
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        found = nil
        lastError = nil
    }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate item: SUAppcastItem, state: SPUUserUpdateState) {
        if choice == .skip { found = nil }
    }

    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem, untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        guard busy(automatic: false) else { return false }
        whenIdle(automatic: false, installHandler)
        return true
    }

    /// Downloaded without asking. Sparkle would install it when the app quits, which a menu bar
    /// app may never do.
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        whenIdle(automatic: true, immediateInstallHandler)
        return true
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        waiting?.cancel()
        let error = error as NSError
        // Being up to date, and a cancelled install, are no failures.
        let harmless = [SUError.noUpdateError, .installationCanceledError].map { Int($0.rawValue) }
        if error.domain == SUSparkleErrorDomain && harmless.contains(error.code) { return }
        lastError = error.localizedDescription
    }
}

extension Updater: @preconcurrency SPUStandardUserDriverDelegate {
    /// The window under the menu bar icon says that a scheduled check found something; Sparkle's
    /// own window would come out of nowhere for an app without a Dock icon.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool { false }
}
