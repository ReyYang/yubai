# 录入字段 × 显示位置

原则见 [AGENTS.md](../AGENTS.md)「录入的信息要看得见」：用户录入的信息要在他会找它的地方出现，且显示录入的**最细**一层（用途 > 小类 > 大类）。账单名字统一走 `Entry.specificName(_:)`，有自己的话时小类走 `subcategoryBesideName(_:)`（`Sources/YubaiCore/EntryDisplayName.swift`）。

本表是封闭清单：下面每个数据结构的**每个存储字段**都必须有一行，且「显示在」或「不显示的理由」至少填一格。`FieldDisplayMatrixTests` 用反射比对字段，新增、改名、删字段而不改本表会失败。只管「该有的信息在不在」，位置和主次仍靠走查与设计评审。

- 「系统」= 程序自己记的，不是用户录的。
- 「⚠ 待确认」= 录了却没在该出现的地方出现，等 owner 拍板；拍板后改成显示位置或理由。
- 页面简称：**首页账单**（首页按天分组的账单行，含搜索结果与长按卡片）、**账单卡**（待收回账单点开的浮层）、**编辑页**（点账单打开的记一笔）、**账户详情**（全景 → 账户 → 最近流水）、**分类下钻**（全景 → 复盘 → 某分类的账单）、**行元信息**（`EntryRow` 的「日期 · 分类 · 账户」，用于心愿单买下的那笔、导入结果）。

## `Entry`

| 字段 | 录入 | 显示在 | 不显示的理由 |
|---|---|---|---|
| `id` | 系统 | | 内部标识 |
| `date` | 记一笔 · 时间 | 首页账单（按天分组，搜索时写日期）、账户详情、分类下钻、待收回、账单卡、编辑页 | |
| `amount` | 记一笔 · 金额 | 所有账单行、账单卡、编辑页 | |
| `recordedAt` | 系统 | 固定收支「几号记」 | 记下的时刻只用于排序 |
| `nature` | 记一笔 · 支出/收入/转账 | 金额正负与颜色、转账图标、编辑页 | |
| `intoFixedSavings` | 记一笔 · 放进存着 | 首页账单「存入」标签、账单卡、存着页 | |
| `fromReserve` | 记一笔 · ··· 从存着出 | 首页账单「从存着出」标签、账单卡「从存着出 · 还剩」、存着页 | |
| `savingsSide` | 记一笔 · 投资买入/赎回走存着还是还能花 | 账单卡、编辑页 | |
| `pendingRecovery` | 记一笔 · ··· 待报销/待 AA | 首页账单标签、待收回、账单卡 | |
| `recoveryParticipants` | 记一笔 · 待 AA 的人 | 待收回列表「待 AA · 还没给的人」、账单卡（每人一行）、编辑页 | |
| `recoveryParticipantID` | 系统 | 账单卡「几号收到」 | 收款对应哪个人 |
| `recoveryIntoReserve` | 系统 | | 收回的钱回存着还是还能花，由规则决定 |
| `countsFromCycleStart` | 记一笔 · 收入算进下期 | 账单卡「算进 …」、编辑页 | |
| `spreadFrom` | 系统 | | 未细分的一笔的起算日 |
| `accountID` | 记一笔 · 账户 | 账户详情、行元信息、账单卡、编辑页；首页账单只在信用卡和搜索时写 | 首页大多数账走同一个账户，逐行写会重复（现行设计） |
| `otherAccountID` | 记一笔 · 转到哪 | 首页账单（没写用途的转账名字写成「招行 → 支付宝」）、账单卡「从 → 到」、编辑页 | |
| `title` | 导入商户名 / 固定收支名 / 未写用途时的分类名 | 首页账单等所有账单名字（经 `specificName`） | |
| `category` | 记一笔 · 分类 | 首页账单图标、行元信息、账单卡、分类下钻、编辑页 | |
| `note` | 导入原文的备注 | 编辑页（导入账单在用途下方只读显示）、同步版本对比、账单卡 | |
| `purpose` | 记一笔 · 用途 | 所有账单名字、编辑页 | |
| `partID` | 系统 | 账单卡「某预算还剩」 | 记到哪个预算，由分类决定 |
| `subcategory` | 记一笔 · 小类 | 首页账单（没用途时当名字，有用途时在第二行）、行元信息、账单卡、编辑页；分类下钻用色块区分；首页搜索能搜到 | |
| `subcategoryUserEdited` | 系统 | | 是否手选过小类，用于自动归类 |
| `source` | 系统 | | 来源只用于去重和整理 |
| `externalID` | 系统 | | 导入去重 |
| `batchID` | 系统 | 设置 · 导入记录 | |
| `sourceIdentity` | 系统 | | 导入去重 |
| `quickCapture` | 系统 | | 快捷记账来源 |
| `sourceRow` | 系统 | | 导入文件行号 |
| `fingerprint` | 系统 | | 导入去重 |
| `userEdited` | 系统 | | 是否改过，用于同步合并 |
| `deletedAt` | 系统 | 回收站 | |
| `relatedEntryID` | 记一笔 · 退款冲哪笔 | 编辑页 | 退款在列表里按原支出的分类显示 |
| `planID` | 系统 | 首页账单固定收支图标、账单卡「每月几日」 | |
| `occurrence` | 系统 | | 对应固定收支的哪一期 |
| `rentID` | 系统 | | 旧合租房租 |
| `rentPeriod` | 系统 | | 旧合租房租 |
| `attachmentID` | 截图记账 · 原图；导入 · 原文件 | 编辑页「···」→ 截图（全屏看原图，导入的原文件不算）；原文件在「导入记录」 | |
| `classificationReason` | 系统 | | 自动分类的依据 |
| `otherDate` | 系统 | 账户详情（对方账户按自己的入账日） | |
| `mergedIntoID` | 系统 | | 合并去重 |
| `personalExpense` | 记一笔 · 待 AA 我出多少 | 账单卡「你实际承担」、编辑页 | |
| `inReconciledBalance` | 记下时回答「已算在核对余额里」 | | 只影响余额计算 |

## `RecoveryParticipant`

| 字段 | 录入 | 显示在 | 不显示的理由 |
|---|---|---|---|
| `id` | 系统 | | 内部标识 |
| `name` | 记一笔 · 待 AA 的人 | 账单卡、编辑页 | |
| `amount` | 记一笔 · 每人多少 | 账单卡、编辑页 | |

## `Account`

| 字段 | 录入 | 显示在 | 不显示的理由 |
|---|---|---|---|
| `id` | 系统 | | 内部标识 |
| `name` | 加账户 · 名字 | 资产、账户详情、账单卡、编辑页、行元信息 | |
| `kind` | 加账户 · 类型 | 资产分组与图标、账户详情 | |
| `anchorBalance` | 加账户 / 核对余额 | 资产、账户详情（推算后的余额） | |
| `anchorDate` | 核对余额 | 账户详情 | |
| `reconciled` | 系统 | | 是否核对过 |
| `archived` | 账户编辑 · 归档 | 资产（已归档收起）、账户编辑 | |
| `note` | 无录入入口 | | 旧字段 |
| `creditLimit` | 账户编辑 · 额度 | 账户详情「额度」、账户编辑 | |
| `creditPaymentDay` | 账户编辑 · 还款日 | 账户编辑 | 不做银行侧提醒（不显示银行才知道的数据） |
| `creditStatementDay` | 账户编辑 · 账单日 | 账户编辑 | 同上 |
| `openingDate` | 系统 | | 存着的起算基线 |

## `Plan`（固定收支）

| 字段 | 录入 | 显示在 | 不显示的理由 |
|---|---|---|---|
| `id` | 系统 | | 内部标识 |
| `title` | 固定收支 · 名字 | 固定收支列表、首页本期账单、待确认、日历 | |
| `amount` | 固定收支 · 金额 | 同上 | |
| `dueDate` | 固定收支 · 日期 | 同上（排期文字） | |
| `frequency` | 固定收支 · 频率 | 同上（排期文字、「年付」） | |
| `legacyCurrency` | 系统 | | 已移除的币种 |
| `reserveSince` | 系统 | | 季付、半年付、年付开始平摊的日期；留出的钱在还能花明细里 |
| `inflow` | 固定收支 · 收入/支出 | 金额正负、圆形/方形图标 | |
| `accountID` | 固定收支 · 从哪付/收到哪里 | 固定收支列表、日历 | |
| `otherAccountID` | 无录入入口 | | 旧字段 |
| `category` | 固定收支 · 分类 | 图标（没挑品牌图标时）、编辑页 | |
| `nature` | 系统 | | 由收入/支出推出 |
| `intoFixedSavings` | 固定收支 · 放进存着 | 编辑页；记下的账单带「存入」标签 | |
| `active` | 固定收支 · 停掉 | 停掉的列表 | |
| `endDate` | 固定收支 · 停掉 | 停掉的列表「几号停掉」 | |
| `stoppedAt` | 系统 | 停掉的列表 | |
| `note` | 无录入入口 | | 旧字段 |
| `deletedAt` | 系统 | | 已删除 |
| `autoPay` | 固定收支 · 到日子自动记 | 固定收支列表「未自动记/自动」 | |
| `autoPaySince` | 系统 | | 自动记起点 |
| `installments` | 固定收支 · 期数 | 固定收支列表、首页本期账单「3/12 期」、编辑页 | |
| `estimated` | 固定收支 · 金额会变 | 固定收支列表、首页本期账单「大约」、编辑页 | |
| `monthlyDay` | 固定收支 · 每月几号 | 排期文字 | |
| `skippedOccurrences` | 系统 | | 跳过的期 |
| `previousOccurrences` | 系统 | | 改日期前的期 |
| `settledOccurrences` | 系统 | | 已结清的期 |
| `estimatedAmountSince` | 系统 | | 估算起点 |
| `occurrenceDateOverrides` | 系统 | 排期文字 | |
| `iconSlug` | 固定收支 · 图标 | 所有固定收支行的图标 | |

## `Category`

| 字段 | 录入 | 显示在 | 不显示的理由 |
|---|---|---|---|
| `name` | 分类管理 · 名字 | 记一笔、分类管理、账单元信息、复盘 | |
| `symbol` | 系统 | | 旧系统图标名 |
| `income` | 分类管理（收入/支出页） | 记一笔分组 | |
| `subcategories` | 分类管理 · 添加小类 | 记一笔小类抽屉、分类管理 | |
| `keywords` | 系统 | | 自动归类学到的词 |
| `subcategoryKeywords` | 系统 | | 同上 |
| `system` | 系统 | | 内置分类标记 |
| `hidden` | 分类管理 · 隐藏 | 分类管理 | |
| `icon` | 分类管理 · 图标 | 所有分类图标 | |

## `SpendingPart`（预算）

| 字段 | 录入 | 显示在 | 不显示的理由 |
|---|---|---|---|
| `id` | 系统 | | 内部标识 |
| `name` | 预算 · 名字 | 预算页、账单卡 | |
| `amount` | 预算 · 金额 | 预算页、账单卡 | |
| `share` | 旧百分比预算 | 预算页（百分比） | |
| `fixedAmountOverride` | 系统 | | 旧百分比账本的固定额 |
| `categories` | 预算 · 包含的分类 | 预算页 | |

## `WishItem`（心愿单）

| 字段 | 录入 | 显示在 | 不显示的理由 |
|---|---|---|---|
| `id` | 系统 | | 内部标识 |
| `title` | 心愿 · 名字 | 心愿单 | |
| `amount` | 心愿 · 金额 | 心愿单 | |
| `purpose` | 问余白带来的用途 | 心愿单「当时说…」 | |
| `createdAt` | 系统 | 心愿单「加入几天」 | |
| `status` | 心愿 · 买了/不要了 | 心愿单分组 | |
| `judgment` | 系统 | | 问余白当时的判断，只在问余白里 |
| `boughtEntryID` | 心愿 · 买了 | 心愿单（买下的那笔） | |
| `followUpAt` | 系统 | 心愿单 | |
| `followUpAnswer` | 一个月后的回访 | 心愿单 | |
| `followUpAnsweredAt` | 系统 | | 回访时间 |
| `coolUntil` | 系统 | 心愿单（冷静期） | |
| `droppedAt` | 系统 | | 放弃时间 |
| `source` | 系统 | | 来源 |
| `category` | 问余白带来的分类 | | 只用于判断该不该买 |
| `subcategory` | 问余白带来的小类 | | 同上 |

## `Goal`（旧存钱目标）· `Rent`（旧合租房租）

两者已没有录入入口，只为旧账本解码保留，字段一律不显示。

| 字段 | 录入 | 显示在 | 不显示的理由 |
|---|---|---|---|
| `Goal.id` | 系统 | | 旧功能 |
| `Goal.title` | 无录入入口 | | 旧功能 |
| `Goal.target` | 无录入入口 | | 旧功能 |
| `Goal.reserved` | 无录入入口 | | 旧功能 |
| `Goal.dueDate` | 无录入入口 | | 旧功能 |
| `Goal.note` | 无录入入口 | | 旧功能 |
| `Rent.id` | 系统 | | 旧功能 |
| `Rent.title` | 无录入入口 | | 旧功能 |
| `Rent.monthlyTotal` | 无录入入口 | | 旧功能 |
| `Rent.personalShare` | 无录入入口 | | 旧功能 |
| `Rent.startDate` | 无录入入口 | | 旧功能 |
| `Rent.nextDueDate` | 无录入入口 | | 旧功能 |
| `Rent.monthsPerPayment` | 无录入入口 | | 旧功能 |
| `Rent.receiveDay` | 无录入入口 | | 旧功能 |
| `Rent.reserveSince` | 系统 | | 开始平摊的日期 |
| `Rent.accountID` | 无录入入口 | 固定收支列表（旧数据） | |
| `Rent.active` | 无录入入口 | | 旧功能 |
| `Rent.note` | 无录入入口 | | 旧功能 |
| `Rent.endDate` | 无录入入口 | | 旧功能 |
| `Rent.stoppedAt` | 无录入入口 | | 旧功能 |

## `Ledger`（账本顶层）

账本里每个字段要么是上面某张表的数据，要么是系统状态或设置。新增一类用户录入的数据时，在这里登记并在上面加一张表。

| 字段 | 录入 | 显示在 | 不显示的理由 |
|---|---|---|---|
| `accounts` | 见 `Account` | 见 `Account` | |
| `entries` | 见 `Entry` | 见 `Entry` | |
| `plans` | 见 `Plan` | 见 `Plan` | |
| `spendingParts` | 见 `SpendingPart` | 见 `SpendingPart` | |
| `categories` | 见 `Category` | 见 `Category` | |
| `wishlist` | 见 `WishItem` | 见 `WishItem` | |
| `goals` | 见 `Goal` | | 旧功能 |
| `rents` | 见 `Rent` | | 旧功能 |
| `memories` | 问余白 · 记忆 | 问余白 · 记忆页 | |
| `profile` | 我的消费观 | 消费观页 | |
| `preferences` | 设置 | 设置页 | |
| `fixedSavings` | 存钱 · 每期先存 | 存钱页、首页公式 | |
| `savingRule` | 存钱 · 规则 | 存钱页 | |
| `cycleAnchor` | 存钱 · 按发薪日/自然月 | 存钱页 | |
| `partsMode` | 预算 · 按金额/比例 | 预算页 | |
| `partLeftover` | 预算 · 余下的去向 | 预算页 | |
| `attachments` | 导入文件 / 小票照片 | 设置 · 导入记录 | |
| `imports` | 导入 | 设置 · 导入记录 | |
| `calculations` | 系统 | | 派生值缓存 |
| `schema` | 系统 | | 系统状态 |
| `id` | 系统 | | 系统状态 |
| `updatedAt` | 系统 | | 系统状态 |
| `isSample` | 系统 | | 系统状态 |
| `partCarry` | 系统 | | 系统状态 |
| `partCarryCycleStart` | 系统 | | 系统状态 |
| `paydayConfirmSince` | 系统 | | 系统状态 |
| `salarySetupDeferral` | 系统 | | 系统状态 |
| `cycleCovers` | 系统 | | 系统状态 |
| `reserveAdjustments` | 系统 | | 系统状态 |
| `spendableModelVersion` | 系统 | | 系统状态 |
| `migratedSavingCredit` | 系统 | | 系统状态 |
| `carryReleases` | 系统 | | 系统状态 |
| `periodReconciliations` | 系统 | | 系统状态 |
| `lastReconciledAt` | 系统 | | 系统状态 |
| `savingsTransfers` | 系统 | | 系统状态 |
| `savingsTopupDecisions` | 系统 | | 系统状态 |
| `reservePaybacks` | 系统 | | 系统状态 |
| `repeatPreferences` | 系统 | | 系统状态 |
| `lastFixedSavingTarget` | 系统 | | 系统状态 |
| `lastSavingSharePercent` | 系统 | | 系统状态 |
| `skippedSavingCycleStart` | 系统 | | 系统状态 |
| `savingHistory` | 系统 | | 系统状态 |
| `categoryAliases` | 系统 | | 系统状态 |
| `defaultCategoriesVersion` | 系统 | | 系统状态 |
| `manualNotesMerged` | 系统 | | 系统状态 |
| `classificationMemory` | 系统 | | 系统状态 |
| `lastSubcategoryBatchDay` | 系统 | | 系统状态 |
| `subscriptionChecks` | 系统 | | 系统状态 |
| `stoppedSubscriptions` | 系统 | | 系统状态 |
| `butlerSavings` | 系统 | | 系统状态 |
| `butlerAnswers` | 系统 | | 系统状态 |
| `dismissedSalaryKeys` | 系统 | | 系统状态 |
| `lastReflectionWeek` | 系统 | | 系统状态 |
| `butlerAI` | 系统 | | 系统状态 |
| `cards` | 系统 | | 系统状态 |
| `pendingChanges` | 系统 | | 系统状态 |
| `mutedTopics` | 系统 | | 系统状态 |
| `preMigrationData` | 系统 | | 系统状态 |
