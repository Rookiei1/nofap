import Charts
import SwiftUI
import UIKit

enum TrendChartMode: String, CaseIterable, Identifiable {
    case rounds = "轮次波浪"
    case timeline = "时间起伏"
    case hourly = "24h 节律"

    var id: String { rawValue }
}

// MARK: - Home Compact Wave Card

struct CompactTrendCard: View {
    let snapshot: TrendSnapshot
    let insights: ReboundInsights
    let onTapAnalyze: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 8) {
                    Text("观察")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Obsidian.primary)
                    trendBadge(summary: snapshot.summary)
                    Spacer(minLength: 6)
                    Button(action: onTapAnalyze) {
                        HStack(spacing: 3) {
                            Text("波浪分析")
                                .font(.caption.weight(.medium))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(Obsidian.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("open-trend-from-card")
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("观察")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Obsidian.primary)
                        trendBadge(summary: snapshot.summary)
                    }
                    Button(action: onTapAnalyze) {
                        HStack(spacing: 3) {
                            Text("波浪分析")
                                .font(.caption.weight(.medium))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(Obsidian.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("open-trend-from-card")
                }
            }

            Button(action: onTapAnalyze) {
                VStack(alignment: .leading, spacing: 10) {
                    miniWavePlot
                        .frame(height: 76)
                        .accessibilityIdentifier("compact-wave-chart")

                    Rectangle()
                        .fill(Obsidian.divider)
                        .frame(height: 0.5)

                    compactMetricsRow
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Obsidian.surface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Obsidian.divider, lineWidth: 0.5)
                )
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("compact-wave-button")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("insights-card")
    }

    @ViewBuilder
    private var miniWavePlot: some View {
        if snapshot.hasRoundWave {
            let points = Array(snapshot.roundPoints.suffix(18))
            let minIdx = points.first?.index ?? 1
            let maxIdx = max(minIdx + 1, points.last?.index ?? 2)
            let peak = max(1.0, (points.map(\.value).max() ?? 1.0) * 1.18)

            Chart {
                if let avg = snapshot.roundAverageValue, avg > 0 {
                    RuleMark(y: .value("均值", avg))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(Obsidian.muted.opacity(0.45))
                }

                ForEach(points) { point in
                    AreaMark(
                        x: .value("轮次", point.index),
                        yStart: .value("基线", 0),
                        yEnd: .value("时长", point.value)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                Obsidian.waveLine.opacity(0.32),
                                Obsidian.waveLine.opacity(0.02)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("轮次", point.index),
                        y: .value("时长", point.value),
                        series: .value("系列", "时长")
                    )
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Obsidian.waveLine)
                }

                if points.count >= 3 {
                    ForEach(points) { point in
                        LineMark(
                            x: .value("轮次", point.index),
                            y: .value("均线", point.movingAverage),
                            series: .value("系列", "均线")
                        )
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 1.25, dash: [4, 3]))
                        .foregroundStyle(Obsidian.waveTrend.opacity(0.85))
                    }
                }

                if let last = points.last {
                    PointMark(
                        x: .value("轮次", last.index),
                        y: .value("时长", last.value)
                    )
                    .symbolSize(last.isCurrent ? 42 : 28)
                    .foregroundStyle(Obsidian.waveLine)
                }
            }
            .chartXScale(domain: minIdx...maxIdx)
            .chartYScale(domain: 0...peak)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
        } else if snapshot.hasHourlyWave {
            let peak = max(1.0, (snapshot.hourlyWave.map(\.smoothedScore).max() ?? 1.0) * 1.18)
            Chart(snapshot.hourlyWave) { point in
                AreaMark(
                    x: .value("小时", point.hour),
                    yStart: .value("基线", 0),
                    yEnd: .value("频次", point.smoothedScore)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            Obsidian.accent.opacity(0.32),
                            Obsidian.accent.opacity(0.02)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                LineMark(
                    x: .value("小时", point.hour),
                    y: .value("频次", point.smoothedScore)
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                .foregroundStyle(Obsidian.accent.opacity(0.9))
            }
            .chartXScale(domain: 0...24)
            .chartYScale(domain: 0...peak)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
        } else {
            HStack {
                Text(snapshot.summary.headline)
                    .font(.caption)
                    .foregroundStyle(Obsidian.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
        }
    }

    private var compactMetricsRow: some View {
        let items = compactMetricItems()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.label)
                            .font(.caption2)
                            .foregroundStyle(Obsidian.muted)
                        Text(item.value)
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(Obsidian.primary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(items) { item in
                    HStack {
                        Text(item.label)
                            .font(.caption2)
                            .foregroundStyle(Obsidian.muted)
                        Spacer()
                        Text(item.value)
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(Obsidian.primary)
                    }
                }
            }
        }
    }

    private func compactMetricItems() -> [MetricItem] {
        var items: [MetricItem] = []
        if let avg = insights.averageArchivedSeconds {
            items.append(MetricItem(label: "平均每轮", value: ElapsedTime.shortSummary(totalSeconds: avg)))
        }
        if insights.urgeCount > 0 {
            items.append(MetricItem(label: "扛住冲动", value: "\(insights.resistedCount)/\(insights.urgeCount)"))
        }
        if let peakWindow = snapshot.summary.peakHourWindow {
            items.append(MetricItem(label: "高发窗口", value: peakWindow))
        } else if let peak = insights.peakBucket {
            items.append(MetricItem(label: "高发时段", value: peak.bucket.rawValue))
        }
        if items.count < 3, let top = insights.topTriggers.first {
            items.append(MetricItem(label: "高频触发", value: "\(top.tag) \(top.count)"))
        }
        return Array(items.prefix(3))
    }

    private func trendBadge(summary: TrendSummary) -> some View {
        let tint: Color
        switch summary.direction {
        case .rising: tint = Obsidian.waveLine
        case .falling: tint = Obsidian.accent
        case .steady: tint = Obsidian.secondary
        case .insufficient: tint = Obsidian.muted
        }
        return HStack(spacing: 3) {
            Image(systemName: summary.direction.symbol)
                .font(.system(size: 10, weight: .semibold))
            Text(summary.badgeText)
                .font(.caption2.weight(.semibold).monospacedDigit())
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tint.opacity(0.14), in: Capsule())
    }
}

private struct MetricItem: Identifiable {
    let label: String
    let value: String
    var id: String { label }
}

private struct SingleWavePoint: Identifiable {
    let id: Int
    let value: Double
    let isEnd: Bool
}

// MARK: - Full Interactive Wave Trend Sheet

struct TrendAnalysisSheet: View {
    @ObservedObject var store: TimerStore
    @Environment(\.dismiss) private var dismiss

    @State private var mode: TrendChartMode = .rounds
    @State private var range: TrendTimeRange = .all
    @State private var selectedRoundIndex: Int?
    @State private var selectedTimelineDate: Date?
    @State private var selectedHour: Int?
    @State private var referenceNow = Date()

    private let haptic = UISelectionFeedbackGenerator()

    var body: some View {
        let snapshot = store.trendSnapshot(at: referenceNow, range: range)
        let insights = store.insights()

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    modeSelector

                    if mode != .hourly {
                        rangeSelector
                    }

                    chartCard(snapshot: snapshot)

                    diagnosisSection(snapshot: snapshot, insights: insights)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(Obsidian.background.ignoresSafeArea())
            .navigationTitle("趋势分析")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .accessibilityIdentifier("close-trend-button")
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            referenceNow = Date()
            haptic.prepare()
        }
        .onChange(of: mode) { _, _ in
            selectedRoundIndex = nil
            selectedTimelineDate = nil
            selectedHour = nil
        }
        .onChange(of: range) { _, _ in
            selectedRoundIndex = nil
            selectedTimelineDate = nil
            selectedHour = nil
        }
    }

    private var modeSelector: some View {
        HStack(spacing: 8) {
            ForEach(TrendChartMode.allCases) { option in
                let selected = mode == option
                Button {
                    mode = option
                } label: {
                    Text(option.rawValue)
                        .font(.subheadline.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Obsidian.primary : Obsidian.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 38)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(selected ? Obsidian.surfaceElevated : Obsidian.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(selected ? Obsidian.waveLine.opacity(0.45) : Obsidian.divider, lineWidth: selected ? 1 : 0.6)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("trend-mode-\(option.rawValue)")
            }
        }
    }

    private var rangeSelector: some View {
        HStack(spacing: 8) {
            ForEach(TrendTimeRange.allCases) { option in
                let selected = range == option
                Button {
                    range = option
                } label: {
                    Text(option.rawValue)
                        .font(.caption.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Obsidian.primary : Obsidian.muted)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(selected ? Obsidian.surfaceElevated : Obsidian.surface)
                        )
                        .overlay(
                            Capsule().stroke(Obsidian.divider, lineWidth: selected ? 0.8 : 0.5)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("trend-range-\(option.rawValue)")
            }
            Spacer(minLength: 0)
            Text("按住曲线可查看详情")
                .font(.caption2)
                .foregroundStyle(Obsidian.muted)
        }
    }

    private func chartCard(snapshot: TrendSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            chartReadoutHeader(snapshot: snapshot)

            Group {
                switch mode {
                case .rounds:
                    roundsWaveChart(snapshot: snapshot)
                case .timeline:
                    timelineWaveChart(snapshot: snapshot)
                case .hourly:
                    hourlyWaveChart(snapshot: snapshot)
                }
            }
            .frame(height: 235)
            .accessibilityIdentifier("trend-main-chart")

            chartLegendRow(snapshot: snapshot)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Obsidian.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Obsidian.divider, lineWidth: 0.6)
        )
    }

    @ViewBuilder
    private func chartReadoutHeader(snapshot: TrendSnapshot) -> some View {
        switch mode {
        case .rounds:
            if let point = activeRoundPoint(in: snapshot) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(point.isCurrent ? "当前进行中" : "第 \(point.index) 轮")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(point.isCurrent ? Obsidian.waveLine : Obsidian.secondary)
                        Text(ElapsedTime.shortSummary(totalSeconds: point.durationSeconds))
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Obsidian.primary)
                        if let delta = point.deltaFromPreviousSeconds {
                            Text(formatSignedDelta(delta))
                                .font(.caption.weight(.medium).monospacedDigit())
                                .foregroundStyle(delta >= 0 ? Obsidian.waveLine : Obsidian.accent)
                        }
                    }
                    let startStr = ElapsedTime.shortTimestamp(point.startedAt, now: referenceNow)
                    let endStr = point.isCurrent ? "进行中" : ElapsedTime.shortTimestamp(point.endedAt, now: referenceNow)
                    Text("\(startStr) → \(endStr)\(point.triggers.isEmpty ? "" : " · " + point.triggers.joined(separator: "、"))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Obsidian.muted)
                        .lineLimit(2)
                }
            } else {
                defaultSummaryHeader(snapshot: snapshot, subtitle: "每轮坚持时长与 3 轮移动均线")
            }

        case .timeline:
            if let sample = activeTimelineSample(in: snapshot) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(ElapsedTime.shortTimestamp(sample.date, now: referenceNow))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Obsidian.secondary)
                        Text("连胜 \(ElapsedTime.shortSummary(totalSeconds: sample.durationSeconds))")
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Obsidian.primary)
                    }
                    if let nearestMarker = nearestTimelineMarker(to: sample.date, in: snapshot) {
                        Text("附近事件：\(nearestMarker.kind.label)\(nearestMarker.triggers.isEmpty ? "" : "（" + nearestMarker.triggers.joined(separator: "、") + "）")")
                            .font(.caption)
                            .foregroundStyle(nearestMarker.kind == .urgeResisted ? Obsidian.waveLine : Obsidian.accent)
                            .lineLimit(1)
                    } else {
                        Text(sample.isCurrentSegment ? "当前正在推进的连续周期" : "历史连续坚持阶段")
                            .font(.caption)
                            .foregroundStyle(Obsidian.muted)
                    }
                }
            } else {
                defaultSummaryHeader(snapshot: snapshot, subtitle: "真实日期轴上的爬升、回落与反扑点")
            }

        case .hourly:
            if let point = activeHourlyPoint(in: snapshot) {
                let hourDisplay = point.hour % 24
                let nextHour = (hourDisplay + 1) % 24
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(String(format: "%02d:00 – %02d:00", hourDisplay, nextHour))
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Obsidian.primary)
                        Text("记录 \(point.rawCount) 次")
                            .font(.subheadline.weight(.medium).monospacedDigit())
                            .foregroundStyle(point.rawCount > 0 ? Obsidian.accent : Obsidian.secondary)
                    }
                    Text("包含该时段内的重开与冲动观察（平滑波峰反映周边高发密度）")
                        .font(.caption)
                        .foregroundStyle(Obsidian.muted)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(snapshot.summary.peakHourWindow.map { "高发峰值 \($0)" } ?? "暂无时段波峰")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Obsidian.primary)
                        if snapshot.summary.peakHourEventCount > 0 {
                            Text("邻近 \(snapshot.summary.peakHourEventCount) 次")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Obsidian.accent)
                        }
                    }
                    Text("24 小时昼夜风险潮汐（00:00 – 24:00 首尾平滑衔接）")
                        .font(.caption)
                        .foregroundStyle(Obsidian.muted)
                }
            }
        }
    }

    private func defaultSummaryHeader(snapshot: TrendSnapshot, subtitle: String) -> some View {
        let tint: Color
        switch snapshot.summary.direction {
        case .rising: tint = Obsidian.waveLine
        case .falling: tint = Obsidian.accent
        case .steady: tint = Obsidian.secondary
        case .insufficient: tint = Obsidian.muted
        }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: snapshot.summary.direction.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                Text(snapshot.summary.headline)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Obsidian.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(Obsidian.muted)
        }
    }

    // MARK: - Chart 1: Rounds Wave

    @ViewBuilder
    private func roundsWaveChart(snapshot: TrendSnapshot) -> some View {
        let points = snapshot.roundPoints
        let peak = max(1.0, (points.map(\.value).max() ?? 1.0) * 1.18)

        if points.count <= 1, let only = points.first {
            // Single ongoing round: show smooth rise from 0 to current
            let singleSeries = [
                SingleWavePoint(id: 0, value: 0, isEnd: false),
                SingleWavePoint(id: 1, value: only.value, isEnd: true)
            ]
            Chart {
                ForEach(singleSeries) { item in
                    AreaMark(
                        x: .value("进度", item.id),
                        yStart: .value("基线", 0),
                        yEnd: .value("时长", item.value)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Obsidian.waveLine.opacity(0.32), Obsidian.waveLine.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    LineMark(
                        x: .value("进度", item.id),
                        y: .value("时长", item.value)
                    )
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .foregroundStyle(Obsidian.waveLine)
                    if item.isEnd {
                        PointMark(x: .value("进度", item.id), y: .value("时长", item.value))
                            .symbolSize(64)
                            .foregroundStyle(Obsidian.waveLine)
                    }
                }
            }
            .chartXScale(domain: 0...1)
            .chartYScale(domain: 0...peak)
            .chartXAxis {
                AxisMarks(values: [0, 1]) { value in
                    AxisValueLabel {
                        if let v = value.as(Int.self) {
                            Text(v == 0 ? "起点" : "当前")
                                .font(.caption2)
                                .foregroundStyle(Obsidian.muted)
                        }
                    }
                }
            }
            .chartYAxis {
                yAxisMarks(unit: snapshot.roundUnit)
            }
        } else {
            let maxIndex = max(2, points.count)
            let activePoint = activeRoundPoint(in: snapshot)

            Chart {
                if let avg = snapshot.roundAverageValue, avg > 0 {
                    RuleMark(y: .value("均值", avg))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(Obsidian.muted.opacity(0.5))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("均 \(snapshot.roundUnit.formatAxis(avg))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Obsidian.muted)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Obsidian.background.opacity(0.75), in: Capsule())
                        }
                }

                ForEach(points) { point in
                    AreaMark(
                        x: .value("轮次", point.index),
                        yStart: .value("基线", 0),
                        yEnd: .value("时长", point.value)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                Obsidian.waveLine.opacity(0.36),
                                Obsidian.waveLine.opacity(0.08),
                                Obsidian.waveLine.opacity(0.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("轮次", point.index),
                        y: .value("时长", point.value),
                        series: .value("系列", "时长")
                    )
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Obsidian.waveLine)
                }

                if points.count >= 3 {
                    ForEach(points) { point in
                        LineMark(
                            x: .value("轮次", point.index),
                            y: .value("3轮均线", point.movingAverage),
                            series: .value("系列", "均线")
                        )
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 1.6, dash: [5, 4]))
                        .foregroundStyle(Obsidian.waveTrend)
                    }
                }

                ForEach(points) { point in
                    if point.isCurrent || points.count <= 16 {
                        PointMark(
                            x: .value("轮次", point.index),
                            y: .value("时长", point.value)
                        )
                        .symbolSize(point.isCurrent ? 64 : 26)
                        .foregroundStyle(point.isCurrent ? Obsidian.primary : Obsidian.waveLine)
                    }
                }

                if let activePoint {
                    RuleMark(x: .value("选中", activePoint.index))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(Obsidian.primary.opacity(0.45))

                    PointMark(
                        x: .value("选中", activePoint.index),
                        y: .value("时长", activePoint.value)
                    )
                    .symbolSize(110)
                    .foregroundStyle(Obsidian.waveLine.opacity(0.28))

                    PointMark(
                        x: .value("选中", activePoint.index),
                        y: .value("时长", activePoint.value)
                    )
                    .symbolSize(48)
                    .foregroundStyle(Obsidian.primary)
                }
            }
            .chartXScale(domain: 1...maxIndex)
            .chartYScale(domain: 0...peak)
            .chartXSelection(value: $selectedRoundIndex)
            .onChange(of: selectedRoundIndex) { oldValue, newValue in
                if newValue != nil && oldValue != newValue {
                    haptic.selectionChanged()
                }
            }
            .chartXAxis {
                AxisMarks(values: roundAxisTicks(count: maxIndex)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Obsidian.divider)
                    AxisValueLabel {
                        if let idx = value.as(Int.self) {
                            Text(idx == maxIndex ? "当前" : "#\(idx)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Obsidian.muted)
                        }
                    }
                }
            }
            .chartYAxis {
                yAxisMarks(unit: snapshot.roundUnit)
            }
            .chartLegend(.hidden)
        }
    }

    // MARK: - Chart 2: Real-Time Streak Oscillation Wave

    @ViewBuilder
    private func timelineWaveChart(snapshot: TrendSnapshot) -> some View {
        let samples = snapshot.timelineSamples
        let peak = max(1.0, (samples.map(\.value).max() ?? 1.0) * 1.18)
        let activeSample = activeTimelineSample(in: snapshot)

        if samples.count < 2 {
            VStack(spacing: 6) {
                Text("当前时间范围内记录较少")
                    .font(.subheadline)
                    .foregroundStyle(Obsidian.secondary)
                Text("随时间推进或切换「全部」即可看到连胜起伏波浪")
                    .font(.caption)
                    .foregroundStyle(Obsidian.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Chart {
                ForEach(samples) { sample in
                    AreaMark(
                        x: .value("时间", sample.date),
                        yStart: .value("基线", 0),
                        yEnd: .value("连胜", sample.value)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                Obsidian.waveLine.opacity(0.32),
                                Obsidian.waveLine.opacity(0.06),
                                Obsidian.waveLine.opacity(0.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("时间", sample.date),
                        y: .value("连胜", sample.value)
                    )
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Obsidian.waveLine)
                }

                ForEach(snapshot.timelineMarkers) { marker in
                    PointMark(
                        x: .value("事件", marker.date),
                        y: .value("高度", marker.value)
                    )
                    .symbolSize(marker.kind == .relapse ? 36 : 42)
                    .foregroundStyle(markerColor(marker.kind))
                }

                if let activeSample {
                    RuleMark(x: .value("选中", activeSample.date))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(Obsidian.primary.opacity(0.45))

                    PointMark(
                        x: .value("选中", activeSample.date),
                        y: .value("连胜", activeSample.value)
                    )
                    .symbolSize(52)
                    .foregroundStyle(Obsidian.primary)
                }
            }
            .chartYScale(domain: 0...peak)
            .chartXSelection(value: $selectedTimelineDate)
            .onChange(of: selectedTimelineDate) { oldValue, newValue in
                if newValue != nil && oldValue != newValue {
                    haptic.selectionChanged()
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Obsidian.divider)
                    AxisValueLabel(format: .dateTime.month(.defaultDigits).day(.defaultDigits))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Obsidian.muted)
                }
            }
            .chartYAxis {
                yAxisMarks(unit: snapshot.timelineUnit)
            }
            .chartLegend(.hidden)
        }
    }

    // MARK: - Chart 3: 24h Circadian Risk Wave

    @ViewBuilder
    private func hourlyWaveChart(snapshot: TrendSnapshot) -> some View {
        if !snapshot.hasHourlyWave {
            VStack(spacing: 6) {
                Text("暂无重开或冲动时段数据")
                    .font(.subheadline)
                    .foregroundStyle(Obsidian.secondary)
                Text("记录冲动或重开后，这里会自动绘出 24 小时高发波峰")
                    .font(.caption)
                    .foregroundStyle(Obsidian.muted)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let peak = max(1.0, (snapshot.hourlyWave.map(\.smoothedScore).max() ?? 1.0) * 1.18)
            let activePoint = activeHourlyPoint(in: snapshot)

            Chart {
                ForEach(snapshot.hourlyWave) { point in
                    AreaMark(
                        x: .value("小时", point.hour),
                        yStart: .value("基线", 0),
                        yEnd: .value("密度", point.smoothedScore)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [
                                Obsidian.accent.opacity(0.38),
                                Obsidian.accent.opacity(0.08),
                                Obsidian.accent.opacity(0.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("小时", point.hour),
                        y: .value("密度", point.smoothedScore)
                    )
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    .foregroundStyle(Obsidian.accent.opacity(0.95))
                }

                if let activePoint {
                    RuleMark(x: .value("选中", activePoint.hour))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(Obsidian.primary.opacity(0.45))

                    PointMark(
                        x: .value("选中", activePoint.hour),
                        y: .value("密度", activePoint.smoothedScore)
                    )
                    .symbolSize(52)
                    .foregroundStyle(Obsidian.primary)
                }
            }
            .chartXScale(domain: 0...24)
            .chartYScale(domain: 0...peak)
            .chartXSelection(value: $selectedHour)
            .onChange(of: selectedHour) { oldValue, newValue in
                if newValue != nil && oldValue != newValue {
                    haptic.selectionChanged()
                }
            }
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 24]) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Obsidian.divider)
                    AxisValueLabel {
                        if let h = value.as(Int.self) {
                            Text(String(format: "%02d时", h))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Obsidian.muted)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Obsidian.divider)
                }
            }
            .chartLegend(.hidden)
        }
    }

    @AxisContentBuilder
    private func yAxisMarks(unit: DurationUnit) -> some AxisContent {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                .foregroundStyle(Obsidian.divider)
            AxisValueLabel {
                if let num = value.as(Double.self) {
                    Text(unit.formatAxis(num))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Obsidian.muted)
                }
            }
        }
    }

    @ViewBuilder
    private func chartLegendRow(snapshot: TrendSnapshot) -> some View {
        HStack(spacing: 14) {
            switch mode {
            case .rounds:
                legendDot(color: Obsidian.waveLine, label: "每轮时长")
                if snapshot.roundPoints.count >= 3 {
                    legendDash(color: Obsidian.waveTrend, label: "3轮趋势均线")
                }
                legendDot(color: Obsidian.primary, label: "当前进行中")
            case .timeline:
                legendDot(color: Obsidian.waveLine, label: "连胜起伏")
                legendDot(color: Obsidian.accent, label: "重开/未扛住")
                legendDot(color: Obsidian.activeDot, label: "扛住冲动")
            case .hourly:
                legendDot(color: Obsidian.accent, label: "重开与冲动平滑密度")
            }
            Spacer(minLength: 0)
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.caption2)
                .foregroundStyle(Obsidian.muted)
        }
    }

    private func legendDash(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Rectangle()
                .fill(color)
                .frame(width: 12, height: 2)
                .clipShape(Capsule())
            Text(label)
                .font(.caption2)
                .foregroundStyle(Obsidian.muted)
        }
    }

    // MARK: - Diagnosis & Breakdown Section

    private func diagnosisSection(snapshot: TrendSnapshot, insights: ReboundInsights) -> some View {
        let s = snapshot.summary
        var cards: [MetricItem] = [
            MetricItem(label: "最长纪录", value: ElapsedTime.shortSummary(totalSeconds: s.longestSeconds))
        ]
        if let recent = s.recentAverageSeconds {
            cards.append(MetricItem(label: "近 3 轮均值", value: ElapsedTime.shortSummary(totalSeconds: recent)))
        }
        if let median = s.medianSeconds {
            cards.append(MetricItem(label: "轮次中位数", value: ElapsedTime.shortSummary(totalSeconds: median)))
        }
        if let rate = s.resistedRatePercent {
            cards.append(MetricItem(label: "抗冲动率", value: "\(rate)% (\(s.resistedCount)/\(s.urgeCount))"))
        } else if let avg = s.overallAverageSeconds {
            cards.append(MetricItem(label: "区间平均", value: ElapsedTime.shortSummary(totalSeconds: avg)))
        }

        return VStack(alignment: .leading, spacing: 12) {
            Text("趋势解读")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Obsidian.primary)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10)
                ],
                spacing: 10
            ) {
                ForEach(cards) { card in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(card.label)
                            .font(.caption)
                            .foregroundStyle(Obsidian.muted)
                        Text(card.value)
                            .font(.body.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Obsidian.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Obsidian.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Obsidian.divider, lineWidth: 0.5)
                    )
                }
            }

            if s.peakHourWindow != nil || !s.topTriggers.isEmpty || insights.peakBucket != nil {
                VStack(alignment: .leading, spacing: 12) {
                    if let window = s.peakHourWindow {
                        HStack {
                            Text("高发小时段")
                                .font(.caption)
                                .foregroundStyle(Obsidian.muted)
                            Spacer()
                            Text(window)
                                .font(.subheadline.weight(.medium).monospacedDigit())
                                .foregroundStyle(Obsidian.primary)
                        }
                    } else if let bucket = insights.peakBucket {
                        HStack {
                            Text("高发时段")
                                .font(.caption)
                                .foregroundStyle(Obsidian.muted)
                            Spacer()
                            Text("\(bucket.bucket.rawValue) · \(bucket.count) 次")
                                .font(.subheadline.weight(.medium).monospacedDigit())
                                .foregroundStyle(Obsidian.primary)
                        }
                    }

                    if !s.topTriggers.isEmpty {
                        if s.peakHourWindow != nil || insights.peakBucket != nil {
                            Rectangle()
                                .fill(Obsidian.divider)
                                .frame(height: 0.5)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("高频触发 Top 3")
                                .font(.caption)
                                .foregroundStyle(Obsidian.muted)
                            Text(
                                s.topTriggers
                                    .map { "\($0.tag) \($0.count)次" }
                                    .joined(separator: "  ·  ")
                            )
                            .font(.subheadline.weight(.medium).monospacedDigit())
                            .foregroundStyle(Obsidian.primary)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Obsidian.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Obsidian.divider, lineWidth: 0.5)
                )
            }
        }
    }

    // MARK: - Selection Helpers

    private func activeRoundPoint(in snapshot: TrendSnapshot) -> RoundWavePoint? {
        guard let selectedRoundIndex else { return nil }
        let clamped = min(max(1, selectedRoundIndex), snapshot.roundPoints.count)
        return snapshot.roundPoints.first { $0.index == clamped }
    }

    private func activeTimelineSample(in snapshot: TrendSnapshot) -> StreakTimelineSample? {
        guard let selectedTimelineDate, !snapshot.timelineSamples.isEmpty else { return nil }
        return snapshot.timelineSamples.min {
            abs($0.date.timeIntervalSince(selectedTimelineDate)) < abs($1.date.timeIntervalSince(selectedTimelineDate))
        }
    }

    private func nearestTimelineMarker(to date: Date, in snapshot: TrendSnapshot) -> TimelineEventMarker? {
        guard !snapshot.timelineMarkers.isEmpty else { return nil }
        let span = max(
            3_600,
            (snapshot.timelineSamples.last?.date.timeIntervalSince(snapshot.timelineSamples.first?.date ?? date) ?? 86_400) * 0.06
        )
        return snapshot.timelineMarkers
            .filter { abs($0.date.timeIntervalSince(date)) <= span }
            .min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }

    private func activeHourlyPoint(in snapshot: TrendSnapshot) -> HourlyWavePoint? {
        guard let selectedHour else { return nil }
        let clamped = min(max(0, selectedHour), 24)
        return snapshot.hourlyWave.first { $0.hour == clamped }
    }

    private func roundAxisTicks(count: Int) -> [Int] {
        guard count > 4 else { return Array(1...count) }
        let mid1 = max(2, Int((Double(count - 1) * 0.33).rounded()) + 1)
        let mid2 = max(mid1 + 1, Int((Double(count - 1) * 0.67).rounded()) + 1)
        var ticks = [1, mid1, mid2, count]
        ticks = Array(Set(ticks)).sorted()
        return ticks
    }

    private func markerColor(_ kind: TimelineMarkerKind) -> Color {
        switch kind {
        case .relapse, .urgeSlipped: return Obsidian.accent
        case .urgeResisted: return Obsidian.activeDot
        }
    }

    private func formatSignedDelta(_ seconds: Int) -> String {
        let sign = seconds >= 0 ? "+" : "-"
        return "\(sign)\(ElapsedTime.shortSummary(totalSeconds: abs(seconds)))"
    }
}
