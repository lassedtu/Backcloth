import AppKit
import Core
import Observation
import Scheduling

/// Changes the wallpaper at an interval and on request, with the shuffle rules.
@MainActor
@Observable
final class ShuffleController {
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

    /// The wallpapers that shuffle picks from, unless `matchesAppearance` is on.
    var source: WallpaperSet { didSet { defaults.set(source.storageValue, forKey: Key.source) } }
    /// If `true`, shuffle picks from `lightSource` or `darkSource`, and changes
    /// the wallpaper when macOS switches between Light and Dark Mode.
    var matchesAppearance: Bool { didSet { defaults.set(matchesAppearance, forKey: Key.matchesAppearance) } }
    var lightSource: WallpaperSet { didSet { defaults.set(lightSource.storageValue, forKey: Key.lightSource) } }
    var darkSource: WallpaperSet { didSet { defaults.set(darkSource.storageValue, forKey: Key.darkSource) } }
    /// `true` while macOS uses Dark Mode.
    private(set) var isDarkMode = false

    /// The set that shuffle uses now, with the appearance taken into account.
    var activeSource: WallpaperSet {
        guard matchesAppearance else { return source }
        return isDarkMode ? darkSource : lightSource
    }
    var interval: Interval {
        didSet {
            // The first automatic change comes one full interval after shuffle turns on.
            if oldValue == .off, interval != .off { lastChange = .now }
            defaults.set(interval.rawValue, forKey: Key.interval)
        }
    }
    /// If `true`, each display gets its own wallpaper.
    var differentOnEachDisplay: Bool { didSet { defaults.set(differentOnEachDisplay, forKey: Key.differentOnEachDisplay) } }
    /// The set of each display that does not use `activeSource`, by display UUID.
    /// Used only when `differentOnEachDisplay` is on.
    var displaySources: [String: WallpaperSet] {
        didSet { defaults.set(displaySources.mapValues(\.storageValue), forKey: Key.displaySources) }
    }
    var repeatWindow: RepeatWindow { didSet { defaults.set(repeatWindow.rawValue, forKey: Key.repeatWindow) } }
    /// If `true`, a favorite has three times the chance of another wallpaper.
    var prefersFavorites: Bool { didSet { defaults.set(prefersFavorites, forKey: Key.prefersFavorites) } }
    var isPaused: Bool { didSet { defaults.set(isPaused, forKey: Key.isPaused) } }
    /// If `true`, automatic changes wait while the Mac runs on battery or in Low Power Mode.
    var pausesToSavePower: Bool {
        didSet {
            defaults.set(pausesToSavePower, forKey: Key.pausesToSavePower)
            updatePowerPause()
        }
    }
    /// `true` while `pausesToSavePower` holds back automatic changes.
    private(set) var isPausedToSavePower = false

    /// The time of the last change, manual or automatic.
    private(set) var lastChange: Date? { didSet { defaults.set(lastChange, forKey: Key.lastChange) } }

    /// The `UserDefaults` keys. Each setting is saved only when it changes,
    /// so a value that is not saved always means the default.
    private enum Key {
        static let source = "shuffle.source"
        static let matchesAppearance = "shuffle.matchesAppearance"
        static let lightSource = "shuffle.lightSource"
        static let darkSource = "shuffle.darkSource"
        static let interval = "shuffle.interval"
        static let differentOnEachDisplay = "shuffle.differentOnEachDisplay"
        static let displaySources = "shuffle.displaySources"
        static let repeatWindow = "shuffle.repeatWindow"
        static let prefersFavorites = "shuffle.prefersFavorites"
        static let isPaused = "shuffle.isPaused"
        static let pausesToSavePower = "shuffle.pausesToSavePower"
        static let lastChange = "shuffle.lastChange"
        static let didResetInterval = "shuffle.didResetInterval"
    }
    /// A message that explains why the last shuffle did nothing, or `nil`.
    private(set) var problem: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var wakeObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var appearanceObservation: NSKeyValueObservation?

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
        func set(_ key: String) -> WallpaperSet {
            defaults.string(forKey: key).flatMap(WallpaperSet.init(storageValue:)) ?? .library
        }
        source = set(Key.source)
        matchesAppearance = defaults.bool(forKey: Key.matchesAppearance)
        lightSource = set(Key.lightSource)
        darkSource = set(Key.darkSource)
        interval = Interval(rawValue: integer(Key.interval, default: Interval.off.rawValue)) ?? .off
        differentOnEachDisplay = defaults.bool(forKey: Key.differentOnEachDisplay)
        displaySources = (defaults.dictionary(forKey: Key.displaySources) as? [String: String] ?? [:])
            .compactMapValues(WallpaperSet.init(storageValue:))
        repeatWindow = RepeatWindow(rawValue: integer(Key.repeatWindow, default: RepeatWindow.day.rawValue)) ?? .day
        isPaused = defaults.bool(forKey: Key.isPaused)
        prefersFavorites = defaults.bool(forKey: Key.prefersFavorites)
        pausesToSavePower = defaults.bool(forKey: Key.pausesToSavePower)
        lastChange = defaults.object(forKey: Key.lastChange) as? Date
    }

    /// The time of the next automatic change, or `nil` if shuffle is off or paused.
    var nextChange: Date? {
        guard !isPaused, !isPausedToSavePower else { return nil }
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
        isDarkMode = Self.appIsDark()
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.appearanceDidChange() }
        }
    }

    private static func appIsDark() -> Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    /// Changes the wallpaper when the appearance changes and `matchesAppearance` is on.
    /// This works also when the interval is off, but not while shuffle is paused.
    private func appearanceDidChange() {
        let isDark = Self.appIsDark()
        guard isDark != isDarkMode else { return }
        isDarkMode = isDark
        guard matchesAppearance, !isPaused else { return }
        shuffle(from: activeSource, reason: .shuffle, announce: false)
    }

    /// Records a change, so the next automatic change is one interval later.
    func noteChange() {
        lastChange = .now
    }

    /// Changes the wallpaper now, with a toast that offers Undo.
    ///
    /// - Parameter source: The wallpapers to pick from. `nil` uses `activeSource`.
    ///   Another value applies to this change only and is not saved.
    func shuffleNow(from source: WallpaperSet? = nil) {
        shuffle(from: source ?? activeSource, reason: .shuffle, announce: true)
    }

    private func updatePowerPause() {
        isPausedToSavePower = pausesToSavePower && PowerState.savesPower
    }

    /// Runs every 30 seconds and after wake. A change that is due while the
    /// Mac saves power happens on the first check after it stops.
    private func tick() {
        updatePowerPause()
        guard !isPaused, !isPausedToSavePower, schedule.isDue(at: .now) else { return }
        shuffle(from: activeSource, reason: .shuffle, announce: false)
    }

    private func shuffle(from source: WallpaperSet, reason: HistoryEntry.Reason, announce: Bool) {
        guard let model, let store = model.store else { return }
        var source = source
        if !store.contains(source) {
            // The collection was deleted. Fall back to the full library in each setting that used it.
            if self.source == source { self.source = .library }
            if lightSource == source { lightSource = .library }
            if darkSource == source { darkSource = .library }
            source = .library
        }
        let displayIDs = model.displays.displays.map(\.id)
        guard !displayIDs.isEmpty else { return }
        // A collection of a display that was deleted no longer applies.
        displaySources = displaySources.filter { store.contains($0.value) }

        var generator = SystemRandomNumberGenerator()
        let engine = ShuffleEngine(avoidRepeatsFor: TimeInterval(repeatWindow.rawValue),
                                   favoriteWeight: prefersFavorites ? 3 : 1)
        let assignments: [(wallpaper: Wallpaper, displayID: String)]
        if differentOnEachDisplay {
            let requests = displayIDs.map { id in
                DisplayRequest(displayID: id, source: store.wallpapers(in: displaySources[id] ?? source))
            }
            let current = Dictionary(
                store.assignments.compactMap { a in a.wallpaperID.map { (a.displayID, $0) } },
                uniquingKeysWith: { first, _ in first }
            )
            assignments = engine.pick(for: requests, unavailable: store.missingIDs, current: current, using: &generator)
                .map { (wallpaper: $0.wallpaper, displayID: $0.displayID) }
        } else {
            let pick = engine.pick(
                count: 1,
                from: store.wallpapers(in: source),
                unavailable: store.missingIDs,
                current: store.currentIDs(on: displayIDs),
                using: &generator
            ).first
            assignments = pick.map { wallpaper in displayIDs.map { (wallpaper: wallpaper, displayID: $0) } } ?? []
        }
        guard let first = assignments.first?.wallpaper else {
            let message = "\(store.title(of: source)) has no other wallpapers to shuffle."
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
        let changed = model.apply(assignments, reason: reason, announce: announce)
        lastChange = .now
        // A change without a user action gets a notification, if the user wants one.
        if changed, !announce {
            model.notifier.notifyAutomaticChange(to: first, from: store.title(of: source))
        }
    }
}
