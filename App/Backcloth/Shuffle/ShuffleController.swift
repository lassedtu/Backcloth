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

    var source: Source { didSet { save() } }
    var interval: Interval {
        didSet {
            if interval != .off, lastChange == nil { lastChange = .now }
            save()
        }
    }
    /// If `true`, each display gets its own wallpaper.
    var differentOnEachDisplay: Bool { didSet { save() } }
    var repeatWindow: RepeatWindow { didSet { save() } }
    var isPaused: Bool { didSet { save() } }

    /// The time of the last change, manual or automatic.
    private(set) var lastChange: Date? { didSet { save() } }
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
        source = defaults.string(forKey: "shuffle.source").flatMap(Source.init(storageValue:)) ?? .library
        interval = Interval(rawValue: integer("shuffle.interval", default: Interval.hour1.rawValue)) ?? .hour1
        differentOnEachDisplay = defaults.bool(forKey: "shuffle.differentOnEachDisplay")
        repeatWindow = RepeatWindow(rawValue: integer("shuffle.repeatWindow", default: RepeatWindow.day.rawValue)) ?? .day
        isPaused = defaults.bool(forKey: "shuffle.isPaused")
        lastChange = defaults.object(forKey: "shuffle.lastChange") as? Date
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

    private func save() {
        defaults.set(source.storageValue, forKey: "shuffle.source")
        defaults.set(interval.rawValue, forKey: "shuffle.interval")
        defaults.set(differentOnEachDisplay, forKey: "shuffle.differentOnEachDisplay")
        defaults.set(repeatWindow.rawValue, forKey: "shuffle.repeatWindow")
        defaults.set(isPaused, forKey: "shuffle.isPaused")
        defaults.set(lastChange, forKey: "shuffle.lastChange")
    }
}
