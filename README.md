# OpenCode 用量

在 macOS 菜单栏查看 OpenCode Go 订阅额度和工作区模型用量。采用 Swift、SwiftUI 和 AppKit，支持 **Apple Silicon（arm64）和 macOS 12.0 Monterey 或更新版本**。

- **订阅额度**显示 5 小时、每周、每月的已用比例和重置倒计时。菜单栏显示所选周期的周期标识（`5h`、`1w`、`1m`）和已用比例。
- **今日模型**显示工作区当天请求数最高的 3 个模型，以及它们的请求数、输入与输出 Token 合计和请求占比。占比以当天工作区全部模型请求为分母，统计日按 UTC 划分，在北京时间 08:00 切换。
- **菜单栏显示**可选 5 小时窗口、每周额度或每月额度，默认 5 小时窗口。
- **自动请求间隔**可选每小时、每天或每周，默认每小时。订阅额度在后台更新，模型用量在标签可见时更新。也可以手动刷新当前标签。

## 软件截图

截图中的用量为示例数据。

| 订阅额度 | 今日模型 |
| --- | --- |
| <img src="docs/screenshots/subscription.png" alt="订阅额度面板，显示 5 小时、每周和每月的已用比例与重置倒计时" width="374"> | <img src="docs/screenshots/models.png" alt="今日模型面板，显示请求量排名前三的模型及占比" width="374"> |

**设置**

<img src="docs/screenshots/settings.png" alt="设置窗口，显示自动请求间隔和隐藏的示例 API Key" width="446">

## 构建 DMG

在 Apple Silicon Mac 上安装并选中具备 Swift 6 的完整 Xcode，然后在仓库根目录运行。

```sh
make build
```

产物是 `build/OpenCodeUsage-<版本>-arm64.dmg`，旁边有同名的 `.sha256` 校验文件。构建会校验架构、最低系统版本、应用签名和镜像完整性。应用使用 ad-hoc 签名，构建无需开发者账号、Developer ID 证书或 Apple 公证。

## 安装与首次打开

1. 打开 DMG，把 `OpenCodeUsage.app` 拖到「应用程序」，再从「应用程序」打开。
2. 如果系统提示无法验证开发者，在 macOS 12 打开「系统偏好设置 → 安全性与隐私 → 通用」，在 macOS 13 或更新版本打开「系统设置 → 隐私与安全性」。点「仍要打开」并按提示确认。受组织策略管理的 Mac 可能限制手动放行。 [Apple 首次打开说明](https://support.apple.com/zh-cn/102445)
3. 点击顶部菜单栏的用量图标。打开「设置」或使用面板上的配置入口输入 API Key。

升级时先退出旧版，再替换「应用程序」中的 App。新版本可能需要重新放行。

## 配置 API Key

在设置中输入一个 **OpenCode API Key**，点击「验证并保存」。订阅额度和今日模型共用这个 Key，各自要求 Go 订阅资格或 Console 的 `Usage: Read` 权限。只有一个接口可用时，另一个标签会显示权限提示，可用的标签继续使用。 [OpenCode Go 用量接口](https://opencode.ai/docs/console/go/#usage) · [Console 用量导出权限](https://opencode.ai/docs/console/api/usage-export/#authentication)

字段默认隐藏 Key，点击眼睛图标可查看明文。可直接编辑并点「保存修改」，也可移除已保存的 Key。至少一个接口验证成功后才替换原 Key。

Key 以当前账户专用权限保存在 `~/Library/Application Support/OpenCodeUsage/api-key`（本地未加密文件）。从使用钥匙串的旧版本升级后，需要重新输入一次 Key。

## 开发与测试

```sh
make test
```

用 `OpenCodeUsage.xcodeproj` 打开应用工程。核心用量逻辑由本地 Swift Package 管理，测试使用脱敏样本与模拟客户端。`make clean` 清理本地构建产物。
