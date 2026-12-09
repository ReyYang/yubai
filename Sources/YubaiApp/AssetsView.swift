import SwiftUI
import YubaiCore
import YubaiDesignSystem

struct AssetsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        let _ = OverviewRenderCounts.hit("assetsBody")
        let data = store.ledger.overviewAssets
        // Q-Spec: 原来分开的「借出待收」账户合成一行「待收回」，和待报销、待 AA 一起；为 0 时不出现。
        let pending = store.ledger.pendingRecoveries
        VStack(alignment: .leading, spacing: DS.Space.s20) {
            cash(data.cashOwnership)
            accounts(data.accounts, recoveries: pending.total)
            if !data.investments.isEmpty { investments(data.investments) }
        }.padding(.top, OverviewSpec.totalsTop)
            .accessibilityElement(children: .contain).accessibilityIdentifier("assetsPage")
    }

    /// canvas yhu-8/yhu8-Specs.dc.html: 流动现金 grouping card making 存着 / 这个月要攒 / 还能花
    /// visibly subsets of liquid cash rather than additive totals.
    private func cash(_ ownership: OverviewAssetsSnapshot.CashOwnership) -> some View {
        let over = ownership.spendableRaw < 0
        return VStack(alignment: .leading, spacing: .zero) {
            Text("流动现金").dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink2)
            Text(OverviewDisplay.money(ownership.totalCash, currency: true))
                .dsText(DS.Font.nHero, maxScale: HomeSpec.heroMaxScale)
                .foregroundStyle(DS.Color.ink).lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                .padding(.top, OverviewSpec.headingGap)
                .accessibilityLabel("流动现金，" + OverviewDisplay.money(ownership.totalCash, currency: true))
                .accessibilityIdentifier("overviewLiquidCash")
            DS.Color.separator.frame(height: DS.Stroke.hairline)
                .padding(.top, DS.Space.s12).padding(.bottom, DS.Space.s4)
            ownershipRow(
                title: "存着",
                amount: OverviewDisplay.money(ownership.saved),
                titleColor: DS.Color.ink2,
                amountColor: DS.Color.ink,
                barColor: DS.Color.accent,
                identifier: "overviewReserve"
            ) { store.navigation.tabRouteRequest = .reserve }
            if ownership.remainingSaving > 0 {
                ownershipRow(
                    title: "这个月要攒",
                    amount: OverviewDisplay.money(ownership.remainingSaving),
                    titleColor: DS.Color.ink2,
                    amountColor: DS.Color.ink2,
                    barColor: DS.Color.separator,
                    identifier: "overviewRemainingSaving"
                ) { store.navigation.settingsSheet = .saving }
            }
            ownershipRow(
                title: over ? "超支" : "还能花",
                amount: OverviewDisplay.money(over ? -ownership.spendableRaw : ownership.spendableRaw),
                titleColor: over ? DS.Color.warnInk : DS.Color.ink3,
                amountColor: over ? DS.Color.warnInk : DS.Color.accentInk,
                barColor: over ? DS.Color.warn : DS.Color.separator,
                identifier: "overviewCashSpendable"
            ) { store.navigation.tabRouteRequest = .formula }
        }
        .padding(DS.Space.s16)
        .dsFillWidth()
        .dsSurface(DS.Color.raised, radius: DS.Radius.m)
    }

    private func ownershipRow(title: String, amount: String, titleColor: Color, amountColor: Color,
                              barColor: Color, identifier: String,
                              action: @escaping () -> Void) -> some View {
        let stacked = dynamicType.isAccessibilitySize
        return Button(action: action) {
            HStack(spacing: DS.Space.s12) {
                Capsule(style: .continuous).fill(barColor)
                    .frame(width: OverviewSpec.ownershipBarWidth)
                    .padding(.vertical, OverviewSpec.ownershipBarInset)
                    .accessibilityHidden(true)
                if stacked {
                    VStack(alignment: .leading, spacing: OverviewSpec.headingGap) {
                        Text(title).dsText(DS.Font.tLabel).foregroundStyle(titleColor)
                        HStack(spacing: DS.Space.s8) {
                            Text(amount).dsText(DS.Font.nSpine).foregroundStyle(amountColor)
                                .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                            Spacer(minLength: .zero)
                            DSIconView(icon: .chevron, size: HomeSpec.chevron, color: DS.Color.chevron)
                        }
                    }
                    .padding(.vertical, DS.Space.s4)
                } else {
                    HStack(spacing: DS.Space.s8) {
                        Text(title).dsText(DS.Font.tLabel).foregroundStyle(titleColor).lineLimit(1)
                        Spacer(minLength: DS.Space.s8)
                        Text(amount).dsText(DS.Font.nSpine).foregroundStyle(amountColor)
                            .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale).layoutPriority(1)
                        DSIconView(icon: .chevron, size: HomeSpec.chevron, color: DS.Color.chevron)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: DS.Size.tapMin)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }.dsPressStyle().accessibilityIdentifier(identifier)
    }

    private func accounts(_ balances: [OverviewAssetsSnapshot.Balance], recoveries: Int64) -> some View {
        VStack(alignment: .leading, spacing: .zero) {
            HStack {
                Text("账户").dsText(DS.Font.tBody).fontWeight(.semibold).foregroundStyle(DS.Color.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: .zero)
                Button { store.navigation.settingsSheet = .accountAdd(nil, onboarding: false) } label: {
                    DSIconView(icon: .add, size: DS.Size.icon, color: DS.Color.accentInk)
                        .frame(width: DS.Size.tapMin, height: DS.Size.tapMin).contentShape(Rectangle())
                }.dsPressStyle().accessibilityLabel("添加账户").accessibilityIdentifier("overviewAddAccount")
            }.frame(height: DS.Size.chipH)
            if !balances.isEmpty || recoveries > 0 {
                VStack(spacing: .zero) {
                    ForEach(Array(balances.enumerated()), id: \.element.id) { index, balance in
                        let account = balance.account
                        Button { store.navigation.tabRouteRequest = .accountDetail(account.id) } label: {
                            HStack(spacing: DS.Space.s12) {
                                DSIconView(icon: icon(account), size: DS.Size.icon, color: DS.Color.ink2)
                                Text(account.name).dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2).lineLimit(1)
                                Spacer(minLength: .zero)
                                HStack(spacing: DS.Space.s8) {
                                    Text(OverviewDisplay.money(balance.amount)).dsText(DS.Font.nSpine).foregroundStyle(DS.Color.ink)
                                        .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                                    DSIconView(icon: .chevron, size: HomeSpec.chevron, color: DS.Color.chevron)
                                }.layoutPriority(1)
                            }
                            .frame(minHeight: OverviewSpec.accountRowHeight).contentShape(Rectangle())
                            .overlay(alignment: .top) {
                                if index > 0 { DS.Color.separator.frame(height: DS.Stroke.hairline) }
                            }
                            .accessibilityElement(children: .combine)
                        }.dsPressStyle().accessibilityIdentifier("overviewAccount_" + account.name)
                    }
                    if recoveries > 0 {
                        Button { store.navigation.tabRouteRequest = .recoveries } label: {
                            HStack(spacing: DS.Space.s12) {
                                DSIconView(icon: .acctReceivable, size: DS.Size.icon, color: DS.Color.ink2)
                                Text("待收回").dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink2).lineLimit(1)
                                Spacer(minLength: .zero)
                                HStack(spacing: DS.Space.s8) {
                                    Text(OverviewDisplay.money(recoveries)).dsText(DS.Font.nSpine).foregroundStyle(DS.Color.ink)
                                        .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                                    DSIconView(icon: .chevron, size: HomeSpec.chevron, color: DS.Color.chevron)
                                }.layoutPriority(1)
                            }
                            .frame(minHeight: OverviewSpec.accountRowHeight).contentShape(Rectangle())
                            .overlay(alignment: .top) {
                                if !balances.isEmpty { DS.Color.separator.frame(height: DS.Stroke.hairline) }
                            }
                            .accessibilityElement(children: .combine)
                        }.dsPressStyle().accessibilityIdentifier("overviewRecoveries")
                    }
                }.padding(.horizontal, DS.Space.s16).dsSurface(DS.Color.raised, radius: DS.Radius.m)
            }
        }
    }

    private func investments(_ balances: [OverviewAssetsSnapshot.Balance]) -> some View {
        VStack(alignment: .leading, spacing: .zero) {
            Text("投资").dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink3)
                .frame(minHeight: DS.Space.s28).accessibilityAddTraits(.isHeader)
            ForEach(Array(balances.enumerated()), id: \.element.id) { index, balance in
                HStack(spacing: DS.Space.s12) {
                    Button { store.navigation.tabRouteRequest = .accountDetail(balance.id) } label: {
                        HStack(spacing: DS.Space.s12) {
                            DSIconView(icon: .acctInvest, size: DS.Size.icon, color: DS.Color.ink3)
                            VStack(alignment: .leading, spacing: OverviewSpec.headingGap) {
                                Text(balance.account.name).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink2).lineLimit(1)
                                Text(OverviewAnalytics.monthDay(balance.updatedAt) + " 更新")
                                    .dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3)
                            }
                            Spacer(minLength: .zero)
                            Text(OverviewDisplay.money(balance.amount)).dsText(DS.Font.tLabel).monospacedDigit()
                                .foregroundStyle(DS.Color.ink2).lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                                .layoutPriority(1)
                        }
                        .frame(minHeight: OverviewSpec.investRowHeight).contentShape(Rectangle())
                        .accessibilityElement(children: .combine)
                    }.dsPressStyle().accessibilityIdentifier("overviewAccount_" + balance.account.name)
                    Button { store.openAccountValuation(.invest(balance.id)) } label: {
                        Text("更新").dsText(DS.Font.tPill).fontWeight(.semibold).foregroundStyle(DS.Color.ink2)
                            .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                            .padding(.horizontal, OverviewSpec.investButtonInset).frame(minHeight: DS.Size.iconTile)
                            .dsPill().frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                    }.dsPressStyle().fixedSize()
                        .accessibilityLabel("更新" + balance.account.name)
                        .accessibilityIdentifier("overviewInvest_" + balance.account.name)
                }.frame(minHeight: OverviewSpec.investRowHeight)
                    .overlay(alignment: .top) {
                        if index > 0 { DS.Color.separator.frame(height: DS.Stroke.hairline) }
                    }
            }
        }
    }

    private func icon(_ account: Account) -> DS.Icon {
        switch account.kind {
        case .bank: .acctDebit
        case .credit: .acctCredit
        case .cash:
            if account.name.contains("支付宝") { .acctBalance }
            else if account.name.contains("微信") { .acctWallet }
            else { .acctCash }
        case .receivable: .acctBalance
        case .investment: .acctInvest
        }
    }
}
