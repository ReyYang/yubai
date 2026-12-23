# YubaiCore

纯 Swift 业务核心，零 SwiftUI / UIKit 依赖；必须在 Linux（`swift test`）与 Apple 平台均可编译测试。本目标用 Swift 6 语言模式：跨线程共享的可变状态用锁或 actor 保护，`@unchecked Sendable` 只用于锁已保护全部可变字段的类型并写明理由。Linux 加密走 `swift-crypto`，Apple 平台走 CryptoKit / CommonCrypto。

## 持久化与存储不变量

- **Schema 4 与向后兼容**：当前账本 schema 为 `4`（`Models.swift`），解码兼容 `1...4` 并自动迁移，拒绝 `> 4`。覆写旧 schema `< 4` 前先保留原始迁移前文件。新增字段必须可缺省解码；修改界面文案时严禁改动 Codable 键、枚举 rawValue 或既有存档字段。
- **原子落盘与路径隔离**：每次写入先在副本校验，再以 `0700` 目录 / `0600` 文件权限及文件保护原子替换，落盘成功后才更新内存。正式目录为 Application Support 下的 `app.yubai.personal`，测试严禁指向真实用户目录。
- **附件外置与校验**：`ledger.json` 仅存附件元数据，不可变字节外置在 `Attachments/<UUID>`，读取与写入均做大小与 SHA-256 校验（旧内嵌 base64 载入时自动拆分）。账本元数据与单个附件上限 250 MiB；`save` / `restoreBackup` 返回已释放附件字节的账本。
- **加密备份 v1**：PBKDF2-HMAC-SHA256（导出 210,000 轮，读取接受 100,000–1,000,000 轮）+ AES-GCM（AAD `yubai-backup-v1`），容量上限由 `LedgerCodec.backupCapacity` 推导；附件缺失或校验失败时不替换现有账本。每周自动备份只用用户设置的密码（`AutoBackupPassword`，≥8 位，本机 Keychain 保存）经 `Backup.exportEncrypted` 加密，没设密码就不导出，绝不写明文 `.yubaibackup`。
- **恢复历史预算（Recovery）**：`Recovery/*.json.gz`（元数据）+ 共享 `Recovery/Payloads/<UUID>`，目录总预算 **4 MiB / 最多 8 份**（`LedgerRepository.historyCountLimit`）。同类自动操作以首份为锚合并 **10 分钟**（满 600 秒开新窗）；手动导入、恢复前、删除批次、未知原因不合并。最新一份与最后完整可读一份（含附件校验）为硬保护；共享 payload 仅在当前账本与所有保留恢复版本均无引用时回收；复制进 `Recovery/Payloads` 前校验真实 SHA-256，校验不过的副本不落盘（该快照记为不可读），已损坏的共享副本由校验过的副本替换。
- **破坏性操作与云端缓存**：`eraseAllLocalData` 只清 `localDirectory`，绝不触碰 iCloud 目录；清空恢复历史 / 删旧截图前先建私有回滚快照。云端会话统一经 `CloudNetworking.session` 禁用 `URLCache`（`urlCache = nil`、`.reloadIgnoringLocalCacheData`），启动仅清理本 App 命名空间的 `Cache.db*` 与 `fsCachedData`。

## 核心计算与模型边界

- **金额与数值真源**：所有金额以 `Int64` 整数分存储（仅人民币、两位小数）。数字永远由 `YubaiCore` 计算；AI 只能经只读工具查询，严禁直接篡改已有记录金额，账本改动一律经 `ChangeSet` 与用户确认。
- **独立双池资金模型**：3 类账户按会计流动性划分——现金（活期、定期存单及本金稳定且随取随花的货币基金如余额宝/零钱通/小金库）、信用、投资（净值波动资产），与 2 个现金锁定量（`存着`、`本月先攒`）正交，周期内互不抵扣；`还能花 = 现金总余额 − 信用欠款 − 存着 − 本月先攒 − 本期未付固定收支 − 给以后账单留的`。现金 ↔ 投资显式记录 `savingsSide`，投资不算存钱且不抵扣 `本月先攒`；结期按期末净现金截断保证 `存着 ≤ 流动现金`。具体算式与边界以 `Finance.swift`、`Savings.swift`、`SpendableFormula.swift` 及 `Tests/YubaiCoreTests/` 为唯一真源。
- **分类模型（Schema 4）**：`Category.defaults` 为主项、小项与关键词唯一来源（12 支出 + 5 收入 + system「内部移动」）。未归类主项存 `Classification.pendingCategory`（展示为「没分类」），未知小项为 `nil`。用户明确选择的「其他支出 / 其他收入」不可被本地猜测或 AI 自动覆写。统一记忆存 `classificationMemory`（归一键 `CategoryMemory.key`，卡/Apple Pay 去重键用 `QuickCapture.cardKey`）。`CategoryModel` 变更均为副本校验后原子写回；自动流程不新建主项，仅用户显式确认（`BillImporter.commit(..., confirmedNewCategories:)`）才创建。统计、退款归类与只读工具统一经 `Ledger.normalizedCategory(for:entriesByID:)` 解析别名与原账。
- **长周期账单平摊**（`BillSetAside.swift`）：每季、每半年、每年的支出按发薪期平摊，到期前每期多留一份，到期那期转为全额「还要付」；留出的金额每次由排期、已付和本期推算，不存账本，只存开始日 `reserveSince`（为空则从本期算起，结期维护时写入）。留出的钱仍在余额里：只减少还能花，不影响存着、结期和到期提醒。
- **固定收支与未来日期**：`Plan.installments` 为总期数（`nil` 为一直），含保留的历史关联期；估额计划按最近关联实付预留、本期有任意关联即结清；`autoPay` 从 `autoPaySince`（或起点）补记至今天，由关转开不回溯历史；未来日期记录至入账当日才生效。`LedgerPresentationCache` 缓存键必须在时区变化、跨午夜、时钟回拨及未来记录生效时失效。
- **快速记账与助手隐私**：`QuickCapture` 对 Apple Pay 同卡/商户/金额执行 **120 秒**去重（软删除后仍保留去重凭据）；账本锁定时仅放行专用记账/撤销，snippet 与通知只暴露金额与动作并清空小组件快照。助手工具使用字段白名单，绝不编码完整 `Entry`/`Ledger`；所有 DeepSeek 外发经 `Redactor` 脱敏，密钥只存 Keychain，实网评测仅在 `YUBAI_LIVE_EVAL=1` 时运行。

## 验证

```sh
swift build --target YubaiCore
swift test
```
