import XCTest
@testable import NoFap

final class TrendAnalyticsTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nofap-trend-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    func testEmptyArchiveShowsSingleCurrentPointAndInsufficientDirection() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let now = start.addingTimeInterval(3 * 86_400)
        let store = TimerStore(directory: directory, now: start)

        let snapshot = store.trendSnapshot(at: now, range: .all)
        XCTAssertEqual(snapshot.roundPoints.count, 1)
        XCTAssertTrue(snapshot.roundPoints[0].isCurrent)
        XCTAssertEqual(snapshot.roundPoints[0].durationSeconds, 3 * 86_400)
        XCTAssertEqual(snapshot.roundUnit, .days)
        XCTAssertFalse(snapshot.hasRoundWave)
        XCTAssertFalse(snapshot.hasHourlyWave)
        XCTAssertEqual(snapshot.summary.direction, .insufficient)
        XCTAssertEqual(snapshot.summary.longestSeconds, 3 * 86_400)
    }

    func testRisingTrendAndMovingAverageAcrossMultipleRounds() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        let day: TimeInterval = 86_400

        // Rounds: 2d, 3d, 2d, 6d, 8d, 10d -> clearly rising
        let durationsDays: [Double] = [2, 3, 2, 6, 8, 10]
        var cursor = start
        for d in durationsDays {
            cursor = cursor.addingTimeInterval(d * day)
            XCTAssertEqual(store.restart(at: cursor, triggers: ["深夜"]), .success)
        }
        let now = cursor.addingTimeInterval(5 * day)

        let snapshot = store.trendSnapshot(at: now, range: .all)
        XCTAssertTrue(snapshot.hasRoundWave)
        XCTAssertEqual(snapshot.roundUnit, .days)
        XCTAssertEqual(snapshot.roundPoints.count, 7) // 6 archived + 1 current
        XCTAssertTrue(snapshot.roundPoints.last?.isCurrent == true)

        // 3-round moving average for index 4 (values: 2, 6, 8 -> avg = 16/3)
        XCTAssertEqual(snapshot.roundPoints[4].movingAverage, (2.0 + 6.0 + 8.0) / 3.0, accuracy: 0.001)
        // Delta from previous for index 3 (6d - 2d = +4d)
        XCTAssertEqual(snapshot.roundPoints[3].deltaFromPreviousSeconds, 4 * 86_400)

        XCTAssertEqual(snapshot.summary.direction, .rising)
        XCTAssertNotNil(snapshot.summary.changePercent)
        XCTAssertGreaterThan(snapshot.summary.changePercent ?? 0, 100)
        XCTAssertEqual(snapshot.summary.longestSeconds, 10 * 86_400)
        XCTAssertEqual(snapshot.summary.recentAverageSeconds, 8 * 86_400) // (6+8+10)/3
    }

    func testFallingTrendDetection() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        let day: TimeInterval = 86_400

        // Rounds: 12d, 10d, 9d, 3d, 2d, 1d -> clearly falling
        let durationsDays: [Double] = [12, 10, 9, 3, 2, 1]
        var cursor = start
        for d in durationsDays {
            cursor = cursor.addingTimeInterval(d * day)
            XCTAssertEqual(store.restart(at: cursor), .success)
        }
        let now = cursor.addingTimeInterval(1 * day)

        let snapshot = store.trendSnapshot(at: now, range: .all)
        XCTAssertEqual(snapshot.summary.direction, .falling)
        XCTAssertLessThan(snapshot.summary.changePercent ?? 0, -50)
    }

    func testTimeRangeFiltersOlderRoundsWithoutTouchingStoredData() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        let day: TimeInterval = 86_400

        // 100 days ago round, then 10 days ago round, then current 5 days
        let r1End = start.addingTimeInterval(5 * day)
        XCTAssertEqual(store.restart(at: r1End), .success)
        let r2End = r1End.addingTimeInterval(90 * day)
        XCTAssertEqual(store.restart(at: r2End), .success)
        let now = r2End.addingTimeInterval(5 * day)

        let allSnapshot = store.trendSnapshot(at: now, range: .all)
        let thirtySnapshot = store.trendSnapshot(at: now, range: .last30Days)

        XCTAssertEqual(allSnapshot.roundPoints.count, 3) // 2 archived + current
        XCTAssertEqual(thirtySnapshot.roundPoints.count, 2) // 1 archived within 30d + current
        // Underlying store data remains untouched
        XCTAssertEqual(store.archive.count, 2)
    }

    func testTimelineWaveIncludesValleysAndUrgeMarkers() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        let day: TimeInterval = 86_400

        let urgeTime = start.addingTimeInterval(2 * day)
        store.logUrge(at: urgeTime, intensity: 4, triggers: ["压力"], note: nil, outcome: .resisted)

        let r1End = start.addingTimeInterval(4 * day)
        XCTAssertEqual(store.restart(at: r1End, triggers: ["深夜"]), .success)

        let now = r1End.addingTimeInterval(3 * day)
        let snapshot = store.trendSnapshot(at: now, range: .all)

        XCTAssertGreaterThanOrEqual(snapshot.timelineSamples.count, 4)
        // Strictly non-decreasing timestamps for safe spline rendering
        for i in 1..<snapshot.timelineSamples.count {
            XCTAssertGreaterThanOrEqual(snapshot.timelineSamples[i].date, snapshot.timelineSamples[i - 1].date)
        }
        // Should contain a zero valley after relapse
        XCTAssertTrue(snapshot.timelineSamples.contains { $0.durationSeconds == 0 })

        // Markers should contain both the resisted urge (at ~2d height) and the relapse (at ~4d height)
        let urgeMarker = snapshot.timelineMarkers.first { $0.kind == .urgeResisted }
        let relapseMarker = snapshot.timelineMarkers.first { $0.kind == .relapse }
        XCTAssertNotNil(urgeMarker)
        XCTAssertNotNil(relapseMarker)
        XCTAssertEqual(urgeMarker?.durationSeconds ?? -1, 2 * 86_400)
        XCTAssertEqual(relapseMarker?.durationSeconds ?? -1, 4 * 86_400)
    }

    func testHourlyWaveWrapsAroundMidnightSmoothly() {
        let utc = TimeZone(secondsFromGMT: 0)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc

        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
        let store = TimerStore(directory: directory, now: start)

        let late1 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 23, minute: 30))!
        let late2 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 0, minute: 15))!
        let late3 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 23, minute: 50))!

        XCTAssertEqual(store.restart(at: late1), .success)
        store.logUrge(at: late2, intensity: 4, triggers: ["深夜"], note: nil, outcome: .resisted)
        store.logUrge(at: late3, intensity: 5, triggers: ["失眠"], note: nil, outcome: .resisted)

        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 12))!
        let snapshot = store.trendSnapshot(at: now, range: .all, timeZone: utc)

        XCTAssertTrue(snapshot.hasHourlyWave)
        XCTAssertEqual(snapshot.hourlyWave.count, 25) // 0...24 closed loop
        XCTAssertEqual(snapshot.hourlyWave[0].smoothedScore, snapshot.hourlyWave[24].smoothedScore, accuracy: 0.0001)
        // Peak should be around 23:00 or 00:00, far higher than midday 12:00
        XCTAssertGreaterThan(snapshot.hourlyWave[23].smoothedScore, snapshot.hourlyWave[12].smoothedScore * 5)
        XCTAssertNotNil(snapshot.summary.peakHourWindow)
    }

    func testLegacyV1JsonGeneratesTrendWithoutModifyingTimestamps() throws {
        let round1 = UUID(uuidString: "11111111-2222-3333-4444-555555555551")!
        let round2 = UUID(uuidString: "11111111-2222-3333-4444-555555555552")!
        let legacyJSON = """
        {
          "adjustments" : [],
          "archive" : [
            {
              "durationSeconds" : 172800,
              "endedAt" : 1794672800000,
              "id" : "\(round1.uuidString)",
              "startedAt" : 1794500000000
            },
            {
              "durationSeconds" : 432000,
              "endedAt" : 1795104800000,
              "id" : "\(round2.uuidString)",
              "startedAt" : 1794672800000
            }
          ],
          "currentStart" : 1795104800000,
          "reminderEnabled" : false,
          "reminderHour" : 21,
          "reminderMinute" : 0,
          "version" : 1
        }
        """
        let file = directory.appendingPathComponent("timer.json")
        try Data(legacyJSON.utf8).write(to: file)

        let store = TimerStore(directory: directory, now: Date(timeIntervalSince1970: 1_900_000_000))
        let now = Date(timeIntervalSince1970: 1_795_104_800 + 6 * 86_400)
        let snapshot = store.trendSnapshot(at: now, range: .all)

        XCTAssertTrue(snapshot.hasRoundWave)
        XCTAssertEqual(snapshot.roundPoints.count, 3)
        XCTAssertEqual(snapshot.roundPoints[0].durationSeconds, 172_800)
        XCTAssertEqual(snapshot.roundPoints[1].durationSeconds, 432_000)
        XCTAssertEqual(snapshot.roundPoints[2].durationSeconds, 518_400)
        XCTAssertEqual(snapshot.summary.direction, .rising)
        // Legacy timestamps stay completely intact
        XCTAssertEqual(store.currentStart.timeIntervalSince1970, 1_795_104_800, accuracy: 0.001)
    }
}
