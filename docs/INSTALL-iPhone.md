# 免费 Personal Team 真机安装指南（iOS 26+）

本文面向使用免费 Apple ID（Personal Team）通过 Xcode 直接在 iPhone 上安装「余白」的场景，无需付费 Apple Developer Program，也无付费 Capability 依赖（iCloud 默认关闭）。如将来使用付费账号分发，改看 [TestFlight 指南](TESTFLIGHT.md)。

## 环境要求

- **iPhone**：iOS 26 及以上
- **Mac**：macOS + Xcode 26（或更新版本，已安装 iOS 26 SDK）
- **账号**：任意免费 Apple ID（Personal Team）
- **工程入口**：根目录 `Yubai.xcodeproj`，共享 scheme 为 `Yubai`（Apple 平台无外部 Swift Package 或 CocoaPods 依赖）

## 安装步骤

1. **连接设备并启用开发者模式**
   用数据线连接 Mac 与 iPhone，在 iPhone 上确认信任此电脑。如尚未开启开发者模式，前往 iPhone「设置 → 隐私与安全 → 开发者模式」按系统提示开启并重启。

2. **在 Xcode 中配置本机签名**
   打开 `Yubai.xcodeproj` 并在 *Xcode → Settings → Accounts* 登录自己的 Apple ID，分别为 **Yubai**（`app.yubai.personal`）与 **YubaiWidgets**（`app.yubai.personal.widgets`）两个 target 的 **Signing & Capabilities** 选择同一个 Personal Team，保持 **Automatically manage signing**。切勿将个人 Team ID 或本地 `Yubai.xcodeproj` 签名改动提交到仓库。

3. **确认免费团队能力配置（默认即兼容）**
   - 无需创建 `Config/Local.xcconfig` 即可直接构建；默认 `YUBAI_ICLOUD = NO`，不引入付费 iCloud Capability。
   - 若本机已存在 `Config/Local.xcconfig`（已被 Git 忽略），保持 `YUBAI_ICLOUD = NO`，并移除可能残留的付费团队 `DEVELOPMENT_TEAM` 赋值。
   - App Group 默认开启（`YUBAI_APP_GROUP = YES`，免费 Personal Team 支持，关联 `group.app.yubai.personal`）。若自动注册或签名失败，从 `Config/Local.xcconfig.example` 复制生成 `Config/Local.xcconfig` 并写入 `YUBAI_APP_GROUP = NO` 后重新构建，小组件会自动回退为快捷入口按钮（详见 [本机签名、App Group 与版本](DEVELOPMENT.md#本机签名app-group-与版本)）。

4. **构建并安装**
   在 Xcode 工具栏选择已连接的 iPhone、scheme 选 **Yubai**，点击 **Run** 安装。日常真机使用建议在 *Product → Scheme → Edit Scheme → Run → Build Configuration* 中切到 **Release**（Debug 运行会明显偏慢）。

5. **首次启动信任开发者**
   安装后首次打开如提示「不受信任的开发者」，前往 iPhone「设置 → 通用 → VPN 与设备管理」信任当前开发者 App 并完成联网验证（若蜂窝网络下长时间无响应，可切换至 Wi-Fi 重试），完成后即可打开「余白」。

## 续签与数据安全

- **7 天有效期**：免费 Personal Team 的描述文件有效期通常为 7 天，到期后重新连接 Mac 并用 Xcode 以同一 Bundle ID 覆盖安装即可续签（[Apple 开发者账户说明](https://developer.apple.com/help/account/basics/about-your-developer-account/)）。
- **不要为了续签先卸载应用**：卸载会清除本机账本。每次续签或切换至付费团队 / [TestFlight](TESTFLIGHT.md) 前，先在「余白 → 设置 → 备份与恢复」导出一份加密备份。
