import AppKit
import GRDB

/// The way that macOS fits a wallpaper image to a display.
public enum WallpaperScaling: String, Codable, CaseIterable, Sendable, DatabaseValueConvertible {
    /// Scales the image to cover the display and crops the edges.
    case fill
    /// Scales the image to fit inside the display and shows bars at the edges.
    case fit
    /// Scales the width and the height separately to match the display.
    case stretch
    /// Shows the image at its own size in the center of the display.
    case center

    /// The name that the user interface shows.
    public var title: String {
        switch self {
        case .fill: "Fill Screen"
        case .fit: "Fit to Screen"
        case .stretch: "Stretch to Fill Screen"
        case .center: "Center"
        }
    }

    /// The options for `NSWorkspace.setDesktopImageURL(_:for:options:)`.
    @MainActor
    public var desktopImageOptions: [NSWorkspace.DesktopImageOptionKey: Any] {
        switch self {
        case .fill:
            [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                .allowClipping: true,
            ]
        case .fit:
            [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                .allowClipping: false,
                .fillColor: NSColor.black,
            ]
        case .stretch:
            [
                .imageScaling: NSImageScaling.scaleAxesIndependently.rawValue,
                .allowClipping: true,
            ]
        case .center:
            [
                .imageScaling: NSImageScaling.scaleNone.rawValue,
                .allowClipping: false,
                .fillColor: NSColor.black,
            ]
        }
    }
}
