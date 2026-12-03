# OpenCode 用量

在 macOS 菜单栏查看 OpenCode Go 订阅额度和工作区模型用量。采用 Swift、SwiftUI 和 AppKit，支持 **Apple Silicon（arm64）和 macOS 12.0 Monterey 或更新版本**。

- **订阅额度**显示 5 小时、每周、每月的已用比例和重置倒计时。菜单栏数字取三档的最大值。
- **今日模型**显示工作区当天请求数最高的 3 个模型，以及它们的请求数、输入与输出 Token 合计和请求占比。占比以当天工作区全部模型请求为分母，统计日按 UTC 划分，在北京时间 08:00 切换。
- **自动请求间隔**可选每小时、每天或每周，默认每小时。订阅额度在后台更新，模型用量在标签可见时更新。也可以手动刷新当前标签。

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

升级时先退出旧版，再替换「应用程序」中的 App。新版本可能需要重新放行或允许访问原有钥匙串条目。

## 配置 API Key

| 设置项 | 用途 |
| --- | --- |
| OpenCode Go API Key | 查询 5 小时、每周和每月订阅额度 |
| Console 统计 Key | 查询工作区今日模型用量。可复用具备权限的 Go Key；也可单独配置带 `Usage: Read` 的所有者、管理员或服务账号 Key |

在设置中点击「验证并保存」。验证成功后，Key 保存到本机钥匙串。若模型页提示需要读取权限，可以设置独立的统计 Key。 [OpenCode Go 用量接口](https://opencode.ai/docs/console/go/#usage) · [Console 用量导出权限](https://opencode.ai/docs/console/api/usage-export/#authentication)

## 开发与测试

```sh
make test
```

用 `OpenCodeUsage.xcodeproj` 打开应用工程。核心用量逻辑由本地 Swift Package 管理，测试使用脱敏样本与模拟客户端。`make clean` 清理本地构建产物。
