import Foundation

enum TrendTimeRange: String, CaseIterable, Identifiable, Equatable {
    case all = "全部"
    case last90Days = "近90天"
    case last30Days = "近30天"

    var id: String { rawValue }

    var days: Int? {
        switch self {
        case .all: return nil
        case .last90Days: return 90
        case .last30Days: return 30
        }
    }
}

enum TrendDirection: Equatable {
    case rising
    case steady
    case falling
    case insufficient

    var shortLabel: String {
        switch self {
        case .rising: return "上升"
        case .steady: return "平稳"
        case .falling: return "回落"
        case .insufficient: return "累积中"
        }
    }

    var symbol: String {
        switch self {
        case .rising: return "arrow.up.right"
        case .steady: return "arrow.right"
        case .falling: return "arrow.down.right"
        case .insufficient: return "waveform.path.ecg"
        }
    }
}

enum DurationUnit: Equatable {
    case days
    case hours
    case minutes

    var label: String {
        switch self {
        case .days: return "天"
        case .hours: return "小时"
        case .minutes: return "分钟"
        }
    }

    var secondsPerUnit: Double {
        switch self {
        case .days: return 86_400
        case .hours: return 3_600
        case .minutes: return 60
        }
    }

    static func choose(maxSeconds: Int) -> DurationUnit {
        if maxSeconds >= 172_800 {
            return .days
        }
        if maxSeconds >= 7_200 {
            return .hours
        }
        return .minutes
    }

    func convert(seconds: Int) -> Double {
        Double(max(0, seconds)) / secondsPerUnit
    }

    func formatAxis(_ value: Double) -> String {
        if value <= 0 {
            return "0"
        }
        if value >= 10 {
            return String(format: "%.0f%@", value, label)
        }
        let rounded = (value * 10).rounded() / 10
        if abs(rounded - rounded.rounded()) < 0.05 {
            return String(format: "%.0f%@", rounded, label)
        }
        return String(format: "%.1f%@", rounded, label)
    }
}

struct RoundWavePoint: Equatable, Identifiable {
    let id: String
    let index: Int
    let label: String
    let startedAt: Date
    let endedAt: Date
    let durationSeconds: Int
    let value: Double
    let movingAverage: Double
    let isCurrent: Bool
    let triggers: [String]
    let intensity: Int?
    let note: String?
    let deltaFromPreviousSeconds: Int?
}

struct StreakTimelineSample: Equatable, Identifiable {
    let id: Int
    let date: Date
    let durationSeconds: Int
    let value: Double
    let isCurrentSegment: Bool
}

enum TimelineMarkerKind: Equatable {
    case relapse
    case urgeResisted
    case urgeSlipped

    var label: String {
        switch self {
        case .relapse: return "重开"
        case .urgeResisted: return "扛住冲动"
        case .urgeSlipped: return "反扑未扛住"
        }
    }
}

struct TimelineEventMarker: Equatable, Identifiable {
    let id: String
    let date: Date
    let durationSeconds: Int
    let value: Double
    let kind: TimelineMarkerKind
    let intensity: Int?
    let triggers: [String]
    let note: String?
}

struct HourlyWavePoint: Equatable, Identifiable {
    let hour: Int
    let rawCount: Int
    let smoothedScore: Double

    var id: Int { hour }
}

struct TrendSummary: Equatable {
    let direction: TrendDirection
    let changePercent: Int?
    let badgeText: String
    let headline: String
    let recentAverageSeconds: Int?
    let overallAverageSeconds: Int?
    let medianSeconds: Int?
    let longestSeconds: Int
    let archivedCount: Int
    let urgeCount: Int
    let resistedCount: Int
    let peakHourWindow: String?
    let peakHourEventCount: Int
    let topTriggers: [TagCount]

    var resistedRatePercent: Int? {
        guard urgeCount > 0 else { return nil }
        return Int((Double(resistedCount) / Double(urgeCount) * 100).rounded())
    }
}

struct TrendSnapshot: Equatable {
    let range: TrendTimeRange
    let roundUnit: DurationUnit
    let roundPoints: [RoundWavePoint]
    let roundAverageValue: Double?
    let timelineUnit: DurationUnit
    let timelineSamples: [StreakTimelineSample]
    let timelineMarkers: [TimelineEventMarker]
    let hourlyWave: [HourlyWavePoint]
    let summary: TrendSummary

    var hasRoundWave: Bool {
        roundPoints.count >= 2
    }

    var hasHourlyWave: Bool {
        hourlyWave.contains { $0.rawCount > 0 }
    }
}

enum TrendAnalytics {
    private struct Segment {
        let id: String
        let startedAt: Date
        let endedAt: Date
        let durationSeconds: Int
        let isCurrent: Bool
        let triggers: [String]
        let intensity: Int?
        let note: String?
    }

    static func build(
        currentStart: Date,
        archive: [ArchivedRound],
        urgeEvents: [UrgeEvent],
        now: Date,
        range: TrendTimeRange = .all,
        timeZone: TimeZone = .current
    ) -> TrendSnapshot {
        let cutoffDate: Date? = range.days.map { now.addingTimeInterval(-TimeInterval($0 * ElapsedTime.dayLength)) }

        let sortedArchive = archive.sorted { $0.endedAt < $1.endedAt }
        let filteredArchive: [ArchivedRound]
        if let cutoffDate {
            filteredArchive = sortedArchive.filter { $0.endedAt >= cutoffDate }
        } else {
            filteredArchive = sortedArchive
        }

        let filteredUrges: [UrgeEvent]
        if let cutoffDate {
            filteredUrges = urgeEvents.filter { $0.occurredAt >= cutoffDate }.sorted { $0.occurredAt < $1.occurredAt }
        } else {
            filteredUrges = urgeEvents.sorted { $0.occurredAt < $1.occurredAt }
        }

        let currentDuration = ElapsedTime.wholeSeconds(now.timeIntervalSince(currentStart))

        // 1. Round wave points (filtered archived rounds + current live round)
        var rawSegments: [Segment] = filteredArchive.map { round in
            Segment(
                id: "round-\(round.id.uuidString)",
                startedAt: round.startedAt,
                endedAt: round.endedAt,
                durationSeconds: max(0, round.durationSeconds),
                isCurrent: false,
                triggers: round.triggers ?? [],
                intensity: round.intensity,
                note: round.note
            )
        }
        rawSegments.append(
            Segment(
                id: "current-round",
                startedAt: currentStart,
                endedAt: max(now, currentStart),
                durationSeconds: currentDuration,
                isCurrent: true,
                triggers: [],
                intensity: nil,
                note: nil
            )
        )

        let maxRoundSeconds = rawSegments.map(\.durationSeconds).max() ?? 0
        let roundUnit = DurationUnit.choose(maxSeconds: maxRoundSeconds)

        var roundPoints: [RoundWavePoint] = []
        roundPoints.reserveCapacity(rawSegments.count)
        let values = rawSegments.map { roundUnit.convert(seconds: $0.durationSeconds) }
        for (idx, seg) in rawSegments.enumerated() {
            let windowStart = max(0, idx - 2)
            let windowSlice = values[windowStart...idx]
            let ma = windowSlice.reduce(0, +) / Double(windowSlice.count)
            let delta: Int? = idx > 0 ? (seg.durationSeconds - rawSegments[idx - 1].durationSeconds) : nil
            let label = seg.isCurrent ? "当前" : "#\(idx + 1)"
            roundPoints.append(
                RoundWavePoint(
                    id: seg.id,
                    index: idx + 1,
                    label: label,
                    startedAt: seg.startedAt,
                    endedAt: seg.endedAt,
                    durationSeconds: seg.durationSeconds,
                    value: values[idx],
                    movingAverage: ma,
                    isCurrent: seg.isCurrent,
                    triggers: seg.triggers,
                    intensity: seg.intensity,
                    note: seg.note,
                    deltaFromPreviousSeconds: delta
                )
            )
        }

        let archivedDurations = filteredArchive.map { max(0, $0.durationSeconds) }
        let overallAverageSeconds: Int? = archivedDurations.isEmpty ? nil : average(archivedDurations)
        let roundAverageValue = overallAverageSeconds.map { roundUnit.convert(seconds: $0) }

        // 2. Real-time streak oscillation timeline
        let timelineResult = buildTimeline(
            segments: rawSegments,
            urges: filteredUrges,
            cutoffDate: cutoffDate,
            now: now
        )

        // 3. 24-hour circadian risk wave (circular Gaussian kernel smoothing)
        let (hourlyWave, peakHourWindow, peakHourEventCount) = buildHourlyWave(
            archive: filteredArchive,
            urges: filteredUrges,
            timeZone: timeZone
        )

        // 4. Summary & trend diagnosis
        let summary = buildSummary(
            archivedDurations: archivedDurations,
            currentDuration: currentDuration,
            filteredArchive: filteredArchive,
            filteredUrges: filteredUrges,
            peakHourWindow: peakHourWindow,
            peakHourEventCount: peakHourEventCount
        )

        return TrendSnapshot(
            range: range,
            roundUnit: roundUnit,
            roundPoints: roundPoints,
            roundAverageValue: roundAverageValue,
            timelineUnit: timelineResult.unit,
            timelineSamples: timelineResult.samples,
            timelineMarkers: timelineResult.markers,
            hourlyWave: hourlyWave,
            summary: summary
        )
    }

    private static func buildTimeline(
        segments: [Segment],
        urges: [UrgeEvent],
        cutoffDate: Date?,
        now: Date
    ) -> (unit: DurationUnit, samples: [StreakTimelineSample], markers: [TimelineEventMarker]) {
        guard !segments.isEmpty else {
            return (.days, [], [])
        }

        let earliestStart = segments.map(\.startedAt).min() ?? now
        let windowStart: Date
        if let cutoffDate {
            windowStart = max(cutoffDate, earliestStart)
        } else {
            windowStart = earliestStart
        }
        let windowEnd = max(now, windowStart)
        let totalSpan = max(1, windowEnd.timeIntervalSince(windowStart))

        // Target roughly 70-110 samples across the timeline for smooth rendering without clutter.
        let step = max(60, totalSpan / 72.0)

        var rawSamples: [(date: Date, seconds: Int, isCurrent: Bool)] = []
        var maxSampleSeconds = 0

        for (segIndex, seg) in segments.enumerated() {
            let clampedStart = max(seg.startedAt, windowStart)
            let clampedEnd = min(seg.endedAt, windowEnd)
            guard clampedEnd >= clampedStart else { continue }

            // Ensure strictly increasing timestamps across adjacent segments to avoid spline glitches.
            var startDate = clampedStart
            if let last = rawSamples.last, startDate <= last.date {
                startDate = last.date.addingTimeInterval(0.5)
            }
            let endDate = max(startDate, clampedEnd)

            let startElapsed = ElapsedTime.wholeSeconds(clampedStart.timeIntervalSince(seg.startedAt))
            let endElapsed = seg.isCurrent
                ? seg.durationSeconds
                : ElapsedTime.wholeSeconds(clampedEnd.timeIntervalSince(seg.startedAt))

            rawSamples.append((startDate, startElapsed, seg.isCurrent))
            maxSampleSeconds = max(maxSampleSeconds, startElapsed, endElapsed)

            let segSpan = endDate.timeIntervalSince(startDate)
            if segSpan > step {
                let interiorCount = min(40, max(1, Int(segSpan / step)))
                let localStep = segSpan / Double(interiorCount + 1)
                for k in 1...interiorCount {
                    let sampleDate = startDate.addingTimeInterval(localStep * Double(k))
                    let elapsed = ElapsedTime.wholeSeconds(sampleDate.timeIntervalSince(seg.startedAt))
                    rawSamples.append((sampleDate, elapsed, seg.isCurrent))
                    maxSampleSeconds = max(maxSampleSeconds, elapsed)
                }
            }

            if endDate > startDate || endElapsed != startElapsed {
                rawSamples.append((endDate, endElapsed, seg.isCurrent))
            }

            // If a relapse happened here and another segment follows, insert a valley drop point
            // right after the peak so the waveform visibly ebbs and climbs again.
            if !seg.isCurrent && segIndex + 1 < segments.count {
                let nextStart = max(segments[segIndex + 1].startedAt, windowStart)
                let dropDate: Date
                if nextStart > endDate.addingTimeInterval(1) {
                    dropDate = min(nextStart, endDate.addingTimeInterval(min(300, segSpan * 0.05 + 1)))
                } else {
                    dropDate = endDate.addingTimeInterval(0.5)
                }
                rawSamples.append((dropDate, 0, false))
            }
        }

        let unit = DurationUnit.choose(maxSeconds: maxSampleSeconds)
        let samples = rawSamples.enumerated().map { idx, item in
            StreakTimelineSample(
                id: idx,
                date: item.date,
                durationSeconds: item.seconds,
                value: unit.convert(seconds: item.seconds),
                isCurrentSegment: item.isCurrent
            )
        }

        var markers: [TimelineEventMarker] = []
        for seg in segments where !seg.isCurrent {
            guard seg.endedAt >= windowStart && seg.endedAt <= windowEnd else { continue }
            markers.append(
                TimelineEventMarker(
                    id: "relapse-\(seg.id)",
                    date: seg.endedAt,
                    durationSeconds: seg.durationSeconds,
                    value: unit.convert(seconds: seg.durationSeconds),
                    kind: .relapse,
                    intensity: seg.intensity,
                    triggers: seg.triggers,
                    note: seg.note
                )
            )
        }

        for urge in urges {
            guard urge.occurredAt >= windowStart && urge.occurredAt <= windowEnd else { continue }
            let elapsedAtUrge = elapsedAt(date: urge.occurredAt, in: segments)
            markers.append(
                TimelineEventMarker(
                    id: "urge-\(urge.id.uuidString)",
                    date: urge.occurredAt,
                    durationSeconds: elapsedAtUrge,
                    value: unit.convert(seconds: elapsedAtUrge),
                    kind: urge.outcome == .resisted ? .urgeResisted : .urgeSlipped,
                    intensity: urge.intensity,
                    triggers: urge.triggers,
                    note: urge.note
                )
            )
        }

        markers.sort { $0.date < $1.date }
        return (unit, samples, markers)
    }

    private static func elapsedAt(date: Date, in segments: [Segment]) -> Int {
        for seg in segments.reversed() {
            if date >= seg.startedAt && date <= seg.endedAt {
                return ElapsedTime.wholeSeconds(date.timeIntervalSince(seg.startedAt))
            }
        }
        return 0
    }

    private static func buildHourlyWave(
        archive: [ArchivedRound],
        urges: [UrgeEvent],
        timeZone: TimeZone
    ) -> ([HourlyWavePoint], String?, Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        var rawCounts = Array(repeating: 0, count: 24)
        for round in archive {
            let hour = calendar.component(.hour, from: round.endedAt)
            if (0..<24).contains(hour) {
                rawCounts[hour] += 1
            }
        }
        for event in urges {
            let hour = calendar.component(.hour, from: event.occurredAt)
            if (0..<24).contains(hour) {
                rawCounts[hour] += 1
            }
        }

        let totalEvents = rawCounts.reduce(0, +)
        let sigma = 1.25
        let twoSigmaSq = 2.0 * sigma * sigma

        var smoothed = Array(repeating: 0.0, count: 24)
        if totalEvents > 0 {
            for targetHour in 0..<24 {
                var weightedSum = 0.0
                for sourceHour in 0..<24 where rawCounts[sourceHour] > 0 {
                    let rawDiff = abs(targetHour - sourceHour)
                    let circularDiff = Double(min(rawDiff, 24 - rawDiff))
                    let weight = exp(-(circularDiff * circularDiff) / twoSigmaSq)
                    weightedSum += Double(rawCounts[sourceHour]) * weight
                }
                smoothed[targetHour] = weightedSum
            }
        }

        var points: [HourlyWavePoint] = (0..<24).map { hour in
            HourlyWavePoint(hour: hour, rawCount: rawCounts[hour], smoothedScore: smoothed[hour])
        }
        // Close the loop at 24:00 with the 00:00 smoothed value for seamless circadian display.
        points.append(HourlyWavePoint(hour: 24, rawCount: rawCounts[0], smoothedScore: smoothed[0]))

        var peakWindow: String? = nil
        var peakWindowCount = 0
        if totalEvents > 0 {
            var bestHour = 0
            var bestScore = -1.0
            for hour in 0..<24 {
                if smoothed[hour] > bestScore {
                    bestScore = smoothed[hour]
                    bestHour = hour
                }
            }
            let startHour = bestHour
            let endHour = (bestHour + 2) % 24
            peakWindow = String(format: "%02d:00–%02d:00", startHour, endHour)
            let prevHour = (bestHour + 23) % 24
            let nextHour = (bestHour + 1) % 24
            peakWindowCount = rawCounts[prevHour] + rawCounts[bestHour] + rawCounts[nextHour]
        }

        return (points, peakWindow, peakWindowCount)
    }

    private static func buildSummary(
        archivedDurations: [Int],
        currentDuration: Int,
        filteredArchive: [ArchivedRound],
        filteredUrges: [UrgeEvent],
        peakHourWindow: String?,
        peakHourEventCount: Int
    ) -> TrendSummary {
        let overallAvg = archivedDurations.isEmpty ? nil : average(archivedDurations)
        let medianSec = median(archivedDurations)
        let longestSec = max(currentDuration, archivedDurations.max() ?? 0)
        let recentSlice = Array(archivedDurations.suffix(3))
        let recentAvg = recentSlice.isEmpty ? nil : average(recentSlice)

        let direction: TrendDirection
        let changePercent: Int?
        let headline: String

        if archivedDurations.count >= 4 {
            let recentCount = 3
            let recent = average(Array(archivedDurations.suffix(recentCount)))
            let earlier = average(Array(archivedDurations.dropLast(recentCount)))
            let pct = percentDelta(from: earlier, to: recent)
            changePercent = pct
            if pct >= 12 {
                direction = .rising
                headline = "近 3 轮均长较前期提升 \(pct)%，整体呈波浪走高"
            } else if pct <= -12 {
                direction = .falling
                headline = "近 3 轮均长较前期回落 \(abs(pct))%，可留意高发时段与诱因"
            } else {
                direction = .steady
                headline = "近 3 轮节奏相对平稳，均长维持在 \(ElapsedTime.shortSummary(totalSeconds: recent)) 左右"
            }
        } else if archivedDurations.count >= 2 {
            let earlier = average(Array(archivedDurations.dropLast()))
            let latest = archivedDurations.last ?? 0
            let compareTarget = max(latest, currentDuration)
            let pct = percentDelta(from: earlier, to: compareTarget)
            changePercent = pct
            if pct >= 12 {
                direction = .rising
                headline = currentDuration > latest
                    ? "本轮已超前期均值 \(pct)%，正在向上突破"
                    : "最近一轮较前期延长 \(pct)%，趋势走高"
            } else if pct <= -12 {
                direction = .falling
                headline = "近期轮次较前期偏短 \(abs(pct))%，建议复盘高发诱因"
            } else {
                direction = .steady
                headline = "目前处于稳定波动区间，均长约 \(ElapsedTime.shortSummary(totalSeconds: overallAvg ?? 0))"
            }
        } else if archivedDurations.count == 1 {
            let first = archivedDurations[0]
            if currentDuration > first && first > 0 {
                let pct = percentDelta(from: first, to: currentDuration)
                changePercent = pct
                direction = pct >= 12 ? .rising : .steady
                headline = pct >= 12
                    ? "当前轮次已超过上一轮 \(pct)%，势头向上"
                    : "当前轮次已追平上一轮（\(ElapsedTime.shortSummary(totalSeconds: first))）"
            } else {
                changePercent = nil
                direction = .steady
                headline = "已记录 1 轮历史（\(ElapsedTime.shortSummary(totalSeconds: first))），本轮推进中"
            }
        } else {
            changePercent = nil
            direction = .insufficient
            headline = filteredUrges.isEmpty
                ? "首轮计时进行中，累计多轮后即可自动呈现波浪走势"
                : "首轮计时进行中，已结合冲动观察生成时段节律"
        }

        let badgeText: String
        switch direction {
        case .rising:
            badgeText = changePercent.map { "+\($0)%" } ?? "上升"
        case .falling:
            badgeText = changePercent.map { "\($0)%" } ?? "回落"
        case .steady:
            badgeText = "平稳"
        case .insufficient:
            badgeText = "累积中"
        }

        var tagCounts: [String: Int] = [:]
        for round in filteredArchive {
            for tag in round.triggers ?? [] {
                tagCounts[tag, default: 0] += 1
            }
        }
        for event in filteredUrges {
            for tag in event.triggers {
                tagCounts[tag, default: 0] += 1
            }
        }
        let topTriggers = tagCounts
            .sorted { lhs, rhs in
                if lhs.value != rhs.value {
                    return lhs.value > rhs.value
                }
                return lhs.key < rhs.key
            }
            .prefix(3)
            .map { TagCount(tag: $0.key, count: $0.value) }

        let resistedCount = filteredUrges.filter { $0.outcome == .resisted }.count

        return TrendSummary(
            direction: direction,
            changePercent: changePercent,
            badgeText: badgeText,
            headline: headline,
            recentAverageSeconds: recentAvg,
            overallAverageSeconds: overallAvg,
            medianSeconds: medianSec,
            longestSeconds: longestSec,
            archivedCount: filteredArchive.count,
            urgeCount: filteredUrges.count,
            resistedCount: resistedCount,
            peakHourWindow: peakHourWindow,
            peakHourEventCount: peakHourEventCount,
            topTriggers: topTriggers
        )
    }

    private static func average(_ values: [Int]) -> Int {
        guard !values.isEmpty else { return 0 }
        let total = values.reduce(Int64(0)) { $0 + Int64(max(0, $1)) }
        let mean = total / Int64(values.count)
        return Int(min(Int64(Int.max), mean))
    }

    private static func median(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 {
            return sorted[mid]
        }
        return Int((Int64(sorted[mid - 1]) + Int64(sorted[mid])) / 2)
    }

    private static func percentDelta(from baseline: Int, to current: Int) -> Int {
        guard baseline > 0 else {
            return current > 0 ? 100 : 0
        }
        let ratio = (Double(current) - Double(baseline)) / Double(baseline) * 100.0
        return max(-99, min(999, Int(ratio.rounded())))
    }
}
