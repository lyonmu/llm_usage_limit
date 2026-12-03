import AppKit
import SwiftUI
import UsageCore

struct UsagePanel: View {
    @ObservedObject var store: UsageStore
    var openSettings: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let state = store.feed(store.tab)
            VStack(spacing: 12) {
                header(at: timeline.date, state: state)
                tabBar

                VStack(spacing: 0) {
                    content(at: timeline.date)
                }
                .frame(maxWidth: .infinity)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.outline)
                }

                if let failure = state.failure, state.snapshot != nil, !state.isLoading {
                    Text("数据可能已过期。\(failure.message(for: store.tab))")
                        .font(.caption)
                        .foregroundStyle(Palette.amber)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if settingsAction(for: failure) {
                        configurationButton()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                footer(state)
            }
            .foregroundStyle(Palette.text)
            .padding(14)
            .frame(width: 374)
            .background(Palette.panel)
        }
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(UsageTab.allCases, id: \.self) { tab in
                let selected = tab == store.tab
                Button {
                    store.select(tab)
                } label: {
                    Text(tab.title)
                        .font(.callout.weight(selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Palette.green : Palette.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(selected ? Palette.card : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Palette.tabTrack, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("用量视图")
    }

    private func header(at date: Date, state: UsageFeed) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.green)
                .frame(width: 32, height: 32)
                .background(Palette.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            Text("OpenCode 用量").font(.headline)
            Spacer()
            PanelIconButton(symbol: "arrow.clockwise", title: String(localized: "立即刷新")) {
                store.refresh(store.tab)
            }
            .disabled(store.apiKey == nil || state.isLoading || isCoolingDown(state, at: date))
            PanelIconButton(symbol: "gearshape", title: String(localized: "设置")) {
                openSettings()
            }
        }
        .controlSize(.small)
    }

    @ViewBuilder
    private func content(at date: Date) -> some View {
        let state = store.feed(store.tab)
        switch state.snapshot {
        case let .quotas(snapshot):
            ForEach(QuotaPeriod.allCases, id: \.self) { period in
                if period != .rolling { Divider().padding(.horizontal, 12) }
                QuotaRow(period: period, value: snapshot[period], date: date)
            }
        case let .models(snapshot):
            if snapshot.leaders.isEmpty {
                statusCard(String(localized: "今日暂无模型用量"), symbol: "chart.bar")
            } else {
                ModelCard(snapshot: snapshot, date: date)
            }
        case nil:
            if state.isLoading {
                statusCard(String(localized: "正在刷新…"))
            } else if let failure = state.failure ?? store.credentialFailure {
                statusCard(failure.message(for: store.tab), symbol: "exclamationmark.circle")
                if settingsAction(for: failure) { configurationButton().padding(.bottom, 14) }
            } else if store.apiKey == nil {
                statusCard(String(localized: "配置 API Key 后即可查询。"), symbol: "key")
                configurationButton().padding(.bottom, 14)
            } else {
                statusCard(String(localized: "今日尚未刷新"), symbol: "clock")
            }
        }
    }

    private func configurationButton() -> some View {
        Button("配置 API Key", action: openSettings)
    }

    private func statusCard(_ text: String, symbol: String? = nil) -> some View {
        HStack(spacing: 8) {
            if let symbol {
                Image(systemName: symbol).accessibilityHidden(true)
            } else {
                ProgressView().controlSize(.small).accessibilityHidden(true)
            }
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .foregroundStyle(Palette.secondaryText)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 64)
    }

    private func settingsAction(for failure: UsageFailure) -> Bool {
        failure.blocksAutomaticRequests
    }

    private func isCoolingDown(_ state: UsageFeed, at date: Date) -> Bool {
        if case let .rateLimited(retryAt) = state.failure, let retryAt { return retryAt > date }
        return false
    }

    private func footer(_ state: UsageFeed) -> some View {
        HStack(spacing: 6) {
            if state.isLoading && state.snapshot != nil {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text("正在刷新…")
            } else if let updated = state.updatedAt {
                Image(systemName: "clock").accessibilityHidden(true)
                Text("最近更新 \(updated.formatted(date: .omitted, time: .shortened))")
                    .help(updated.formatted(date: .abbreviated, time: .shortened))
                    .monospacedDigit()
            }
            Spacer()
            Button("退出") { NSApp.terminate(nil) }
                .buttonStyle(.borderless)
                .foregroundStyle(Palette.text)
        }
        .font(.caption)
        .foregroundStyle(Palette.secondaryText)
    }
}

private struct QuotaRow: View {
    let period: QuotaPeriod
    let value: Quota
    let date: Date

    private var color: Color {
        if value.reachedLimit { return Palette.red }
        return value.percent >= 80 ? Palette.amber : Palette.green
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Text(period.title).font(.callout.weight(.semibold))
                Text("已用 \(value.percent)%")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(color)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(color.opacity(0.14), in: Capsule())
                Spacer(minLength: 5)
                Text(resetDescription)
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .monospacedDigit()
                    .help(value.resetsAt.formatted(date: .abbreviated, time: .shortened))
            }
            GeometryReader { metrics in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.tabTrack)
                    Capsule().fill(color)
                        .frame(width: metrics.size.width * CGFloat(value.percent) / 100)
                }
            }
            .frame(height: 5)
            .accessibilityHidden(true)
            if value.reachedLimit || value.percent >= 80 {
                Text(value.reachedLimit ? String(localized: "已达上限") : String(localized: "接近上限"))
                    .font(.caption2)
                    .foregroundStyle(color)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private var resetDescription: String {
        let seconds = value.resetsAt.timeIntervalSince(date)
        guard seconds > 0 else { return String(localized: "等待更新") }
        guard seconds >= 60 else { return String(localized: "1 分钟内重置") }
        let hours = Int(seconds / 3_600)
        let minutes = Int(seconds / 60) % 60
        if hours >= 24 { return String(localized: "\(hours / 24) 天 \(hours % 24) 小时后重置") }
        if hours > 0 { return String(localized: "\(hours) 小时 \(minutes) 分钟后重置") }
        return String(localized: "\(minutes) 分钟后重置")
    }
}

private struct ModelCard: View {
    let snapshot: ModelDay
    let date: Date

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("工作区 · UTC 日")
                    .help(String(localized: "统计日 \(snapshot.day)。下次切日 \(UTCDay.nextStart(after: date).formatted(date: .abbreviated, time: .shortened))（本地时间）。"))
                Spacer()
                Text("请求占比")
            }
            .font(.caption)
            .foregroundStyle(Palette.secondaryText)
            .padding(.horizontal, 11)
            .padding(.top, 9)
            .padding(.bottom, 3)

            ForEach(Array(snapshot.leaders.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Divider().padding(.horizontal, 12) }
                row(item, at: index + 1)
            }
        }
    }

    private func row(_ item: ModelUsage, at rank: Int) -> some View {
        let name = snapshot.leaders.filter { $0.displayName == item.displayName }.count > 1
            ? "\(item.displayName) (\(item.id.provider))" : item.displayName
        let tokenCount = item.tokens.formatted(.number.notation(.compactName)
            .precision(.fractionLength(0...1)).locale(Locale(identifier: "en_US")))
        let share = snapshot.share(of: item).formatted(.percent.precision(.fractionLength(0...1)))
        return HStack(spacing: 8) {
            Text(rank.formatted())
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.green)
                .frame(width: 25, height: 25)
                .background(Palette.green.opacity(0.13), in: RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .help(name)
                Text("\(item.requests) 次请求 · \(tokenCount) Token")
                    .font(.caption)
                    .foregroundStyle(Palette.secondaryText)
                    .monospacedDigit()
                    .help(String(localized: "输入与输出合计 \(item.tokens) Token"))
            }
            Spacer(minLength: 5)
            Text(share).font(.callout.weight(.semibold)).monospacedDigit()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }
}
