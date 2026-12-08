import AppKit
import Core
import Imaging
import Observation
import UniformTypeIdentifiers
import UserNotifications

/// Posts a notification when shuffle changes the wallpaper without a user action.
@MainActor
@Observable
final class ChangeNotifier: NSObject {
    /// If `true`, automatic changes post a notification. Turning it on asks macOS for permission.
    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "notifications.automaticChanges")
            if isEnabled { requestPermission() }
        }
    }
    /// `true` if the user did not allow notifications in System Settings.
    private(set) var isDenied = false

    @ObservationIgnored private let thumbnails: ThumbnailCache

    init(thumbnails: ThumbnailCache) {
        self.thumbnails = thumbnails
        isEnabled = UserDefaults.standard.bool(forKey: "notifications.automaticChanges")
        super.init()
        UNUserNotificationCenter.current().delegate = self
        Task { await refreshPermission() }
    }

    /// Reads the permission again, for example after the user comes back from System Settings.
    func refreshPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        isDenied = settings.authorizationStatus == .denied
    }

    /// Opens the notification settings of Backcloth in System Settings.
    func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Posts a notification for a wallpaper that shuffle set, if notifications are on.
    ///
    /// - Parameters:
    ///   - wallpaper: The new wallpaper. With a different wallpaper on each display, the first one.
    ///   - setName: The name of the set that shuffle picked from.
    func notifyAutomaticChange(to wallpaper: Wallpaper, from setName: String) {
        guard isEnabled else { return }
        Task {
            let content = UNMutableNotificationContent()
            content.title = "New Wallpaper"
            content.body = "\(wallpaper.displayName), from \(setName)"
            if let attachment = await thumbnailAttachment(for: wallpaper) {
                content.attachments = [attachment]
            }
            // One identifier, so a new notification replaces the last one.
            let request = UNNotificationRequest(identifier: "automaticChange", content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    private func requestPermission() {
        Task {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) ?? false
            await refreshPermission()
            if !granted { isEnabled = false }
        }
    }

    /// Writes the thumbnail to a new temporary file. macOS moves an attachment
    /// file into its own store, so it must not be a file of the thumbnail cache.
    private func thumbnailAttachment(for wallpaper: Wallpaper) async -> UNNotificationAttachment? {
        guard let image = await thumbnails.thumbnail(for: wallpaper.fileURL, key: wallpaper.fileHash, maxPixelSize: 512),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
        else { return nil }
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).jpg")
        guard (try? data.write(to: url)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: "thumbnail", url: url, options: [
            UNNotificationAttachmentOptionsTypeHintKey: UTType.jpeg.identifier,
        ])
    }
}

extension ChangeNotifier: UNUserNotificationCenterDelegate {
    /// Shows the notification also while Backcloth is the active app.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner]
    }
}
