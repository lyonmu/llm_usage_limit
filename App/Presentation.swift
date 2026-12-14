import AppKit
import SwiftUI
import UsageCore

enum Palette {
    static let green = adaptive(light: (0.14, 0.46, 0.33), dark: (0.42, 0.82, 0.61))
    static let amber = adaptive(light: (0.58, 0.33, 0.08), dark: (1.00, 0.73, 0.36))
    static let red = adaptive(light: (0.69, 0.20, 0.23), dark: (1.00, 0.54, 0.55))
    static let panel = adaptive(light: (0.96, 0.98, 0.97), dark: (0.10, 0.13, 0.12))
    static let card = adaptive(light: (1.00, 1.00, 1.00), dark: (0.16, 0.19, 0.18))
    static let tabTrack = adaptive(light: (0.90, 0.94, 0.92), dark: (0.20, 0.24, 0.22))
    static let outline = adaptive(light: (0.86, 0.90, 0.88), dark: (0.27, 0.32, 0.30))
    static let text = adaptive(light: (0.10, 0.16, 0.14), dark: (0.91, 0.95, 0.93))
    static let secondaryText = adaptive(light: (0.30, 0.37, 0.34), dark: (0.69, 0.76, 0.72))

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

    /// 菜单栏标题使用的紧凑周期标识。
    var shortLabel: String {
        switch self {
        case .rolling: "5h"
        case .weekly: "1w"
        case .monthly: "1m"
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
                ? String(localized: "当前 API Key 缺少用量读取权限（Usage: Read）。")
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
        case .credentialStorage:
            String(localized: "无法读取或保存本机 API Key，请检查文件权限。")
        case .validationInProgress:
            String(localized: "正在验证 API Key，请稍候。")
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
