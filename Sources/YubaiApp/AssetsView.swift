import SwiftUI
import YubaiCore
import YubaiDesignSystem

struct AssetsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let _ = OverviewRenderCounts.hit("assetsBody")
        let data = store.ledger.overviewAssets
        let hidden = store.ledger.preferences.hideAmounts
        // Q-Spec: 原来分开的「借出待收」账户合成一行「待收回」，和待报销、待 AA 一起；为 0 时不出现。
        let pending = PendingRecoveries(in: store.ledger.current, now: store.ledger.financialNow)
        VStack(alignment: .leading, spacing: DS.Space.s20) {
            cash(hidden: hidden)
            accounts(data.accounts, recoveries: pending.total, hidden: hidden)
            if !data.investments.isEmpty { investments(data.investments, hidden: hidden) }
        }.padding(.top, OverviewSpec.totalsTop)
            .accessibilityElement(children: .contain).accessibilityIdentifier("assetsPage")
    }

    /// Assets.dc.html: the cash every 还能花 starts from, and the one 存着 number held inside it.
    private func cash(hidden: Bool) -> some View {
        let funds = store.ledger.funds
        let saved = funds.fixedSavingsTotal
        return VStack(alignment: .leading, spacing: .zero) {
            Text("流动现金").dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink2)
            Text(OverviewDisplay.money(funds.cash, hidden: hidden, currency: true)).dsText(DS.Font.nHero)
                .foregroundStyle(DS.Color.ink).lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                .padding(.top, OverviewSpec.headingGap)
                .accessibilityLabel(hidden ? "金额已隐藏" : OverviewDisplay.money(funds.cash, hidden: false, currency: true))
                .accessibilityIdentifier("overviewLiquidCash")
            Button { store.navigation.tabRouteRequest = .reserve } label: {
                HStack(spacing: DS.Space.s8) {
                    Text("存着").dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink2)
                    Spacer(minLength: DS.Space.s8)
                    Text(OverviewDisplay.money(saved, hidden: hidden)).dsText(DS.Font.nSpine).foregroundStyle(DS.Color.ink)
                        .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                    DSIconView(icon: .chevron, size: HomeSpec.chevron, color: DS.Color.chevron)
                }.frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
            }.dsPressStyle().padding(.top, DS.Space.s12).accessibilityIdentifier("overviewReserve")
        }.dsFillWidth()
    }

    private func accounts(_ balances: [OverviewAssetsSnapshot.Balance], recoveries: Int64, hidden: Bool) -> some View {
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
                                Text(OverviewDisplay.money(balance.amount, hidden: hidden)).dsText(DS.Font.nSpine).foregroundStyle(DS.Color.ink)
                                    .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale).layoutPriority(1)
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
                                Text(OverviewDisplay.money(recoveries, hidden: hidden)).dsText(DS.Font.nSpine).foregroundStyle(DS.Color.ink)
                                    .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale).layoutPriority(1)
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

    private func investments(_ balances: [OverviewAssetsSnapshot.Balance], hidden: Bool) -> some View {
        VStack(alignment: .leading, spacing: .zero) {
            Text("投资").dsText(DS.Font.tSub).foregroundStyle(DS.Color.ink3)
                .frame(minHeight: DS.Space.s28).accessibilityAddTraits(.isHeader)
            ForEach(Array(balances.enumerated()), id: \.element.id) { index, balance in
                HStack(spacing: DS.Space.s12) {
                    DSIconView(icon: .acctInvest, size: DS.Size.icon, color: DS.Color.ink3)
                    VStack(alignment: .leading, spacing: OverviewSpec.headingGap) {
                        Text(balance.account.name).dsText(DS.Font.tLabel).foregroundStyle(DS.Color.ink2).lineLimit(1)
                        Text(OverviewAnalytics.monthDay(balance.updatedAt) + " 更新")
                            .dsText(DS.Font.tCaption).monospacedDigit().foregroundStyle(DS.Color.ink3)
                            .accessibilityIdentifier("overviewInvestmentDate_" + balance.account.name)
                    }
                    Spacer(minLength: .zero)
                    Text(OverviewDisplay.money(balance.amount, hidden: hidden)).dsText(DS.Font.tLabel).monospacedDigit()
                        .foregroundStyle(DS.Color.ink2).lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                        .accessibilityIdentifier("overviewInvestmentValue_" + balance.account.name)
                    Button { store.openAccountValuation(.invest(balance.id)) } label: {
                        Text("更新").dsText(DS.Font.tPill).fontWeight(.semibold).foregroundStyle(DS.Color.ink2)
                            .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                            .padding(.horizontal, OverviewSpec.investButtonInset).frame(minHeight: DS.Size.iconTile)
                            .dsPill().frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                    }.dsPressStyle().accessibilityIdentifier("overviewInvest_" + balance.account.name)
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
