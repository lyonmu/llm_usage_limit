import SwiftUI
import UsageCore

struct SettingsView: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Label("菜单栏显示", systemImage: "gauge")
                    .font(.headline)
                Text("选择菜单栏百分比取自哪一档额度。选择后立即生效。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("菜单栏显示", selection: Binding(get: { store.menuBarPeriod }, set: store.setMenuBarPeriod)) {
                    ForEach(QuotaPeriod.allCases, id: \.self) { period in
                        Text(period.title).tag(period)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Label("自动请求间隔", systemImage: "clock.arrow.circlepath")
                    .font(.headline)
                Text("应用于订阅额度与今日模型。选择后立即生效，也可在面板手动刷新。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("自动请求间隔", selection: Binding(get: { store.interval }, set: store.setInterval)) {
                    ForEach(RefreshInterval.allCases, id: \.self) { interval in
                        Text(interval.title).tag(interval)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Divider()

            HStack {
                Label("API Key", systemImage: "key").font(.headline)
                Spacer()
                Link("获取 API Key", destination: URL(string: "https://opencode.ai/console")!)
            }

            CredentialEditor(store: store)
        }
        .padding(18)
        .frame(width: 446)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct CredentialEditor: View {
    private enum Field: Hashable {
        case masked, plain
    }

    @ObservedObject var store: UsageStore
    @State private var draft: String
    @State private var revealed = false
    @State private var failure: UsageFailure?
    @State private var showRemoval = false
    @FocusState private var focused: Field?

    init(store: UsageStore) {
        self.store = store
        _draft = State(initialValue: store.apiKey ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("同一个 Key 用于订阅额度与今日模型。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if store.apiKey != nil {
                    Button("移除", role: .destructive) { showRemoval = true }
                        .buttonStyle(.borderless)
                        .disabled(store.isValidating)
                }
            }

            HStack(spacing: 8) {
                Group {
                    if revealed {
                        TextField("OpenCode API Key", text: $draft)
                            .focused($focused, equals: .plain)
                    } else {
                        SecureField("OpenCode API Key", text: $draft)
                            .focused($focused, equals: .masked)
                    }
                }
                .textFieldStyle(.roundedBorder)
                .onSubmit(validate)
                .disabled(store.isValidating)

                PanelIconButton(
                    symbol: revealed ? "eye.slash" : "eye",
                    title: revealed ? String(localized: "隐藏 API Key") : String(localized: "显示 API Key")
                ) {
                    revealed.toggle()
                    focused = revealed ? .plain : .masked
                }

                if store.isValidating {
                    ProgressView().controlSize(.small).accessibilityLabel("正在验证")
                }
                Button(store.apiKey == nil ? String(localized: "验证并保存") : String(localized: "保存修改"),
                       action: validate)
                    .disabled(!canSave)
            }

            if let failure = failure ?? store.credentialFailure {
                Text(failure.message(for: .quotas))
                    .font(.caption)
                    .foregroundStyle(Palette.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else if store.apiKey != nil && !canSave && !store.isValidating {
                Text("已保存到本机")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear { focused = .masked }
        .alert("移除已保存的 API Key？", isPresented: $showRemoval) {
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { remove() }
        }
    }

    private var canSave: Bool {
        let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !store.isValidating && !value.isEmpty && value != store.apiKey
    }

    private func validate() {
        guard canSave else { return }
        let key = draft
        failure = nil
        Task {
            do {
                try await store.saveCredential(key)
                draft = store.apiKey ?? ""
                revealed = false
                focused = .masked
            } catch {
                failure = UsageFailure.classify(error)
            }
        }
    }

    private func remove() {
        do {
            try store.removeCredential()
            draft = ""
            revealed = false
            focused = .masked
            failure = nil
        } catch {
            failure = UsageFailure.classify(error)
        }
    }
}
