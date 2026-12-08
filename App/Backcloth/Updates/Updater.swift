import AppKit
import Combine
import Observation
import Sparkle

/// Finds, downloads and installs new versions of Backcloth with Sparkle.
///
/// Sparkle reads the feed URL and the public signing key from Info.plist, and
/// stores the settings itself. A scheduled check that finds an update does not
/// open a window, because the app often runs in the menu bar only. The menu
/// bar panel shows the update instead, until the user opens it.
@MainActor
@Observable
final class Updater: NSObject {
    /// `false` while a check or an install runs.
    private(set) var canCheckForUpdates = false
    /// The version that a scheduled check found and the user did not see yet, or `nil`.
    private(set) var availableVersion: String?
    /// The time of the last check, or `nil` if there was no check.
    private(set) var lastCheck: Date?

    @ObservationIgnored private var controller: SPUStandardUpdaterController!
    @ObservationIgnored private var subscriptions: Set<AnyCancellable> = []

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .sink { [weak self] value in self?.canCheckForUpdates = value }
            .store(in: &subscriptions)
        updater.publisher(for: \.lastUpdateCheckDate)
            .receive(on: RunLoop.main)
            .sink { [weak self] value in self?.lastCheck = value }
            .store(in: &subscriptions)
    }

    /// If `true`, Sparkle checks for updates once a day.
    var automaticallyChecks: Bool {
        get {
            access(keyPath: \.automaticallyChecks)
            return controller.updater.automaticallyChecksForUpdates
        }
        set {
            withMutation(keyPath: \.automaticallyChecks) {
                controller.updater.automaticallyChecksForUpdates = newValue
            }
        }
    }

    /// If `true`, Sparkle downloads updates in the background and installs them when the app quits.
    var automaticallyInstalls: Bool {
        get {
            access(keyPath: \.automaticallyInstalls)
            return controller.updater.automaticallyDownloadsUpdates
        }
        set {
            withMutation(keyPath: \.automaticallyInstalls) {
                controller.updater.automaticallyDownloadsUpdates = newValue
            }
        }
    }

    /// The version of the running app, for example "0.2.0 (2)".
    var currentVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// Checks for updates now and always shows the result, also when the app is up to date.
    func checkForUpdates() {
        NSApp.activate()
        controller.checkForUpdates(nil)
    }
}

extension Updater: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        // Show the window only if it opens right after launch, where it does not interrupt.
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        let version = update.displayVersionString
        MainActor.assumeIsolated {
            if !handleShowingUpdate { availableVersion = version }
        }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated { availableVersion = nil }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { availableVersion = nil }
    }
}
