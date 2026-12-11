# Design tokens 与快照管线

[design-tokens.json](../design-tokens.json) 是语义色板、字体阶梯、间距、圆角、尺寸、阴影、图标路径与四组物理弹簧的唯一真源。Python 标准库生成器保留 JSON 顺序，输出 `Sources/YubaiDesignSystem/Tokens/DSTheme.swift` 与 `DSMotion.swift`（全部 `public`）。模块边界、组件地图与动效速查见 [DESIGN.md](../DESIGN.md) 和 [Sources/YubaiDesignSystem/AGENTS.md](../Sources/YubaiDesignSystem/AGENTS.md)。

## 生成与检查

```sh
python3 scripts/generate-design-tokens.py          # 从 design-tokens.json 重新生成 Swift token
python3 scripts/generate-design-tokens.py --check  # 只读校验生成物未过期
python3 scripts/generate-project.py                # 同步 Xcode 工程
python3 scripts/ui_consistency.py --self-test      # 列表行弹层、裸色/.cornerRadius、旧词、防泄密与 token 同步
python3 -m unittest discover -s scripts/tests      # 校验生成器、工程稳定性、文档守卫与快照检查脚本
```

`--check` 仅在内存中生成并逐字比对，过期时输出 unified diff 并返回 1。

`SnapshotTesting` 精确固定 `1.19.6`，只链接 hosted `YubaiDesignSystemTests`；该测试目标不重复链接 `YubaiDesignSystem`，而是复用宿主 App 中的模块（避免 Xcode 拆出带第二份 `YubaiCore` 的动态框架）。根 `Package.resolved` 不引入 `SnapshotTesting`。

## 使用约定

- 业务界面延续现有 `DS.*` 组件与 `DSIconView`（Remix Icon 4.9.1 与余白自绘 24 网格路径），颜色走 `DS.Color.*`，圆角用 `.clipShape(.rect(..., style: .continuous))` 替代已废弃的 `.cornerRadius()`；当 iOS 26 原生控件体验明显更优时鼓励主动提出并按需采用。
- 定制动效仅用 `design-tokens.json` 的四组物理弹簧（`snappy` / `smooth` / `standard` / `bouncy`），经 `DSMotion.animation(.role, reduceMotion:, property:)` 统一入口并读取 `@Environment(\.dsReduceMotion)`；原生 `.sheet` 等转场沿用系统默认弹簧。
- 颜色自动适配浅/深色与系统「增强对比度」；数字排版采用 `SF Pro Rounded` + `.monospacedDigit()`，全局不用衬线体。

## 快照与动效（手动验收）

DEBUG 启动参数 `-YubaiDesignSystemGallery` 或环境变量 `YUBAI_DS_GALLERY=1` 打开 gallery；Release 不编译 gallery。十节快照覆盖 `colors`、`type`、`spacing`、`radius`、`shadow`、`components-skeleton`、`components-numbers`、`components-entry`、`components-overlay-controls`、`motion`（393pt、3×、zh_CN、明暗共 20 张）。

```sh
# 在装有 Xcode 26 的 Mac 上；SIM_UDID 为已启动的 iPhone 模拟器
xcodebuild build-for-testing -project Yubai.xcodeproj -scheme Yubai \
  -destination "id=$SIM_UDID" -derivedDataPath build/DSDerivedData \
  CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES

TEST_RUNNER_DS_SNAPSHOT_RECORD=1 TEST_RUNNER_DS_SNAPSHOT_EXPORT_DIR=/tmp/ds-png \
  xcodebuild test-without-building -project Yubai.xcodeproj -scheme Yubai \
  -destination "id=$SIM_UDID" -derivedDataPath build/DSDerivedData \
  -parallel-testing-enabled NO -only-testing:YubaiDesignSystemTests
```

记录全部基线设 `DS_SNAPSHOT_RECORD=1`；验证时去掉该变量。`scripts/check-ds-snapshot-result.py --png-dir <目录>` 校验 20 张 PNG 数量并拒绝全透明或单一纯色图片。

`.github/workflows/design-system.yml` 保持仅 `workflow_dispatch` 手动触发（`record` 默认 `false`，`video` 默认 `true`），不阻塞常规 PR；常规 PR 的轻量编译与 `YubaiAppTests` 由 `.github/workflows/macos-pr.yml` 自动执行，UI 改版全量测试与截图由打 `ios-verify` 标签触发 `.github/workflows/ios-verify.yml`。

## 旧一代 `YubaiColor` 别名映射

存量代码中的旧一代 `YubaiColor` 别名映射到 `DS.Color`（新代码统一使用 `DS.Color.*`，不再新增 `Yubai*` 样式）：

| YubaiColor | DS.Color |
|---|---|
| `canvas` / `card` / `raised` | `bg` / `surface` / `raised` |
| `keypadTray` / `key` / `keyFn` | `tray` / `key` / `keyFn` |
| `selected` / `label` / `labelMuted` / `labelSecondary` | `selected` / `ink` / `ink2` / `ink3` |
| `separator` / `grabber` | `separator` / `grabber` |
| `brand` / `onBrand` / `brandInk` / `brandTint` / `toggleOn` | `accent` / `onAccent` / `accentInk` / `accentSoft` / `accent` |
| `amberTint` / `amberInk` / `amberDot` | `warnSoft` / `warnInk` / `warn` |
| `seriesSoft` / `neutralStrong` / `neutralSoft` / `chartRule` | `chart3` / `chart4` / `track` / `chevron` |
