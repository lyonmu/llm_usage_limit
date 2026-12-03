import SwiftUI
import UsageCore

struct SettingsView: View {
    @ObservedObject var store: UsageStore
    let focus: CredentialKind?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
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

            CredentialEditor(store: store, kind: .go, shouldFocus: focus == .go)
            CredentialEditor(store: store, kind: .console, shouldFocus: focus == .console)
        }
        .padding(18)
        .frame(width: 446)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct CredentialEditor: View {
    @ObservedObject var store: UsageStore
    let kind: CredentialKind
    let shouldFocus: Bool
    @State private var candidate = ""
    @State private var failure: UsageFailure?
    @State private var showRemoval = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(kind.title).font(.callout.weight(.semibold))
                Spacer()
                if store.hasCredential(kind) {
                    Text("已保存到钥匙串").font(.caption).foregroundStyle(.secondary)
                    Button("移除", role: .destructive) { showRemoval = true }
                        .buttonStyle(.borderless)
                        .disabled(store.validating != nil)
                } else if kind == .console && store.hasCredential(.go) && store.credentialFailure(kind) == nil {
                    Text("复用 Go Key").font(.caption).foregroundStyle(.secondary)
                }
            }

            HStack {
                SecureField(kind.title, text: $candidate)
                    .focused($focused)
                    .onSubmit(validate)
                    .disabled(store.validating != nil)
                if store.validating == kind {
                    ProgressView().controlSize(.small).accessibilityLabel("正在验证")
                }
                Button("验证并保存", action: validate)
                    .disabled(!canSave)
            }

            if let failure = failure ?? store.credentialFailure(kind) {
                Text(failure.message(for: kind == .go ? .quotas : .models))
                    .font(.caption)
                    .foregroundStyle(Palette.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { if shouldFocus { focused = true } }
        .alert("移除已保存的 API Key？", isPresented: $showRemoval) {
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { remove() }
        }
    }

    private var canSave: Bool {
        store.validating == nil && !candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func validate() {
        guard canSave else { return }
        let key = candidate
        failure = nil
        Task {
            do {
                try await store.saveCredential(key, for: kind)
                candidate = ""
            } catch {
                failure = UsageFailure.classify(error)
            }
        }
    }

    private func remove() {
        do {
            try store.removeCredential(kind)
            candidate = ""
            failure = nil
        } catch {
            failure = UsageFailure.classify(error)
        }
    }
}
