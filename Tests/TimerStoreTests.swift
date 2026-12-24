import XCTest
@testable import NoFap

final class TimerStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("nofap-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    func testFirstLaunchStoresTheSeedInstant() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        XCTAssertEqual(store.currentStart.timeIntervalSince1970, start.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertTrue(store.archive.isEmpty)
        XCTAssertTrue(store.urgeEvents.isEmpty)
        XCTAssertNil(store.undo)
        XCTAssertFalse(store.reminderEnabled)
        XCTAssertFalse(store.lastSaveFailed)
    }

    func testRestartZerosAndArchivesTheRealInterval() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        let confirm = start.addingTimeInterval(10.9)
        XCTAssertEqual(store.restart(at: confirm), .success)
        XCTAssertEqual(store.archive.count, 1)
        XCTAssertEqual(store.archive[0].startedAt.timeIntervalSince1970, start.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(store.archive[0].endedAt.timeIntervalSince1970, confirm.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(store.archive[0].durationSeconds, 10)
        XCTAssertEqual(store.currentStart.timeIntervalSince1970, confirm.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(store.components(at: confirm).totalSeconds, 0)
        XCTAssertEqual(store.components(at: confirm).clockText, "00:00:00")
        XCTAssertEqual(store.components(at: confirm.addingTimeInterval(1)).totalSeconds, 1)
    }

    func testUndoRestoresThePreviousStartIncludingTheGap() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        let confirm = start.addingTimeInterval(125)
        XCTAssertEqual(store.restart(at: confirm), .success)
        XCTAssertEqual(store.undoRestart(), .success)
        XCTAssertTrue(store.archive.isEmpty)
        XCTAssertNil(store.undo)
        XCTAssertEqual(store.currentStart.timeIntervalSince1970, start.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(store.components(at: confirm.addingTimeInterval(10)).totalSeconds, 135)
    }

    func testSecondRestartUndoRemovesOnlyTheLatestRound() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        let first = start.addingTimeInterval(50)
        let second = start.addingTimeInterval(80)
        XCTAssertEqual(store.restart(at: first), .success)
        XCTAssertEqual(store.restart(at: second), .success)
        XCTAssertEqual(store.undoRestart(), .success)
        XCTAssertEqual(store.archive.count, 1)
        XCTAssertEqual(store.archive[0].durationSeconds, 50)
        XCTAssertEqual(store.currentStart.timeIntervalSince1970, first.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(store.undoRestart(), .refused(.nothingToUndo))
    }

    func testReloadRecomputesFromTheSavedTimestamp() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        XCTAssertEqual(store.restart(at: start.addingTimeInterval(40)), .success)
        let reloaded = TimerStore(directory: directory)
        let later = start.addingTimeInterval(4_000)
        XCTAssertEqual(reloaded.archive.count, 1)
        XCTAssertEqual(reloaded.archive[0].durationSeconds, 40)
        XCTAssertEqual(reloaded.components(at: later).totalSeconds, 3_960)
        XCTAssertEqual(reloaded.components(at: later).totalSeconds, reloaded.components(at: later).totalSeconds)
        XCTAssertEqual(reloaded.statistics(at: later).rounds, 2)
        XCTAssertEqual(reloaded.statistics(at: later).longestSeconds, 3_960)
    }

    func testClockRollbackRefusesRestartAndKeepsTheStart() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        XCTAssertEqual(store.restart(at: start.addingTimeInterval(-3)), .refused(.clockBehind))
        XCTAssertEqual(store.currentStart.timeIntervalSince1970, start.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertTrue(store.archive.isEmpty)
        XCTAssertTrue(store.components(at: start.addingTimeInterval(-3)).clockBehind)
    }

    func testFutureStartIsRejectedAndAdjustmentClearsUndo() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        XCTAssertEqual(store.adjustStart(to: start.addingTimeInterval(60), now: start), .refused(.futureStart))
        XCTAssertEqual(store.currentStart.timeIntervalSince1970, start.timeIntervalSince1970, accuracy: 0.001)
        let restarted = start.addingTimeInterval(30)
        XCTAssertEqual(store.restart(at: restarted), .success)
        XCTAssertEqual(store.adjustStart(to: start, now: restarted), .success)
        XCTAssertNil(store.undo)
        XCTAssertEqual(store.undoRestart(), .refused(.nothingToUndo))
        XCTAssertEqual(store.currentStart.timeIntervalSince1970, start.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(store.adjustments.count, 1)
    }

    func testEraseStartsANewRoundAndDisablesTheReminder() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        store.setReminder(enabled: true, hour: 9, minute: 30)
        XCTAssertEqual(store.restart(at: start.addingTimeInterval(15)), .success)
        store.logUrge(at: start.addingTimeInterval(20), intensity: 4, triggers: ["深夜"], note: "test", outcome: .resisted)
        let cleared = start.addingTimeInterval(90)
        store.eraseAll(at: cleared)
        XCTAssertTrue(store.archive.isEmpty)
        XCTAssertTrue(store.urgeEvents.isEmpty)
        XCTAssertNil(store.undo)
        XCTAssertTrue(store.adjustments.isEmpty)
        XCTAssertFalse(store.reminderEnabled)
        XCTAssertEqual(store.currentStart.timeIntervalSince1970, cleared.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(store.components(at: cleared).totalSeconds, 0)
    }

    func testTurningReminderOffDoesNotMoveTheClock() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        store.setReminder(enabled: false, hour: 21, minute: 0)
        XCTAssertFalse(store.reminderEnabled)
        XCTAssertEqual(store.currentStart.timeIntervalSince1970, start.timeIntervalSince1970, accuracy: 0.001)
    }

    func testExportContainsArchivedSeconds() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        XCTAssertEqual(store.restart(at: start.addingTimeInterval(15), triggers: ["压力"], note: "刚忙完松懈了", intensity: 4), .success)
        store.logUrge(at: start.addingTimeInterval(30), intensity: 3, triggers: ["无聊"], note: "起身走动", outcome: .resisted)
        let text = String(decoding: try store.exportData(), as: UTF8.self)
        XCTAssertTrue(text.contains("durationSeconds"))
        XCTAssertTrue(text.contains("15"))
        XCTAssertTrue(text.contains("urgeEvents"))
        XCTAssertTrue(text.contains("刚忙完松懈了"))
        XCTAssertTrue(text.contains("起身走动"))
        XCTAssertFalse(text.contains("必须打卡"))
    }

    func testUnreadableFileIsPreservedAndANewRoundStarts() {
        let file = directory.appendingPathComponent("timer.json")
        try? Data("not json".utf8).write(to: file)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        XCTAssertEqual(store.currentStart.timeIntervalSince1970, start.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("timer.unreadable.json").path))
        let saved = (try? Data(contentsOf: file)) ?? Data()
        XCTAssertFalse(saved.isEmpty)
        XCTAssertNotEqual(saved, Data("not json".utf8))
    }

    func testDeleteArchivedRoundRemovesItemAndClearsMatchingUndo() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        XCTAssertEqual(store.restart(at: start.addingTimeInterval(60)), .success)
        XCTAssertEqual(store.restart(at: start.addingTimeInterval(150)), .success)
        XCTAssertEqual(store.archive.count, 2)
        let latestID = store.archive[1].id
        XCTAssertTrue(store.deleteArchivedRound(id: latestID))
        XCTAssertEqual(store.archive.count, 1)
        XCTAssertNil(store.undo)
        XCTAssertFalse(store.deleteArchivedRound(id: latestID))

        let reloaded = TimerStore(directory: directory)
        XCTAssertEqual(reloaded.archive.count, 1)
        XCTAssertEqual(reloaded.archive[0].durationSeconds, 60)
    }

    func testLegacyV1JsonWithoutNewFieldsDecodesIntact() throws {
        let roundID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let adjID = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let legacyJSON = """
        {
          "adjustments" : [
            {
              "changedAt" : 1795000100000,
              "from" : 1794000000000,
              "id" : "\(adjID.uuidString)",
              "to" : 1794500000000
            }
          ],
          "archive" : [
            {
              "durationSeconds" : 86400,
              "endedAt" : 1794586400000,
              "id" : "\(roundID.uuidString)",
              "startedAt" : 1794500000000
            }
          ],
          "currentStart" : 1794586400000,
          "reminderEnabled" : false,
          "reminderHour" : 21,
          "reminderMinute" : 0,
          "undo" : {
            "archivedRoundID" : "\(roundID.uuidString)",
            "previousStart" : 1794500000000,
            "restartedAt" : 1794586400000
          },
          "version" : 1
        }
        """
        let file = directory.appendingPathComponent("timer.json")
        try Data(legacyJSON.utf8).write(to: file)

        let store = TimerStore(directory: directory, now: Date(timeIntervalSince1970: 1_900_000_000))
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("timer.unreadable.json").path))
        XCTAssertEqual(store.currentStart.timeIntervalSince1970, 1_794_586_400, accuracy: 0.001)
        XCTAssertEqual(store.archive.count, 1)
        XCTAssertEqual(store.archive[0].id, roundID)
        XCTAssertEqual(store.archive[0].durationSeconds, 86_400)
        XCTAssertNil(store.archive[0].triggers)
        XCTAssertNil(store.archive[0].note)
        XCTAssertNil(store.archive[0].intensity)
        XCTAssertTrue(store.urgeEvents.isEmpty)
        XCTAssertEqual(store.undo?.archivedRoundID, roundID)
        XCTAssertEqual(store.adjustments.count, 1)

        // Adding reflection to legacy round preserves exact timestamps and duration.
        XCTAssertTrue(store.updateArchivedRound(id: roundID, triggers: ["深夜", "深夜", " 社媒 "], note: "  补记一条  ", intensity: 9))
        let reloaded = TimerStore(directory: directory)
        XCTAssertEqual(reloaded.currentStart.timeIntervalSince1970, 1_794_586_400, accuracy: 0.001)
        XCTAssertEqual(reloaded.archive[0].startedAt.timeIntervalSince1970, 1_794_500_000, accuracy: 0.001)
        XCTAssertEqual(reloaded.archive[0].endedAt.timeIntervalSince1970, 1_794_586_400, accuracy: 0.001)
        XCTAssertEqual(reloaded.archive[0].durationSeconds, 86_400)
        XCTAssertEqual(reloaded.archive[0].triggers, ["深夜", "社媒"])
        XCTAssertEqual(reloaded.archive[0].note, "补记一条")
        XCTAssertEqual(reloaded.archive[0].intensity, 5)
        XCTAssertEqual(reloaded.undo?.archivedRoundID, roundID)
    }

    func testLogUrgePreservesTimerArchiveAndUndo() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = TimerStore(directory: directory, now: start)
        let restarted = start.addingTimeInterval(100)
        XCTAssertEqual(store.restart(at: restarted), .success)
        let expectedUndo = store.undo

        let event = store.logUrge(
            at: restarted.addingTimeInterval(500),
            intensity: 0,
            triggers: ["压力", "压力", "刚松懈"],
            note: "   去洗了把脸   ",
            outcome: .resisted
        )
        XCTAssertEqual(event.intensity, 1)
        XCTAssertEqual(event.triggers, ["压力", "刚松懈"])
        XCTAssertEqual(event.note, "去洗了把脸")
        XCTAssertEqual(store.currentStart.timeIntervalSince1970, restarted.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(store.archive.count, 1)
        XCTAssertEqual(store.undo, expectedUndo)

        let reloaded = TimerStore(directory: directory)
        XCTAssertEqual(reloaded.urgeEvents.count, 1)
        XCTAssertEqual(reloaded.urgeEvents[0].id, event.id)
        XCTAssertEqual(reloaded.urgeEvents[0].outcome, .resisted)

        XCTAssertTrue(reloaded.updateUrgeEvent(id: event.id, intensity: 4, triggers: ["独自"], note: "后来稳住了", outcome: .slipped))
        let afterEdit = TimerStore(directory: directory)
        XCTAssertEqual(afterEdit.urgeEvents[0].occurredAt.timeIntervalSince1970, event.occurredAt.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(afterEdit.urgeEvents[0].intensity, 4)
        XCTAssertEqual(afterEdit.urgeEvents[0].outcome, .slipped)
        XCTAssertEqual(afterEdit.urgeEvents[0].triggers, ["独自"])
        XCTAssertEqual(afterEdit.urgeEvents[0].note, "后来稳住了")

        XCTAssertTrue(afterEdit.deleteUrgeEvent(id: event.id))
        XCTAssertTrue(TimerStore(directory: directory).urgeEvents.isEmpty)
        XCTAssertEqual(TimerStore(directory: directory).currentStart.timeIntervalSince1970, restarted.timeIntervalSince1970, accuracy: 0.001)
    }

    func testInsightsComputesAveragePeaksTriggersAndResistedRate() {
        let utc = TimeZone(secondsFromGMT: 0)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc

        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
        let endOne = calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 23))! // lateNight, 37h
        let endTwo = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 1))!  // lateNight, 2h
        let urgeOne = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 14))! // daytime
        let urgeTwo = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 22))! // lateNight

        let store = TimerStore(directory: directory, now: start)
        XCTAssertEqual(store.restart(at: endOne, triggers: ["深夜", "刚松懈"], note: nil, intensity: 4), .success)
        XCTAssertEqual(store.restart(at: endTwo, triggers: ["深夜", "社媒"], note: nil, intensity: 5), .success)
        store.logUrge(at: urgeOne, intensity: 2, triggers: ["无聊"], note: nil, outcome: .resisted)
        store.logUrge(at: urgeTwo, intensity: 4, triggers: ["深夜", "压力"], note: nil, outcome: .slipped)

        let insights = store.insights(timeZone: utc)
        XCTAssertTrue(insights.hasAnyData)
        XCTAssertEqual(insights.relapseCount, 2)
        XCTAssertEqual(insights.averageArchivedSeconds, (37 * 3600 + 2 * 3600) / 2)
        XCTAssertEqual(insights.urgeCount, 2)
        XCTAssertEqual(insights.resistedCount, 1)
        XCTAssertEqual(insights.peakBucket, BucketCount(bucket: .lateNight, count: 3))
        XCTAssertEqual(insights.topTriggers.first, TagCount(tag: "深夜", count: 3))
    }
}
