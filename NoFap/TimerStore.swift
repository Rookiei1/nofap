import Combine
import Foundation

enum TriggerTags {
    static let presets: [String] = [
        "深夜", "独自", "压力", "无聊", "社媒", "刚松懈", "失眠", "生理"
    ]

    static func normalize(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in raw {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !seen.contains(trimmed) else { continue }
            seen.insert(trimmed)
            result.append(trimmed)
            if result.count == 12 {
                break
            }
        }
        return result
    }

    static func normalizeNote(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func clampIntensity(_ value: Int) -> Int {
        min(5, max(1, value))
    }
}

struct ArchivedRound: Codable, Equatable, Identifiable {
    var id: UUID
    var startedAt: Date
    var endedAt: Date
    var durationSeconds: Int
    var triggers: [String]? = nil
    var note: String? = nil
    var intensity: Int? = nil
}

enum UrgeOutcome: String, Codable, Equatable, CaseIterable, Identifiable {
    case resisted
    case slipped

    var id: String { rawValue }

    var label: String {
        switch self {
        case .resisted: return "扛住了"
        case .slipped: return "没扛住"
        }
    }
}

struct UrgeEvent: Codable, Equatable, Identifiable {
    var id: UUID
    var occurredAt: Date
    var intensity: Int
    var triggers: [String]
    var note: String?
    var outcome: UrgeOutcome
}

struct UndoRestart: Codable, Equatable {
    var archivedRoundID: UUID
    var previousStart: Date
    var restartedAt: Date
}

struct StartAdjustment: Codable, Equatable, Identifiable {
    var id: UUID
    var changedAt: Date
    var from: Date
    var to: Date
}

struct TimerStatistics: Equatable {
    var currentSeconds: Int
    var longestSeconds: Int
    var rounds: Int
}

enum TimeBucket: String, CaseIterable, Identifiable, Equatable {
    case morning = "清晨 05–09"
    case daytime = "白天 09–18"
    case evening = "晚间 18–22"
    case lateNight = "深夜 22–05"

    var id: String { rawValue }

    static func from(date: Date, timeZone: TimeZone = .current) -> TimeBucket {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 5..<9: return .morning
        case 9..<18: return .daytime
        case 18..<22: return .evening
        default: return .lateNight
        }
    }
}

struct TagCount: Equatable, Identifiable {
    let tag: String
    let count: Int
    var id: String { tag }
}

struct BucketCount: Equatable, Identifiable {
    let bucket: TimeBucket
    let count: Int
    var id: TimeBucket { bucket }
}

struct ReboundInsights: Equatable {
    let relapseCount: Int
    let averageArchivedSeconds: Int?
    let urgeCount: Int
    let resistedCount: Int
    let peakBucket: BucketCount?
    let topTriggers: [TagCount]

    var hasAnyData: Bool {
        relapseCount > 0 || urgeCount > 0
    }
}

enum TimerRefusal: Equatable {
    case clockBehind
    case futureStart
    case nothingToUndo
}

enum TimerResult: Equatable {
    case success
    case refused(TimerRefusal)
}

private struct PersistedTimer: Codable {
    var version: Int
    var currentStart: Date
    var archive: [ArchivedRound]
    var undo: UndoRestart?
    var adjustments: [StartAdjustment]
    var reminderEnabled: Bool
    var reminderHour: Int
    var reminderMinute: Int
    var urgeEvents: [UrgeEvent]? = nil
}

enum TimerFiles {
    static func liveDirectory() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = base.appendingPathComponent("NoFap", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

/// Local streak clock. The displayed length is always `now - currentStart`, never an incremented counter.
/// Persisted format stays `version: 1` with optional fields so 1.0.0 and 1.1.0 saves load untouched.
final class TimerStore: ObservableObject {
    @Published private(set) var currentStart: Date
    @Published private(set) var archive: [ArchivedRound]
    @Published private(set) var urgeEvents: [UrgeEvent]
    @Published private(set) var undo: UndoRestart?
    @Published private(set) var adjustments: [StartAdjustment]
    @Published var reminderEnabled: Bool
    @Published var reminderHour: Int
    @Published var reminderMinute: Int
    @Published private(set) var lastSaveFailed = false

    let directory: URL
    private let fileURL: URL

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }()

    init(directory: URL, now: Date = Date()) {
        self.directory = directory
        self.fileURL = directory.appendingPathComponent("timer.json")
        self.currentStart = now
        self.archive = []
        self.urgeEvents = []
        self.undo = nil
        self.adjustments = []
        self.reminderEnabled = false
        self.reminderHour = 21
        self.reminderMinute = 0

        if FileManager.default.fileExists(atPath: fileURL.path) {
            if !load() {
                preserveUnreadableFile()
                currentStart = now
                save()
            }
        } else {
            save()
        }
    }

    func components(at now: Date) -> ElapsedComponents {
        ElapsedTime.components(from: currentStart, to: now)
    }

    func statistics(at now: Date) -> TimerStatistics {
        let current = ElapsedTime.wholeSeconds(now.timeIntervalSince(currentStart))
        let longestArchived = archive.map(\.durationSeconds).max() ?? 0
        return TimerStatistics(
            currentSeconds: current,
            longestSeconds: max(current, longestArchived),
            rounds: archive.count + 1
        )
    }

    func insights(timeZone: TimeZone = .current) -> ReboundInsights {
        var bucketCounts: [TimeBucket: Int] = [:]
        var tagCounts: [String: Int] = [:]

        for round in archive {
            let bucket = TimeBucket.from(date: round.endedAt, timeZone: timeZone)
            bucketCounts[bucket, default: 0] += 1
            for tag in round.triggers ?? [] {
                tagCounts[tag, default: 0] += 1
            }
        }

        for event in urgeEvents {
            let bucket = TimeBucket.from(date: event.occurredAt, timeZone: timeZone)
            bucketCounts[bucket, default: 0] += 1
            for tag in event.triggers {
                tagCounts[tag, default: 0] += 1
            }
        }

        let bucketOrder = Dictionary(uniqueKeysWithValues: TimeBucket.allCases.enumerated().map { ($1, $0) })
        let peakBucket = bucketCounts
            .sorted { lhs, rhs in
                if lhs.value != rhs.value {
                    return lhs.value > rhs.value
                }
                return (bucketOrder[lhs.key] ?? 0) < (bucketOrder[rhs.key] ?? 0)
            }
            .first
            .map { BucketCount(bucket: $0.key, count: $0.value) }

        let topTriggers = tagCounts
            .sorted { lhs, rhs in
                if lhs.value != rhs.value {
                    return lhs.value > rhs.value
                }
                return lhs.key < rhs.key
            }
            .prefix(3)
            .map { TagCount(tag: $0.key, count: $0.value) }

        let averageArchivedSeconds: Int?
        if archive.isEmpty {
            averageArchivedSeconds = nil
        } else {
            let total = archive.reduce(Int64(0)) { $0 + Int64(max(0, $1.durationSeconds)) }
            let mean = total / Int64(archive.count)
            averageArchivedSeconds = Int(min(Int64(Int.max), mean))
        }

        let resistedCount = urgeEvents.filter { $0.outcome == .resisted }.count

        return ReboundInsights(
            relapseCount: archive.count,
            averageArchivedSeconds: averageArchivedSeconds,
            urgeCount: urgeEvents.count,
            resistedCount: resistedCount,
            peakBucket: peakBucket,
            topTriggers: topTriggers
        )
    }

    func trendSnapshot(
        at now: Date,
        range: TrendTimeRange = .all,
        timeZone: TimeZone = .current
    ) -> TrendSnapshot {
        TrendAnalytics.build(
            currentStart: currentStart,
            archive: archive,
            urgeEvents: urgeEvents,
            now: now,
            range: range,
            timeZone: timeZone
        )
    }

    /// Archive the open round and start again at the confirmation instant.
    @discardableResult
    func restart(
        at now: Date,
        triggers: [String] = [],
        note: String? = nil,
        intensity: Int? = nil
    ) -> TimerResult {
        if now < currentStart {
            return .refused(.clockBehind)
        }
        let duration = ElapsedTime.wholeSeconds(now.timeIntervalSince(currentStart))
        let cleanTags = TriggerTags.normalize(triggers)
        let cleanNote = TriggerTags.normalizeNote(note)
        let cleanIntensity = intensity.map(TriggerTags.clampIntensity)
        let round = ArchivedRound(
            id: UUID(),
            startedAt: currentStart,
            endedAt: now,
            durationSeconds: duration,
            triggers: cleanTags.isEmpty ? nil : cleanTags,
            note: cleanNote,
            intensity: cleanIntensity
        )
        archive.append(round)
        undo = UndoRestart(
            archivedRoundID: round.id,
            previousStart: round.startedAt,
            restartedAt: now
        )
        currentStart = now
        save()
        return .success
    }

    /// Update only reflection metadata on an archived round; timestamps and duration never change.
    @discardableResult
    func updateArchivedRound(
        id: UUID,
        triggers: [String],
        note: String?,
        intensity: Int?
    ) -> Bool {
        guard let index = archive.firstIndex(where: { $0.id == id }) else {
            return false
        }
        let cleanTags = TriggerTags.normalize(triggers)
        archive[index].triggers = cleanTags.isEmpty ? nil : cleanTags
        archive[index].note = TriggerTags.normalizeNote(note)
        archive[index].intensity = intensity.map(TriggerTags.clampIntensity)
        save()
        return true
    }

    /// Record an urge/rebound event without changing the running clock, archive, or undo state.
    @discardableResult
    func logUrge(
        at now: Date,
        intensity: Int,
        triggers: [String],
        note: String?,
        outcome: UrgeOutcome = .resisted
    ) -> UrgeEvent {
        let event = UrgeEvent(
            id: UUID(),
            occurredAt: now,
            intensity: TriggerTags.clampIntensity(intensity),
            triggers: TriggerTags.normalize(triggers),
            note: TriggerTags.normalizeNote(note),
            outcome: outcome
        )
        urgeEvents.append(event)
        save()
        return event
    }

    @discardableResult
    func updateUrgeEvent(
        id: UUID,
        intensity: Int,
        triggers: [String],
        note: String?,
        outcome: UrgeOutcome
    ) -> Bool {
        guard let index = urgeEvents.firstIndex(where: { $0.id == id }) else {
            return false
        }
        urgeEvents[index].intensity = TriggerTags.clampIntensity(intensity)
        urgeEvents[index].triggers = TriggerTags.normalize(triggers)
        urgeEvents[index].note = TriggerTags.normalizeNote(note)
        urgeEvents[index].outcome = outcome
        save()
        return true
    }

    @discardableResult
    func deleteUrgeEvent(id: UUID) -> Bool {
        guard let index = urgeEvents.firstIndex(where: { $0.id == id }) else {
            return false
        }
        urgeEvents.remove(at: index)
        save()
        return true
    }

    /// Put the latest restart back. Elapsed time again includes the gap, because the original start is restored.
    @discardableResult
    func undoRestart() -> TimerResult {
        guard let undo, let index = archive.lastIndex(where: { $0.id == undo.archivedRoundID }) else {
            return .refused(.nothingToUndo)
        }
        guard archive[index].id == archive.last?.id, nearlyEqual(currentStart, undo.restartedAt) else {
            return .refused(.nothingToUndo)
        }
        archive.remove(at: index)
        currentStart = undo.previousStart
        self.undo = nil
        save()
        return .success
    }

    /// Change the open round's start. This is an edit, not an archived restart, and it clears undo.
    @discardableResult
    func adjustStart(to newStart: Date, now: Date) -> TimerResult {
        if newStart > now {
            return .refused(.futureStart)
        }
        if !nearlyEqual(newStart, currentStart) {
            adjustments.append(StartAdjustment(id: UUID(), changedAt: now, from: currentStart, to: newStart))
            currentStart = newStart
            undo = nil
            save()
        }
        return .success
    }

    @discardableResult
    func deleteArchivedRound(id: UUID) -> Bool {
        guard let index = archive.firstIndex(where: { $0.id == id }) else {
            return false
        }
        archive.remove(at: index)
        if undo?.archivedRoundID == id {
            undo = nil
        }
        save()
        return true
    }

    func eraseAll(at now: Date) {
        currentStart = now
        archive = []
        urgeEvents = []
        undo = nil
        adjustments = []
        reminderEnabled = false
        save()
    }

    func setReminder(enabled: Bool, hour: Int, minute: Int) {
        reminderEnabled = enabled
        reminderHour = min(23, max(0, hour))
        reminderMinute = min(59, max(0, minute))
        save()
    }

    func exportData() throws -> Data {
        try Self.encoder.encode(snapshot())
    }

    private func snapshot() -> PersistedTimer {
        PersistedTimer(
            version: 1,
            currentStart: currentStart,
            archive: archive,
            undo: undo,
            adjustments: adjustments,
            reminderEnabled: reminderEnabled,
            reminderHour: reminderHour,
            reminderMinute: reminderMinute,
            urgeEvents: urgeEvents.isEmpty ? nil : urgeEvents
        )
    }

    private func load() -> Bool {
        guard let data = try? Data(contentsOf: fileURL),
              let state = try? Self.decoder.decode(PersistedTimer.self, from: data),
              state.version == 1
        else {
            return false
        }
        currentStart = state.currentStart
        archive = state.archive
        urgeEvents = state.urgeEvents ?? []
        undo = state.undo
        adjustments = state.adjustments
        reminderEnabled = state.reminderEnabled
        reminderHour = state.reminderHour
        reminderMinute = state.reminderMinute
        return true
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try Self.encoder.encode(snapshot())
            let temporary = directory.appendingPathComponent("timer.json.tmp")
            try data.write(to: temporary, options: .atomic)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: temporary)
            } else {
                try FileManager.default.moveItem(at: temporary, to: fileURL)
            }
            lastSaveFailed = false
        } catch {
            lastSaveFailed = true
        }
    }

    private func preserveUnreadableFile() {
        let destination = directory.appendingPathComponent("timer.unreadable.json")
        try? FileManager.default.removeItem(at: destination)
        try? FileManager.default.moveItem(at: fileURL, to: destination)
    }

    private func nearlyEqual(_ lhs: Date, _ rhs: Date) -> Bool {
        abs(lhs.timeIntervalSince(rhs)) < 0.001
    }
}
