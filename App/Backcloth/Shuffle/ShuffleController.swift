import AppKit
import Core
import Observation
import Scheduling

/// Changes the wallpaper at an interval and on request, with the shuffle rules.
@MainActor
@Observable
final class ShuffleController {
    /// The wallpapers that shuffle picks from.
    enum Source: Hashable {
        case library
        case favorites
        case collection(Int64)

        /// The source as text for `UserDefaults`.
        var storageValue: String {
            switch self {
            case .library: "library"
            case .favorites: "favorites"
            case .collection(let id): "collection:\(id)"
            }
        }

        /// Reads a source from the text of `storageValue`.
        init?(storageValue: String) {
            switch storageValue {
            case "library": self = .library
            case "favorites": self = .favorites
            default:
                guard storageValue.hasPrefix("collection:"),
                      let id = Int64(storageValue.dropFirst("collection:".count))
                else { return nil }
                self = .collection(id)
            }
        }
    }

    /// The time between automatic changes.
    enum Interval: Int, CaseIterable, Identifiable {
        case off = 0
        case minutes15 = 900
        case minutes30 = 1800
        case hour1 = 3600
        case hours3 = 10_800
        case hours6 = 21_600
        case hours12 = 43_200
        case hours24 = 86_400

        var id: Self { self }

        var title: String {
            switch self {
            case .off: "Off"
            case .minutes15: "Every 15 Minutes"
            case .minutes30: "Every 30 Minutes"
            case .hour1: "Every Hour"
            case .hours3: "Every 3 Hours"
            case .hours6: "Every 6 Hours"
            case .hours12: "Every 12 Hours"
            case .hours24: "Every Day"
            }
        }
    }

    /// The time in which a used wallpaper does not come back.
    enum RepeatWindow: Int, CaseIterable, Identifiable {
        case off = 0
        case day = 86_400
        case week = 604_800
        case month = 2_592_000

        var id: Self { self }

        var title: String {
            switch self {
            case .off: "Allow Repeats"
            case .day: "For 1 Day"
            case .week: "For 1 Week"
            case .month: "For 1 Month"
            }
        }
    }

    var source: Source { didSet { defaults.set(source.storageValue, forKey: Key.source) } }
    var interval: Interval {
        didSet {
            // The first automatic change comes one full interval after shuffle turns on.
            if oldValue == .off, interval != .off { lastChange = .now }
            defaults.set(interval.rawValue, forKey: Key.interval)
        }
    }
    /// If `true`, each display gets its own wallpaper.
    var differentOnEachDisplay: Bool { didSet { defaults.set(differentOnEachDisplay, forKey: Key.differentOnEachDisplay) } }
    var repeatWindow: RepeatWindow { didSet { defaults.set(repeatWindow.rawValue, forKey: Key.repeatWindow) } }
    var isPaused: Bool { didSet { defaults.set(isPaused, forKey: Key.isPaused) } }

    /// The time of the last change, manual or automatic.
    private(set) var lastChange: Date? { didSet { defaults.set(lastChange, forKey: Key.lastChange) } }

    /// The `UserDefaults` keys. Each setting is saved only when it changes,
    /// so a value that is not saved always means the default.
    private enum Key {
        static let source = "shuffle.source"
        static let interval = "shuffle.interval"
        static let differentOnEachDisplay = "shuffle.differentOnEachDisplay"
        static let repeatWindow = "shuffle.repeatWindow"
        static let isPaused = "shuffle.isPaused"
        static let lastChange = "shuffle.lastChange"
        static let didResetInterval = "shuffle.didResetInterval"
    }
    /// A message that explains why the last shuffle did nothing, or `nil`.
    private(set) var problem: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var wakeObserver: (any NSObjectProtocol)?

    /// Reads the saved settings. Call `start(model:)` to begin.
    ///
    /// - Parameter defaults: The store of the settings. A test library gives
    ///   its own store, so a test instance does not change the real schedule.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // `integer(forKey:)` also reads launch arguments, which are text.
        func integer(_ key: String, default value: Int) -> Int {
            defaults.object(forKey: key) == nil ? value : defaults.integer(forKey: key)
        }
        // Version 0.1.0 saved all shuffle settings when one changed, so a saved
        // interval does not show that the user turned shuffle on. Remove it once.
        if !defaults.bool(forKey: Key.didResetInterval) {
            defaults.removeObject(forKey: Key.interval)
            defaults.set(true, forKey: Key.didResetInterval)
        }
        source = defaults.string(forKey: Key.source).flatMap(Source.init(storageValue:)) ?? .library
        interval = Interval(rawValue: integer(Key.interval, default: Interval.off.rawValue)) ?? .off
        differentOnEachDisplay = defaults.bool(forKey: Key.differentOnEachDisplay)
        repeatWindow = RepeatWindow(rawValue: integer(Key.repeatWindow, default: RepeatWindow.day.rawValue)) ?? .day
        isPaused = defaults.bool(forKey: Key.isPaused)
        lastChange = defaults.object(forKey: Key.lastChange) as? Date
    }

    /// The time of the next automatic change, or `nil` if shuffle is off or paused.
    var nextChange: Date? {
        guard !isPaused else { return nil }
        return schedule.nextChange(after: .now)
    }

    private var schedule: ShuffleSchedule {
        ShuffleSchedule(interval: interval == .off ? nil : TimeInterval(interval.rawValue), lastChange: lastChange)
    }

    /// Starts the timer loop and the wake observer.
    ///
    /// The loop compares the wall clock every 30 seconds, so a change that was
    /// due during sleep happens once, soon after wake.
    func start(model: AppModel) {
        self.model = model
        if interval != .off, lastChange == nil { lastChange = .now }
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    /// Records a change, so the next automatic change is one interval later.
    func noteChange() {
        lastChange = .now
    }

    /// Changes the wallpaper now, with a toast that offers Undo.
    ///
    /// - Parameter source: The wallpapers to pick from. `nil` uses `source`.
    ///   Another value applies to this change only and is not saved.
    func shuffleNow(from source: Source? = nil) {
        shuffle(from: source ?? self.source, reason: .shuffle, announce: true)
    }

    /// The name of the source for the user interface.
    func title(of source: Source) -> String {
        switch source {
        case .library: "All Wallpapers"
        case .favorites: "Favorites"
        case .collection(let id): model?.store?.collections.first { $0.id == id }?.name ?? "Collection"
        }
    }

    private func tick() {
        guard !isPaused, schedule.isDue(at: .now) else { return }
        shuffle(from: source, reason: .shuffle, announce: false)
    }

    private func shuffle(from source: Source, reason: HistoryEntry.Reason, announce: Bool) {
        guard let model, let store = model.store else { return }
        var source = source
        if case .collection(let id) = source, !store.collections.contains(where: { $0.id == id }) {
            // The collection was deleted. Fall back to the full library and save that.
            if source == self.source { self.source = .library }
            source = .library
        }
        let candidates: [Wallpaper] = switch source {
        case .library: store.wallpapers
        case .favorites: store.wallpapers.filter(\.isFavorite)
        case .collection(let id): store.wallpapers(inCollection: id)
        }
        let displayIDs = model.displays.displays.map(\.id)
        guard !displayIDs.isEmpty else { return }

        var generator = SystemRandomNumberGenerator()
        let engine = ShuffleEngine(avoidRepeatsFor: TimeInterval(repeatWindow.rawValue))
        let picks = engine.pick(
            count: differentOnEachDisplay ? displayIDs.count : 1,
            from: candidates,
            unavailable: store.missingIDs,
            current: store.currentIDs(on: displayIDs),
            using: &generator
        )
        guard !picks.isEmpty else {
            let message = "\(title(of: source)) has no other wallpapers to shuffle."
            if announce {
                model.toast = Toast(message: message, systemImage: "exclamationmark.triangle")
            } else {
                problem = message
                // Count the attempt, so the loop does not try again every 30 seconds.
                lastChange = .now
            }
            return
        }
        problem = nil
        let assignments = differentOnEachDisplay
            ? Array(zip(picks, displayIDs)).map { (wallpaper: $0.0, displayID: $0.1) }
            : displayIDs.map { (wallpaper: picks[0], displayID: $0) }
        model.apply(assignments, reason: reason, announce: announce)
        lastChange = .now
    }
}
