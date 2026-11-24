import SwiftUI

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

struct HomeView: View {
    @ObservedObject var store: TimerStore

    @State private var confirmingRestart = false
    @State private var confirmingErase = false
    @State private var roundPendingDelete: ArchivedRound?
    @State private var confirmSnapshot = ElapsedComponents(
        days: 0, hours: 0, minutes: 0, seconds: 0, totalSeconds: 0, clockBehind: false
    )
    @State private var editingStart = false
    @State private var draftDate = Date()
    @State private var maxDraftDate = Date()
    @State private var draftSecond = 0
    @State private var statusMessage = ""
    @State private var hideUndoHint = false

    var body: some View {
        ZStack {
            Obsidian.background.ignoresSafeArea()
            TimelineView(SecondSchedule()) { context in
                let _ = context.date
                let now = Date()
                let components = store.components(at: now)
                let stats = store.statistics(at: now)
                ScrollView {
                    VStack(spacing: 0) {
                        topBar
                        heroSection(components: components, now: now)
                            .padding(.top, 28)
                            .padding(.bottom, 32)
                        Rectangle()
                            .fill(Obsidian.divider)
                            .frame(height: 0.5)
                        recordsSection(stats: stats, now: now)
                            .padding(.top, 24)
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .padding(.bottom, 36)
                }
                .scrollIndicators(.hidden)
            }
        }
        .alert("重新开始", isPresented: $confirmingRestart) {
            Button("取消", role: .cancel) {}
            Button("重新开始", role: .destructive) {
                switch store.restart(at: Date()) {
                case .success:
                    hideUndoHint = false
                    statusMessage = ""
                case .refused(.clockBehind):
                    statusMessage = "系统时间早于开始时间，请先校正时间。"
                case .refused(_):
                    statusMessage = "这次没能重新开始。"
                }
            }
        } message: {
            Text("当前进度（\(confirmSnapshot.spoken)）将存入记录，并从现在重新计时。")
        }
        .alert("清除全部记录", isPresented: $confirmingErase) {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) {
                store.eraseAll(at: Date())
                hideUndoHint = true
                statusMessage = ""
            }
        } message: {
            Text("所有历史记录都会删除且无法恢复，计时将从现在重新开始。")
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
        .sheet(isPresented: $editingStart) {
            startEditorSheet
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

            Button {
                confirmSnapshot = store.components(at: Date())
                confirmingRestart = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Obsidian.accent)
                    Text("重新开始")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Obsidian.primary)
                }
                .padding(.horizontal, 28)
                .frame(minHeight: 44)
                .background(Obsidian.surfaceElevated, in: Capsule())
                .overlay(
                    Capsule().stroke(Obsidian.divider, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .padding(.top, 10)
            .accessibilityIdentifier("restart-button")

            if store.undo != nil && !hideUndoHint {
                undoBanner
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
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

    private func recordsSection(stats: TimerStatistics, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 14) {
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

            if store.archive.isEmpty {
                Text("暂无历史记录")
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
            } else {
                let items = store.archive.enumerated().reversed().map {
                    NumberedRound(number: $0.offset + 1, round: $0.element)
                }
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        recordRow(item.round, number: item.number, now: now)
                        if item.id != items.last?.id {
                            Rectangle()
                                .fill(Obsidian.divider)
                                .frame(height: 0.5)
                                .padding(.leading, 16)
                        }
                    }
                }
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func recordsSummary(stats: TimerStatistics) -> String {
        let best = "最长 \(ElapsedTime.shortSummary(totalSeconds: stats.longestSeconds))"
        if store.archive.isEmpty {
            return best
        }
        return "\(best) · 共 \(store.archive.count) 次"
    }

    private func recordRow(_ round: ArchivedRound, number: Int, now: Date) -> some View {
        let startText = ElapsedTime.shortTimestamp(round.startedAt, now: now)
        let endText = ElapsedTime.shortTimestamp(round.endedAt, now: now)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(ElapsedTime.recordDuration(totalSeconds: round.durationSeconds))
                    .font(.body.weight(.medium).monospacedDigit())
                    .foregroundStyle(Obsidian.primary)
                Spacer(minLength: 8)
                Text("#\(number)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Obsidian.muted)
            }
            Text("\(startText)  →  \(endText)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Obsidian.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .contextMenu {
            Button(role: .destructive) {
                roundPendingDelete = round
            } label: {
                Label("删除记录", systemImage: "trash")
            }
        }
        .accessibilityIdentifier("archived-round-\(number)")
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
}

private struct NumberedRound: Identifiable {
    let number: Int
    let round: ArchivedRound

    var id: UUID { round.id }
}

