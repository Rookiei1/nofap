import SwiftUI
import UIKit

struct SecondSchedule: TimelineSchedule {
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnySequence<Date> {
        AnySequence { () -> AnyIterator<Date> in
            var sentNow = false
            var next = ElapsedTime.nextDisplayDate(after: startDate)
            return AnyIterator {
                if !sentNow {
                    sentNow = true
                    return startDate
                }
                // Low frequency is the background mode. Do not promise a per-second wake.
                if mode == .lowFrequency {
                    return nil
                }
                let value = next
                next = value.addingTimeInterval(1)
                return value
            }
        }
    }
}

private enum RecordFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case rounds = "重开"
    case urges = "冲动"

    var id: String { rawValue }
}

private struct TimelineItem: Identifiable {
    enum Kind {
        case round(number: Int, round: ArchivedRound)
        case urge(UrgeEvent)
    }

    let sortDate: Date
    let kind: Kind

    var id: String {
        switch kind {
        case .round(_, let round):
            return "round-\(round.id.uuidString)"
        case .urge(let event):
            return "urge-\(event.id.uuidString)"
        }
    }
}

private struct ExportFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct HomeView: View {
    @ObservedObject var store: TimerStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var restartSnapshot: ElapsedComponents?
    @State private var showingUrgeLogger = false
    @State private var editingRound: ArchivedRound?
    @State private var editingUrge: UrgeEvent?
    @State private var confirmingErase = false
    @State private var roundPendingDelete: ArchivedRound?
    @State private var urgePendingDelete: UrgeEvent?
    @State private var editingStart = false
    @State private var draftDate = Date()
    @State private var maxDraftDate = Date()
    @State private var draftSecond = 0
    @State private var statusMessage = ""
    @State private var hideUndoHint = false
    @State private var filter: RecordFilter = .all
    @State private var exportItem: ExportFileItem?

    var body: some View {
        ZStack {
            Obsidian.background.ignoresSafeArea()
            TimelineView(SecondSchedule()) { context in
                let _ = context.date
                let now = Date()
                let components = store.components(at: now)
                let stats = store.statistics(at: now)
                let insights = store.insights()
                if dynamicTypeSize.isAccessibilitySize {
                    ScrollView {
                        VStack(spacing: 0) {
                            topBar
                            heroSection(components: components, now: now)
                                .padding(.top, 20)
                                .padding(.bottom, 24)
                            Rectangle()
                                .fill(Obsidian.divider)
                                .frame(height: 0.5)
                            if insights.hasAnyData {
                                insightsSection(insights: insights)
                                    .padding(.top, 18)
                                    .padding(.bottom, 4)
                            }
                            recordsSection(stats: stats, now: now, scrollInternally: false)
                                .padding(.top, 18)
                        }
                        .padding(.horizontal, 24)
                        .padding(.top, 8)
                        .padding(.bottom, 32)
                    }
                    .scrollIndicators(.hidden)
                } else {
                    VStack(spacing: 0) {
                        topBar
                        heroSection(components: components, now: now)
                            .padding(.top, 14)
                            .padding(.bottom, 20)
                        Rectangle()
                            .fill(Obsidian.divider)
                            .frame(height: 0.5)
                        if insights.hasAnyData {
                            insightsSection(insights: insights)
                                .padding(.top, 16)
                                .padding(.bottom, 2)
                        }
                        recordsSection(stats: stats, now: now, scrollInternally: true)
                            .padding(.top, 16)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                }
            }
        }
        .alert("清除全部记录", isPresented: $confirmingErase) {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) {
                store.eraseAll(at: Date())
                filter = .all
                hideUndoHint = true
                statusMessage = ""
            }
        } message: {
            Text("所有历史记录和冲动观察都会删除且无法恢复，计时将从现在重新开始。")
        }
        .alert(
            "删除这条记录",
            isPresented: Binding(
                get: { roundPendingDelete != nil },
                set: { if !$0 { roundPendingDelete = nil } }
            ),
            presenting: roundPendingDelete
        ) { round in
            Button("取消", role: .cancel) { roundPendingDelete = nil }
            Button("删除", role: .destructive) {
                store.deleteArchivedRound(id: round.id)
                roundPendingDelete = nil
            }
        } message: { round in
            Text("将删除时长为 \(ElapsedTime.recordDuration(totalSeconds: round.durationSeconds)) 的这条记录。")
        }
        .alert(
            "删除冲动记录",
            isPresented: Binding(
                get: { urgePendingDelete != nil },
                set: { if !$0 { urgePendingDelete = nil } }
            ),
            presenting: urgePendingDelete
        ) { event in
            Button("取消", role: .cancel) { urgePendingDelete = nil }
            Button("删除", role: .destructive) {
                store.deleteUrgeEvent(id: event.id)
                urgePendingDelete = nil
            }
        } message: { event in
            Text("将删除一条「\(event.outcome.label)」的冲动观察记录，当前计时不会受到影响。")
        }
        .sheet(isPresented: $editingStart) {
            startEditorSheet
        }
        .sheet(
            isPresented: Binding(
                get: { restartSnapshot != nil },
                set: { if !$0 { restartSnapshot = nil } }
            )
        ) {
            if let snapshot = restartSnapshot {
                RestartReviewSheet(snapshot: snapshot) { triggers, note, intensity in
                    switch store.restart(
                        at: Date(),
                        triggers: triggers,
                        note: note,
                        intensity: intensity
                    ) {
                    case .success:
                        hideUndoHint = false
                        statusMessage = ""
                    case .refused(.clockBehind):
                        statusMessage = "系统时间早于开始时间，请先校正时间。"
                    case .refused(_):
                        statusMessage = "这次没能重新开始。"
                    }
                    restartSnapshot = nil
                } onCancel: {
                    restartSnapshot = nil
                }
            }
        }
        .sheet(isPresented: $showingUrgeLogger) {
            UrgeEditorSheet(
                existing: nil,
                onSave: { outcome, intensity, triggers, note in
                    store.logUrge(
                        at: Date(),
                        intensity: intensity,
                        triggers: triggers,
                        note: note,
                        outcome: outcome
                    )
                    statusMessage = outcome == .resisted ? "已记录这次扛住的冲动。" : "已记录这次反扑，计时未改动。"
                    showingUrgeLogger = false
                },
                onDelete: nil
            )
        }
        .sheet(item: $editingRound) { round in
            RoundReviewSheet(round: round) { triggers, note, intensity in
                store.updateArchivedRound(
                    id: round.id,
                    triggers: triggers,
                    note: note,
                    intensity: intensity
                )
                editingRound = nil
            }
        }
        .sheet(item: $editingUrge) { event in
            UrgeEditorSheet(existing: event) { outcome, intensity, triggers, note in
                store.updateUrgeEvent(
                    id: event.id,
                    intensity: intensity,
                    triggers: triggers,
                    note: note,
                    outcome: outcome
                )
                editingUrge = nil
            } onDelete: {
                store.deleteUrgeEvent(id: event.id)
                editingUrge = nil
            }
        }
        .sheet(item: $exportItem) { item in
            ShareSheet(items: [item.url])
        }
    }

    private var topBar: some View {
        HStack {
            Text("NF")
                .font(.system(size: 16, weight: .semibold))
                .tracking(3)
                .foregroundStyle(Obsidian.secondary)
            Spacer()
            Menu {
                Button {
                    openStartEditor()
                } label: {
                    Label("修改开始时间", systemImage: "calendar")
                }
                if store.undo != nil {
                    Button {
                        if case .success = store.undoRestart() {
                            statusMessage = ""
                        }
                    } label: {
                        Label("撤销上次重新开始", systemImage: "arrow.uturn.backward")
                    }
                }
                Button {
                    exportRecords()
                } label: {
                    Label("导出数据 (JSON)", systemImage: "square.and.arrow.up")
                }
                Divider()
                Button(role: .destructive) {
                    confirmingErase = true
                } label: {
                    Label("清除全部记录", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Obsidian.secondary)
                    .frame(width: 44, height: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("更多")
            .accessibilityIdentifier("more-menu")
        }
    }

    private func heroSection(components: ElapsedComponents, now: Date) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 6) {
                Circle()
                    .fill(components.clockBehind ? Obsidian.accent : Obsidian.activeDot)
                    .frame(width: 6, height: 6)
                Text(components.clockBehind ? "系统时间异常" : "已坚持")
                    .font(.subheadline)
                    .foregroundStyle(Obsidian.secondary)
            }

            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(components.days)")
                        .font(.system(size: 76, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Obsidian.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.45)
                    Text("天")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(Obsidian.secondary)
                }

                Text(components.clockText)
                    .font(.system(size: 28, weight: .light, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Obsidian.primary.opacity(0.88))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(components.spoken)
            .accessibilityIdentifier("day-counter")

            Button {
                openStartEditor()
            } label: {
                Text(ElapsedTime.startCaption(start: store.currentStart, now: now))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Obsidian.muted)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 10)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("start-caption-button")
            .accessibilityHint("轻点可修改开始时间")

            if components.clockBehind {
                Text("系统时间早于开始时间，校正后会按原起点继续。")
                    .font(.footnote)
                    .foregroundStyle(Obsidian.accent.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !statusMessage.isEmpty {
                Text(statusMessage)
                    .font(.footnote)
                    .foregroundStyle(Obsidian.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    restartButton
                    logUrgeButton
                }
                VStack(spacing: 10) {
                    restartButton
                    logUrgeButton
                }
            }
            .padding(.top, 10)

            if store.undo != nil && !hideUndoHint {
                undoBanner
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var restartButton: some View {
        Button {
            restartSnapshot = store.components(at: Date())
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Obsidian.accent)
                Text("重新开始")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Obsidian.primary)
            }
            .padding(.horizontal, 24)
            .frame(minHeight: 44)
            .background(Obsidian.surfaceElevated, in: Capsule())
            .overlay(
                Capsule().stroke(Obsidian.divider, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("restart-button")
    }

    private var logUrgeButton: some View {
        Button {
            showingUrgeLogger = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Obsidian.activeDot)
                Text("记一次冲动")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Obsidian.secondary)
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(Obsidian.surface, in: Capsule())
            .overlay(
                Capsule().stroke(Obsidian.divider, lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("log-urge-button")
    }

    private var undoBanner: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                Text("已存入记录")
                    .font(.footnote)
                    .foregroundStyle(Obsidian.muted)
                Button("撤销") {
                    if case .success = store.undoRestart() {
                        statusMessage = ""
                    }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Obsidian.primary)
                .accessibilityIdentifier("undo-restart-button")
                Button("关闭") {
                    hideUndoHint = true
                }
                .font(.footnote)
                .foregroundStyle(Obsidian.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Obsidian.surface, in: Capsule())

            VStack(spacing: 8) {
                Text("已存入记录")
                    .font(.footnote)
                    .foregroundStyle(Obsidian.muted)
                HStack(spacing: 20) {
                    Button("撤销") {
                        if case .success = store.undoRestart() {
                            statusMessage = ""
                        }
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Obsidian.primary)
                    .accessibilityIdentifier("undo-restart-button")
                    Button("关闭") {
                        hideUndoHint = true
                    }
                    .font(.footnote)
                    .foregroundStyle(Obsidian.muted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Obsidian.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func insightsSection(insights: ReboundInsights) -> some View {
        let cells = buildInsightCells(insights: insights)
        return VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text("观察")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Obsidian.primary)
                    Spacer()
                    Text("基于本机记录汇总")
                        .font(.caption)
                        .foregroundStyle(Obsidian.muted)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("观察")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Obsidian.primary)
                    Text("基于本机记录汇总")
                        .font(.caption)
                        .foregroundStyle(Obsidian.muted)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                if cells.count >= 2 {
                    ViewThatFits(in: .horizontal) {
                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(), spacing: 12, alignment: .topLeading),
                                GridItem(.flexible(), spacing: 12, alignment: .topLeading)
                            ],
                            alignment: .leading,
                            spacing: 12
                        ) {
                            ForEach(cells) { cell in
                                insightCellView(cell)
                            }
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(cells) { cell in
                                insightCellView(cell)
                            }
                        }
                    }
                } else if let only = cells.first {
                    insightCellView(only)
                }

                if !insights.topTriggers.isEmpty {
                    Rectangle()
                        .fill(Obsidian.divider)
                        .frame(height: 0.5)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("高频触发")
                            .font(.caption)
                            .foregroundStyle(Obsidian.muted)
                        Text(
                            insights.topTriggers
                                .map { "\($0.tag) \($0.count)" }
                                .joined(separator: "  ·  ")
                        )
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(Obsidian.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 16)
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
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("insights-card")
    }

    private func buildInsightCells(insights: ReboundInsights) -> [InsightCell] {
        var cells: [InsightCell] = []
        if let average = insights.averageArchivedSeconds {
            cells.append(
                InsightCell(
                    label: "平均每轮",
                    value: ElapsedTime.shortSummary(totalSeconds: average)
                )
            )
        }
        if insights.urgeCount > 0 {
            cells.append(
                InsightCell(
                    label: "扛住冲动",
                    value: "\(insights.resistedCount) / \(insights.urgeCount) 次"
                )
            )
        }
        if let peak = insights.peakBucket {
            cells.append(
                InsightCell(
                    label: "高发时段",
                    value: "\(peak.bucket.rawValue) · \(peak.count) 次"
                )
            )
        }
        return cells
    }

    private func insightCellView(_ cell: InsightCell) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(cell.label)
                .font(.caption)
                .foregroundStyle(Obsidian.muted)
            Text(cell.value)
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(Obsidian.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func recordsSection(stats: TimerStatistics, now: Date, scrollInternally: Bool) -> some View {
        let items = timelineItems()
        return VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text("记录")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Obsidian.primary)
                    Spacer()
                    Text(recordsSummary(stats: stats))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Obsidian.secondary)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("记录")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Obsidian.primary)
                    Text(recordsSummary(stats: stats))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Obsidian.secondary)
                }
            }
            .accessibilityIdentifier("records-header")

            if !store.urgeEvents.isEmpty {
                filterBar
            }

            if items.isEmpty {
                Text(emptyRecordsText)
                    .font(.subheadline)
                    .foregroundStyle(Obsidian.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Obsidian.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Obsidian.divider, lineWidth: 0.5)
                    )
                    .accessibilityIdentifier("empty-records")
                if scrollInternally {
                    Spacer(minLength: 0)
                }
            } else if scrollInternally {
                ScrollView {
                    recordsListContent(items: items, now: now, lazy: true)
                }
                .scrollIndicators(.hidden)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Obsidian.surface)
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Obsidian.divider, lineWidth: 0.5)
                )
            } else {
                recordsListContent(items: items, now: now, lazy: false)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Obsidian.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Obsidian.divider, lineWidth: 0.5)
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: scrollInternally ? .infinity : nil, alignment: .topLeading)
    }

    @ViewBuilder
    private func recordsListContent(items: [TimelineItem], now: Date, lazy: Bool) -> some View {
        let lastID = items.last?.id
        if lazy {
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    timelineRowView(item, isLast: item.id == lastID, now: now)
                }
            }
        } else {
            VStack(spacing: 0) {
                ForEach(items) { item in
                    timelineRowView(item, isLast: item.id == lastID, now: now)
                }
            }
        }
    }

    @ViewBuilder
    private func timelineRowView(_ item: TimelineItem, isLast: Bool, now: Date) -> some View {
        switch item.kind {
        case .round(let number, let round):
            recordRow(round, number: number, now: now)
        case .urge(let event):
            urgeRow(event, now: now)
        }
        if !isLast {
            Rectangle()
                .fill(Obsidian.divider)
                .frame(height: 0.5)
                .padding(.leading, 16)
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            ForEach(RecordFilter.allCases) { option in
                let selected = filter == option
                Button {
                    filter = option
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
                .accessibilityIdentifier("filter-\(option.rawValue)")
            }
            Spacer(minLength: 0)
        }
    }

    private var emptyRecordsText: String {
        switch filter {
        case .all: return "暂无历史记录"
        case .rounds: return "暂无重开记录"
        case .urges: return "暂无冲动记录"
        }
    }

    private func timelineItems() -> [TimelineItem] {
        var result: [TimelineItem] = []
        if filter == .all || filter == .rounds {
            for (index, round) in store.archive.enumerated() {
                result.append(TimelineItem(sortDate: round.endedAt, kind: .round(number: index + 1, round: round)))
            }
        }
        if filter == .all || filter == .urges {
            for event in store.urgeEvents {
                result.append(TimelineItem(sortDate: event.occurredAt, kind: .urge(event)))
            }
        }
        return result.sorted { $0.sortDate > $1.sortDate }
    }

    private func recordsSummary(stats: TimerStatistics) -> String {
        let best = "最长 \(ElapsedTime.shortSummary(totalSeconds: stats.longestSeconds))"
        var parts = [best]
        if !store.archive.isEmpty {
            parts.append("重开 \(store.archive.count)")
        }
        if !store.urgeEvents.isEmpty {
            parts.append("冲动 \(store.urgeEvents.count)")
        }
        return parts.joined(separator: " · ")
    }

    private func recordRow(_ round: ArchivedRound, number: Int, now: Date) -> some View {
        let startText = ElapsedTime.shortTimestamp(round.startedAt, now: now)
        let endText = ElapsedTime.shortTimestamp(round.endedAt, now: now)
        let tags = round.triggers ?? []
        return Button {
            editingRound = round
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(ElapsedTime.recordDuration(totalSeconds: round.durationSeconds))
                        .font(.body.weight(.medium).monospacedDigit())
                        .foregroundStyle(Obsidian.primary)
                    if let intensity = round.intensity {
                        Text("强度 \(intensity)/5")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(Obsidian.accent.opacity(0.9))
                    }
                    Spacer(minLength: 8)
                    Text("#\(number)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Obsidian.muted)
                }
                Text("\(startText)  →  \(endText)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Obsidian.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if !tags.isEmpty {
                    tagChipsReadOnly(tags, tint: Obsidian.secondary)
                }
                if let note = round.note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(Obsidian.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                editingRound = round
            } label: {
                Label("复盘 / 编辑", systemImage: "square.and.pencil")
            }
            Button(role: .destructive) {
                roundPendingDelete = round
            } label: {
                Label("删除记录", systemImage: "trash")
            }
        }
        .accessibilityIdentifier("archived-round-\(number)")
    }

    private func urgeRow(_ event: UrgeEvent, now: Date) -> some View {
        let timeText = ElapsedTime.shortTimestamp(event.occurredAt, now: now)
        let dotColor = event.outcome == .resisted ? Obsidian.activeDot : Obsidian.accent
        return Button {
            editingUrge = event
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6, height: 6)
                    Text("冲动 · \(event.outcome.label)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Obsidian.primary)
                    Spacer(minLength: 8)
                    Text("强度 \(event.intensity)/5")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Obsidian.muted)
                }
                Text(timeText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Obsidian.muted)
                if !event.triggers.isEmpty {
                    tagChipsReadOnly(event.triggers, tint: Obsidian.secondary)
                }
                if let note = event.note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(Obsidian.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                editingUrge = event
            } label: {
                Label("编辑", systemImage: "square.and.pencil")
            }
            Button(role: .destructive) {
                urgePendingDelete = event
            } label: {
                Label("删除记录", systemImage: "trash")
            }
        }
        .accessibilityIdentifier("urge-event-\(event.id.uuidString)")
    }

    private func tagChipsReadOnly(_ tags: [String], tint: Color) -> some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(tags, id: \.self) { tag in
                Text(tag)
                    .font(.caption2)
                    .foregroundStyle(tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Obsidian.surfaceElevated, in: Capsule())
            }
        }
    }

    private var startEditorSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    DatePicker(
                        "日期和时间",
                        selection: $draftDate,
                        in: ...maxDraftDate,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .datePickerStyle(.graphical)
                    Stepper("秒：\(draftSecond)", value: $draftSecond, in: 0...59)
                        .foregroundStyle(Obsidian.primary)
                    Text("保存后将按这个开始时间重新计算当前时长。")
                        .font(.footnote)
                        .foregroundStyle(Obsidian.secondary)
                }
                .padding(20)
            }
            .background(Obsidian.background)
            .navigationTitle("修改开始时间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { editingStart = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { saveStart() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func openStartEditor() {
        maxDraftDate = Date()
        draftDate = min(store.currentStart, maxDraftDate)
        draftSecond = Calendar.current.component(.second, from: store.currentStart)
        editingStart = true
    }

    private func saveStart() {
        let now = Date()
        let calendar = Calendar.current
        var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: draftDate)
        parts.second = draftSecond
        let chosen = calendar.date(from: parts) ?? draftDate
        switch store.adjustStart(to: chosen, now: now) {
        case .success:
            statusMessage = ""
            editingStart = false
        case .refused(.futureStart):
            statusMessage = "开始时间不能晚于现在。"
            editingStart = false
        case .refused(_):
            statusMessage = "开始时间未能更新。"
            editingStart = false
        }
    }

    private func exportRecords() {
        do {
            let data = try store.exportData()
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("nf-records-\(formatter.string(from: Date())).json")
            try data.write(to: url, options: .atomic)
            exportItem = ExportFileItem(url: url)
        } catch {
            statusMessage = "导出失败，请稍后再试。"
        }
    }
}

private struct InsightCell: Identifiable {
    let label: String
    let value: String
    var id: String { label }
}

private struct RestartReviewSheet: View {
    let snapshot: ElapsedComponents
    let onConfirm: ([String], String?, Int?) -> Void
    let onCancel: () -> Void

    @State private var selectedTags: [String] = []
    @State private var intensity: Int? = nil
    @State private var note = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("当前进度（\(snapshot.spoken)）将存入记录，并从现在重新计时。下面复盘可全跳过，直接点「重新开始」。")
                        .font(.subheadline)
                        .foregroundStyle(Obsidian.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        onConfirm(selectedTags, note, intensity)
                    } label: {
                        Text("重新开始")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 48)
                            .background(Obsidian.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("confirm-restart-button")

                    Rectangle()
                        .fill(Obsidian.divider)
                        .frame(height: 0.5)

                    TriggerPickerSection(selectedTags: $selectedTags)
                    OptionalIntensitySection(intensity: $intensity)
                    NoteFieldSection(
                        title: "复盘一句话（可选）",
                        placeholder: "当时是什么场景触发的？",
                        text: $note
                    )
                }
                .padding(20)
            }
            .background(Obsidian.background)
            .navigationTitle("重新开始")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { onCancel() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }
}

private struct UrgeEditorSheet: View {
    let existing: UrgeEvent?
    let onSave: (UrgeOutcome, Int, [String], String?) -> Void
    let onDelete: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var outcome: UrgeOutcome
    @State private var intensity: Int
    @State private var selectedTags: [String]
    @State private var note: String

    init(
        existing: UrgeEvent?,
        onSave: @escaping (UrgeOutcome, Int, [String], String?) -> Void,
        onDelete: (() -> Void)?
    ) {
        self.existing = existing
        self.onSave = onSave
        self.onDelete = onDelete
        _outcome = State(initialValue: existing?.outcome ?? .resisted)
        _intensity = State(initialValue: existing?.intensity ?? 3)
        _selectedTags = State(initialValue: existing?.triggers ?? [])
        _note = State(initialValue: existing?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("结果")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Obsidian.secondary)
                        HStack(spacing: 10) {
                            ForEach(UrgeOutcome.allCases) { item in
                                let selected = outcome == item
                                let activeColor = item == .resisted ? Obsidian.activeDot : Obsidian.accent
                                Button {
                                    outcome = item
                                } label: {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(selected ? activeColor : Obsidian.muted.opacity(0.45))
                                            .frame(width: 7, height: 7)
                                        Text(item.label)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(selected ? Obsidian.primary : Obsidian.secondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .frame(minHeight: 42)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(selected ? Obsidian.surfaceElevated : Obsidian.surface)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(selected ? activeColor.opacity(0.6) : Obsidian.divider, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("urge-outcome-\(item.rawValue)")
                            }
                        }
                        Text(outcome == .resisted ? "只记录这次反扑，不会改动当前计时。" : "仅作观察记录；如需清零请回首页点「重新开始」。")
                            .font(.caption)
                            .foregroundStyle(Obsidian.muted)
                    }

                    RequiredIntensitySection(intensity: $intensity)
                    TriggerPickerSection(selectedTags: $selectedTags)
                    NoteFieldSection(
                        title: "一句话备注（可选）",
                        placeholder: outcome == .resisted ? "怎么扛住这波念头的？" : "当时发生了什么？",
                        text: $note
                    )

                    if let onDelete {
                        Button(role: .destructive) {
                            onDelete()
                        } label: {
                            Text("删除这条冲动记录")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Obsidian.accent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .background(Obsidian.background)
            .navigationTitle(existing == nil ? "记一次冲动" : "编辑冲动记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(outcome, intensity, selectedTags, note)
                    }
                    .accessibilityIdentifier("save-urge-button")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }
}

private struct RoundReviewSheet: View {
    let round: ArchivedRound
    let onSave: ([String], String?, Int?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTags: [String]
    @State private var intensity: Int?
    @State private var note: String

    init(round: ArchivedRound, onSave: @escaping ([String], String?, Int?) -> Void) {
        self.round = round
        self.onSave = onSave
        _selectedTags = State(initialValue: round.triggers ?? [])
        _intensity = State(initialValue: round.intensity)
        _note = State(initialValue: round.note ?? "")
    }

    var body: some View {
        let now = Date()
        let startText = ElapsedTime.shortTimestamp(round.startedAt, now: now)
        let endText = ElapsedTime.shortTimestamp(round.endedAt, now: now)
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ElapsedTime.recordDuration(totalSeconds: round.durationSeconds))
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Obsidian.primary)
                        Text("\(startText)  →  \(endText)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Obsidian.muted)
                        Text("仅保存标签、强度和备注，起止时间与时长不会被改动。")
                            .font(.caption)
                            .foregroundStyle(Obsidian.secondary)
                            .padding(.top, 2)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Obsidian.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Obsidian.divider, lineWidth: 0.5)
                    )

                    TriggerPickerSection(selectedTags: $selectedTags)
                    OptionalIntensitySection(intensity: $intensity)
                    NoteFieldSection(
                        title: "复盘一句话（可选）",
                        placeholder: "当时是什么场景触发的？",
                        text: $note
                    )
                }
                .padding(20)
            }
            .background(Obsidian.background)
            .navigationTitle("复盘记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(selectedTags, note, intensity)
                    }
                    .accessibilityIdentifier("save-round-review-button")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }
}

private struct TriggerPickerSection: View {
    @Binding var selectedTags: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("触发因素（可多选）")
                .font(.footnote.weight(.medium))
                .foregroundStyle(Obsidian.secondary)
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(TriggerTags.presets, id: \.self) { tag in
                    let isSelected = selectedTags.contains(tag)
                    Button {
                        if isSelected {
                            selectedTags.removeAll { $0 == tag }
                        } else {
                            selectedTags.append(tag)
                        }
                    } label: {
                        Text(tag)
                            .font(.subheadline)
                            .foregroundStyle(isSelected ? Obsidian.primary : Obsidian.secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                Capsule().fill(isSelected ? Obsidian.surfaceElevated : Obsidian.surface)
                            )
                            .overlay(
                                Capsule().stroke(
                                    isSelected ? Obsidian.primary.opacity(0.45) : Obsidian.divider,
                                    lineWidth: isSelected ? 1 : 0.75
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("trigger-tag-\(tag)")
                }
            }
        }
    }
}

private struct RequiredIntensitySection: View {
    @Binding var intensity: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("冲动强度")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Obsidian.secondary)
                Spacer()
                Text("\(intensity) / 5")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Obsidian.muted)
            }
            HStack(spacing: 8) {
                ForEach(1...5, id: \.self) { level in
                    let selected = intensity == level
                    Button {
                        intensity = level
                    } label: {
                        Text("\(level)")
                            .font(.subheadline.weight(.medium).monospacedDigit())
                            .foregroundStyle(selected ? Obsidian.primary : Obsidian.muted)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 40)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(selected ? Obsidian.surfaceElevated : Obsidian.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(selected ? Obsidian.primary.opacity(0.45) : Obsidian.divider, lineWidth: 0.8)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct OptionalIntensitySection: View {
    @Binding var intensity: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("当时冲动强度（可选）")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Obsidian.secondary)
                Spacer()
                if let intensity {
                    Text("\(intensity) / 5")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Obsidian.muted)
                }
            }
            HStack(spacing: 8) {
                ForEach(1...5, id: \.self) { level in
                    let selected = intensity == level
                    Button {
                        intensity = selected ? nil : level
                    } label: {
                        Text("\(level)")
                            .font(.subheadline.weight(.medium).monospacedDigit())
                            .foregroundStyle(selected ? Obsidian.primary : Obsidian.muted)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 40)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(selected ? Obsidian.surfaceElevated : Obsidian.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(selected ? Obsidian.primary.opacity(0.45) : Obsidian.divider, lineWidth: 0.8)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct NoteFieldSection: View {
    let title: String
    let placeholder: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Obsidian.secondary)
            TextField(placeholder, text: $text, axis: .vertical)
                .lineLimit(2...4)
                .font(.subheadline)
                .foregroundStyle(Obsidian.primary)
                .padding(12)
                .background(Obsidian.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Obsidian.divider, lineWidth: 0.75)
                )
                .accessibilityIdentifier("note-text-field")
        }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentY += rowHeight + lineSpacing
                currentX = 0
                rowHeight = 0
            }
            usedWidth = max(usedWidth, currentX + size.width)
            rowHeight = max(rowHeight, size.height)
            currentX += size.width + spacing
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : usedWidth, height: currentY + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentY += rowHeight + lineSpacing
                currentX = bounds.minX
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                proposal: ProposedViewSize(size)
            )
            rowHeight = max(rowHeight, size.height)
            currentX += size.width + spacing
        }
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
