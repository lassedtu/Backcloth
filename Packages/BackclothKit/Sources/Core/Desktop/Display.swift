import AppKit
import CoreGraphics
import Observation

/// A display that is connected to the Mac.
public struct Display: Identifiable, Hashable, Sendable {
    /// The UUID of the display. Unlike `CGDirectDisplayID`, it stays the same
    /// when the display disconnects and connects again.
    public let id: String
    /// The name that macOS shows for the display.
    public let name: String
    /// The width of the current display mode, in pixels.
    public let pixelWidth: Int
    /// The height of the current display mode, in pixels.
    public let pixelHeight: Int
    /// `true` for the display with the menu bar.
    public let isMain: Bool

    /// Makes a display value. The app gets real displays from `connected()`.
    public init(id: String, name: String, pixelWidth: Int, pixelHeight: Int, isMain: Bool) {
        self.id = id
        self.name = name
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.isMain = isMain
    }

    /// Returns the displays that are connected now. The display with the menu bar is first.
    @MainActor
    public static func connected() -> [Display] {
        NSScreen.screens.enumerated().compactMap { index, screen in
            guard let number = screen.displayNumber, let uuid = screen.displayUUID else { return nil }
            let mode = CGDisplayCopyDisplayMode(number)
            return Display(
                id: uuid,
                name: screen.localizedName,
                pixelWidth: mode?.pixelWidth ?? Int(screen.frame.width * screen.backingScaleFactor),
                pixelHeight: mode?.pixelHeight ?? Int(screen.frame.height * screen.backingScaleFactor),
                isMain: index == 0
            )
        }
    }
}

/// Keeps a current list of the connected displays.
@MainActor
@Observable
public final class DisplayMonitor {
    /// The connected displays. The display with the menu bar is first.
    public private(set) var displays: [Display]

    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    /// Reads the connected displays and starts to monitor changes.
    ///
    /// Make one monitor for the full life of the app. The monitor does not
    /// remove its notification observer.
    public init() {
        displays = Display.connected()
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.displays = Display.connected()
            }
        }
    }
}

extension NSScreen {
    /// The Core Graphics ID of the display. The ID can change when the display connects again.
    var displayNumber: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// The UUID of the display, as a string.
    var displayUUID: String? {
        guard let number = displayNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
