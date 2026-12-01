import SwiftUI

public struct DSFloatingCard: View {
    public struct Route {
        public let title: String
        public let icon: DS.Icon
        public init(title: String, icon: DS.Icon) {
            self.title = title
            self.icon = icon
        }
    }

    public let name: String
    public let amount: String
    public let impact: String
    public let metadata: String
    public var note: String? = nil
    public var warning: String? = nil
    public var showsMenu = false
    public var onMore: () -> Void = {}
    public var onDone: () -> Void = {}
    public var onEdit: () -> Void = {}
    public var onRecategorize: () -> Void = {}
    public var onDuplicate: () -> Void = {}
    public var onDelete: () -> Void = {}
    public var amountColor = DS.Color.ink
    public var effectValue = ""
    public var effectTail = ""
    /// The effect pill turns amber when the bill pushes a budget to 85% or over it.
    public var effectWarning = false
    public var route: (Route, Route)?
    public var recovery: AnyView?
    /// A line under the amount (记完余额 on 待报销 / 待 AA bills).
    public var balance: AnyView?
    public var recategorizationEnabled = true
    @Environment(\.dsReduceMotion) private var reduceMotion

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer(minLength: 0)
                Button(action: onMore) {
                    DSIconView(icon: .more, size: DS.Size.icon, color: DS.Color.ink2)
                        .frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
                }.dsPressStyle().accessibilityLabel("更多操作").accessibilityIdentifier("billMore")
            }.padding(.trailing, DS.Space.s12)
            VStack(spacing: 0) {
                Text(name).dsText(HomeSpec.billName).foregroundStyle(DS.Color.ink3).multilineTextAlignment(.center)
                Text(amount).dsText(DS.Font.nDetail).foregroundStyle(amountColor)
                    .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                if let route {
                    HStack(spacing: HomeSpec.gap6) {
                        routePill(route.0, positive: false)
                        DSIconView(icon: .chevron, size: DS.Space.s16, color: DS.Color.ink3)
                        routePill(route.1, positive: true)
                    }.padding(.top, DS.Space.s8)
                }
                if let balance { balance }
                if !impact.isEmpty {
                    HStack(spacing: DS.Space.s4) {
                        Text(impact)
                        if !effectValue.isEmpty { Text(effectValue).fontWeight(.semibold) }
                        if !effectTail.isEmpty { Text(effectTail) }
                    }.dsText(DS.Font.tLabel).monospacedDigit()
                        .foregroundStyle(effectWarning ? DS.Color.warnInk : DS.Color.accentInk)
                        .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale)
                        .padding(.horizontal, DS.Space.s12).frame(minHeight: HomeSpec.effectHeight)
                        .dsPill(effectWarning ? DS.Color.warnSoft : DS.Color.accentSoft).padding(.top, HomeSpec.formulaTop)
                }
            }.padding(.horizontal, HomeSpec.billCenterInset)
            if let recovery { recovery.padding(.horizontal, DS.Space.s16).padding(.top, HomeSpec.recoveryTop) }
            else if let warning {
                Text(warning).dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.warnInk)
                    .dsFillWidth().padding(DS.Space.s16).dsSurface(DS.Color.warnSoft, radius: DS.Radius.m)
                    .padding(.horizontal, DS.Space.s16).padding(.top, HomeSpec.recoveryTop)
            }
            VStack(spacing: HomeSpec.gap6) {
                if let note, !note.isEmpty {
                    HStack(spacing: HomeSpec.gap6) {
                        DSIconView(icon: .edit, size: HomeSpec.chevron, color: DS.Color.ink3)
                        Text(note).dsText(DS.Font.tPill).foregroundStyle(DS.Color.ink2).multilineTextAlignment(.center)
                    }
                }
                Text(metadata).dsText(DS.Font.tSub).monospacedDigit().foregroundStyle(DS.Color.ink3)
                    .multilineTextAlignment(.center)
            }.padding(.horizontal, HomeSpec.billCenterInset).padding(.top, HomeSpec.billCenterInset)
            DSButton("完成", kind: .secondary, action: onDone)
                .padding(.horizontal, DS.Space.s20).padding(.top, DS.Space.s20)
                .accessibilityIdentifier("closeBill")
        }.frame(maxWidth: .infinity)
            .padding(.top, HomeSpec.billCardTop).padding(.bottom, DS.Space.s20)
            .dsSurface(DS.Color.raised, radius: DS.Radius.float).dsShadow(DS.Shadow.float)
            .overlay(alignment: .topTrailing) {
                if showsMenu {
                    DSFloatingMenu(onEdit: onEdit, onRecategorize: onRecategorize, onDuplicate: onDuplicate,
                                   onDelete: onDelete, recategorizationEnabled: recategorizationEnabled)
                        .padding(.top, HomeSpec.menuTop).padding(.trailing, DS.Space.s12)
                        .transition(reduceMotion ? .opacity : .scale(scale: DSInteraction.floatScale, anchor: .topTrailing).combined(with: .opacity))
                }
            }.animation(DSMotion.animation(.menu, reduceMotion: reduceMotion, property: .opacity), value: showsMenu)
    }


    private func routePill(_ route: Route, positive: Bool) -> some View {
        HStack(spacing: HomeSpec.gap6) {
            DSIconView(icon: route.icon, size: HomeSpec.routeIcon, color: positive ? DS.Color.accentInk : DS.Color.ink2)
            Text(route.title).dsText(HomeSpec.routeName).lineLimit(1)
        }.foregroundStyle(positive ? DS.Color.accentInk : DS.Color.ink2)
            .padding(.horizontal, DS.Space.s12).frame(minHeight: DS.Size.chipH)
            .dsPill(positive ? DS.Color.accentSoft : DS.Color.surface)
    }
    public init(name: String, amount: String, impact: String, metadata: String, note: String? = nil, warning: String? = nil, showsMenu: Bool = false, onMore: @escaping () -> Void = {}, onDone: @escaping () -> Void = {}, onEdit: @escaping () -> Void = {}, onRecategorize: @escaping () -> Void = {}, onDuplicate: @escaping () -> Void = {}, onDelete: @escaping () -> Void = {}, amountColor: Color = DS.Color.ink, effectValue: String = "", effectTail: String = "", effectWarning: Bool = false, route: (Route, Route)? = nil, recovery: AnyView? = nil, balance: AnyView? = nil, recategorizationEnabled: Bool = true) {
        self.name = name
        self.amount = amount
        self.impact = impact
        self.metadata = metadata
        self.note = note
        self.warning = warning
        self.showsMenu = showsMenu
        self.onMore = onMore
        self.onDone = onDone
        self.onEdit = onEdit
        self.onRecategorize = onRecategorize
        self.onDuplicate = onDuplicate
        self.onDelete = onDelete
        self.amountColor = amountColor
        self.effectValue = effectValue
        self.effectTail = effectTail
        self.effectWarning = effectWarning
        self.route = route
        self.recovery = recovery
        self.balance = balance
        self.recategorizationEnabled = recategorizationEnabled
    }
}
