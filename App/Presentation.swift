import AppKit
import SwiftUI
import UsageCore

enum Palette {
    static let green = adaptive(light: (0.14, 0.46, 0.33), dark: (0.42, 0.82, 0.61))
    static let amber = adaptive(light: (0.58, 0.33, 0.08), dark: (1.00, 0.73, 0.36))
    static let red = adaptive(light: (0.69, 0.20, 0.23), dark: (1.00, 0.54, 0.55))
    static let card = adaptive(light: (0.96, 0.98, 0.97), dark: (0.16, 0.19, 0.18))

    private static func adaptive(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        })
    }
}

extension UsageTab {
    var title: String {
        switch self {
        case .quotas: String(localized: "订阅额度")
        case .models: String(localized: "今日模型")
        }
    }
}

extension CredentialKind {
    var title: String {
        switch self {
        case .go: String(localized: "OpenCode Go API Key")
        case .console: String(localized: "Console 统计 Key")
        }
    }
}

extension RefreshInterval {
    var title: String {
        switch self {
        case .hourly: String(localized: "每小时")
        case .daily: String(localized: "每天")
        case .weekly: String(localized: "每周")
        }
    }
}

extension QuotaPeriod {
    var title: String {
        switch self {
        case .rolling: String(localized: "5 小时窗口")
        case .weekly: String(localized: "每周额度")
        case .monthly: String(localized: "每月额度")
        }
    }
}

extension UsageFailure {
    func message(for tab: UsageTab) -> String {
        switch self {
        case .invalidKey:
            String(localized: "API Key 无效或已过期，请检查配置。")
        case .forbidden:
            tab == .models
                ? String(localized: "需要用量读取权限（Usage: Read）。")
                : String(localized: "此 Key 无权查询订阅额度，请检查 Go 订阅资格。")
        case let .rateLimited(retryAt):
            if let retryAt, retryAt > Date() {
                String(localized: "请求过于频繁，请在 \(retryAt.formatted(date: .abbreviated, time: .shortened)) 后重试。")
            } else {
                String(localized: "请求过于频繁，请稍后重试。")
            }
        case .invalidResponse:
            String(localized: "无法读取 OpenCode 的响应，请稍后重试。")
        case .offline:
            String(localized: "网络连接不可用。")
        case .timeout:
            String(localized: "请求超时。")
        case .http(503):
            String(localized: "用量服务暂时不可用。")
        case let .http(code):
            String(localized: "OpenCode 返回 HTTP \(code)。")
        case .network:
            String(localized: "无法连接 OpenCode。")
        case .keychain:
            String(localized: "无法访问钥匙串。请检查钥匙串权限或重新配置 Key。")
        }
    }
}

struct PanelIconButton: View {
    let symbol: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 26, height: 24)
        }
        .buttonStyle(.bordered)
        .help(title)
        .accessibilityLabel(title)
    }
}
