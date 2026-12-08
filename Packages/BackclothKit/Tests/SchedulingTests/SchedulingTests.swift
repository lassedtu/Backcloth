import Core
import Foundation
import Testing
@testable import Scheduling

/// A random generator with a fixed sequence, so tests are repeatable.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

func wallpaper(_ id: Int64, usedDaysAgo days: Double? = nil, excluded: Bool = false, now: Date) -> Wallpaper {
    Wallpaper(
        id: id, filePath: "/\(id).jpg", fileHash: "\(id)", width: 1, height: 1, fileSize: 1, format: "jpeg",
        isExcluded: excluded, lastUsedAt: days.map { now.addingTimeInterval(-$0 * 86_400) }
    )
}

struct ShuffleEngineTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 86_400

    @Test func skipsExcludedUnavailableAndCurrent() {
        let source = [
            wallpaper(1, excluded: true, now: now),
            wallpaper(2, now: now),
            wallpaper(3, now: now),
            wallpaper(4, now: now),
        ]
        var generator = SeededGenerator(state: 1)
        let engine = ShuffleEngine(avoidRepeatsFor: 0)

        for seed in 0..<50 {
            generator.state = UInt64(seed)
            let pick = engine.pick(count: 1, from: source, unavailable: [3], current: [2], now: now, using: &generator)
            #expect(pick.map(\.id) == [4])
        }
    }

    @Test func avoidsWallpapersInsideTheRepeatWindow() {
        let source = [
            wallpaper(1, usedDaysAgo: 0.5, now: now),
            wallpaper(2, usedDaysAgo: 3, now: now),
            wallpaper(3, now: now),
        ]
        let engine = ShuffleEngine(avoidRepeatsFor: day)
        var seen: Set<Int64> = []
        for seed in 0..<100 {
            var generator = SeededGenerator(state: UInt64(seed))
            seen.formUnion(engine.pick(count: 1, from: source, now: now, using: &generator).compactMap(\.id))
        }
        #expect(seen == [2, 3])
    }

    @Test func picksTheOldestWhenAllAreRecent() {
        let source = [
            wallpaper(1, usedDaysAgo: 0.1, now: now),
            wallpaper(2, usedDaysAgo: 0.5, now: now),
            wallpaper(3, usedDaysAgo: 0.3, now: now),
        ]
        var generator = SeededGenerator(state: 7)

        let pick = ShuffleEngine(avoidRepeatsFor: 7 * day).pick(count: 1, from: source, now: now, using: &generator)

        #expect(pick.map(\.id) == [2])
    }

    @Test func givesEachDisplayADifferentWallpaper() {
        let source = (1...5).map { wallpaper($0, now: now) }
        var generator = SeededGenerator(state: 3)

        let picks = ShuffleEngine(avoidRepeatsFor: 0).pick(count: 3, from: source, now: now, using: &generator)

        #expect(picks.count == 3)
        #expect(Set(picks.compactMap(\.id)).count == 3)
    }

    @Test func reusesWallpapersWhenTheSourceIsSmall() {
        let source = [wallpaper(1, now: now), wallpaper(2, now: now)]
        var generator = SeededGenerator(state: 3)

        let picks = ShuffleEngine(avoidRepeatsFor: 0).pick(count: 3, from: source, now: now, using: &generator)

        #expect(picks.count == 3)
        #expect(Set(picks.compactMap(\.id)) == [1, 2])
    }

    @Test func doesNothingWhenOnlyTheCurrentWallpaperIsLeft() {
        let source = [wallpaper(1, now: now), wallpaper(2, excluded: true, now: now)]
        var generator = SeededGenerator(state: 3)

        #expect(ShuffleEngine(avoidRepeatsFor: 0).pick(count: 1, from: source, current: [1], now: now, using: &generator).isEmpty)
        #expect(ShuffleEngine(avoidRepeatsFor: 0).pick(count: 1, from: [], now: now, using: &generator).isEmpty)
    }
}

struct FavoriteWeightTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func favoriteShare(weight: Int) -> Double {
        var favorite = wallpaper(1, now: now)
        favorite.isFavorite = true
        let source = [favorite] + (2...4).map { wallpaper($0, now: now) }
        let engine = ShuffleEngine(avoidRepeatsFor: 0, favoriteWeight: weight)
        var generator = SeededGenerator(state: 42)
        let runs = 4000
        let hits = (0..<runs).count { _ in
            engine.pick(count: 1, from: source, now: now, using: &generator).first?.id == 1
        }
        return Double(hits) / Double(runs)
    }

    @Test func weightOneTreatsAllTheSame() {
        // One of four wallpapers: a share of about 0.25.
        #expect(abs(favoriteShare(weight: 1) - 0.25) < 0.04)
    }

    @Test func weightThreeTriplesTheChance() {
        // Three tickets of six: a share of about 0.5.
        #expect(abs(favoriteShare(weight: 3) - 0.5) < 0.04)
    }

    @Test func weightDoesNotOverrideTheRepeatWindow() {
        var favorite = wallpaper(1, now: now)
        favorite.isFavorite = true
        favorite.lastUsedAt = now.addingTimeInterval(-60)
        let engine = ShuffleEngine(avoidRepeatsFor: 3600, favoriteWeight: 10)
        for seed in 0..<30 {
            var generator = SeededGenerator(state: UInt64(seed))
            let pick = engine.pick(count: 1, from: [favorite, wallpaper(2, now: now)], now: now, using: &generator)
            #expect(pick.first?.id == 2)
        }
    }
}

struct PerDisplayPickTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let engine = ShuffleEngine(avoidRepeatsFor: 0)

    @Test func eachDisplayPicksFromItsOwnSource() {
        let work = (1...3).map { wallpaper($0, now: now) }
        let night = (10...12).map { wallpaper($0, now: now) }
        for seed in 0..<30 {
            var generator = SeededGenerator(state: UInt64(seed))
            let picks = engine.pick(
                for: [DisplayRequest(displayID: "A", source: work), DisplayRequest(displayID: "B", source: night)],
                using: &generator
            )
            #expect(picks.map(\.displayID) == ["A", "B"])
            #expect((1...3).contains(picks[0].wallpaper.id!))
            #expect((10...12).contains(picks[1].wallpaper.id!))
        }
    }

    @Test func aSharedSourceGivesDifferentWallpapers() {
        let source = (1...3).map { wallpaper($0, now: now) }
        for seed in 0..<30 {
            var generator = SeededGenerator(state: UInt64(seed))
            let picks = engine.pick(
                for: [DisplayRequest(displayID: "A", source: source), DisplayRequest(displayID: "B", source: source)],
                current: ["A": 1],
                using: &generator
            )
            #expect(picks.count == 2)
            #expect(picks[0].wallpaper.id != 1)
            #expect(picks[0].wallpaper.id != picks[1].wallpaper.id)
        }
    }

    @Test func aSmallSourceAllowsADuplicate() {
        let source = [wallpaper(1, now: now), wallpaper(2, now: now)]
        var generator = SeededGenerator(state: 5)

        let picks = engine.pick(
            for: [DisplayRequest(displayID: "A", source: source), DisplayRequest(displayID: "B", source: source)],
            current: ["A": 1, "B": 1],
            using: &generator
        )

        #expect(picks.map(\.wallpaper.id) == [2, 2])
    }

    @Test func aDisplayWithoutCandidatesKeepsItsWallpaper() {
        let only = [wallpaper(7, now: now)]
        let other = (1...2).map { wallpaper($0, now: now) }
        var generator = SeededGenerator(state: 9)

        let picks = engine.pick(
            for: [DisplayRequest(displayID: "A", source: only), DisplayRequest(displayID: "B", source: other)],
            current: ["A": 7],
            using: &generator
        )

        #expect(picks.map(\.displayID) == ["B"])
    }
}

struct ShuffleScheduleTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func isDueAfterOneInterval() {
        let schedule = ShuffleSchedule(interval: 3600, lastChange: start)

        #expect(schedule.nextChange(after: start) == start.addingTimeInterval(3600))
        #expect(!schedule.isDue(at: start.addingTimeInterval(3599)))
        #expect(schedule.isDue(at: start.addingTimeInterval(3600)))
    }

    @Test func aLongSleepGivesOneChangeThenAFullInterval() {
        var schedule = ShuffleSchedule(interval: 3600, lastChange: start)
        let wake = start.addingTimeInterval(5 * 3600 + 120)

        #expect(schedule.isDue(at: wake))
        schedule.lastChange = wake
        #expect(!schedule.isDue(at: wake.addingTimeInterval(30)))
        #expect(schedule.nextChange(after: wake) == wake.addingTimeInterval(3600))
    }

    @Test func offIsNeverDue() {
        let schedule = ShuffleSchedule(interval: nil, lastChange: start)

        #expect(schedule.nextChange(after: start) == nil)
        #expect(!schedule.isDue(at: start.addingTimeInterval(1_000_000)))
    }

    @Test func noChangeYetIsNotDue() {
        let schedule = ShuffleSchedule(interval: 60, lastChange: nil)

        #expect(!schedule.isDue(at: start))
        #expect(schedule.nextChange(after: start) == start.addingTimeInterval(60))
    }
}
