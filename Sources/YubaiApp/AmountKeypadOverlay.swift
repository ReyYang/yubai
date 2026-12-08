import SwiftUI
import YubaiCore
import YubaiDesignSystem

/// A keypad half-sheet for one amount: budgets, and moving money in or out of 存着.
struct AmountKeypadOverlay<Accessory: View>: View {
    let title: String
    let initial: Int64
    /// `budgetKeypad` → budgetKeypad, cancelBudgetKeypad, deleteBudgetKeypad, budgetKeypadAmount.
    let identifier: String
    var deletable = false
    let canSaveAmount: ((Int64) -> Bool)?
    let close: () -> Void
    let commit: (Int64?) -> Bool
    @ViewBuilder let accessory: (Int64) -> Accessory
    @Environment(\.dsReduceMotion) private var reduced
    @State private var motion = EntrySheetMotion(settled: false)
    @State private var expression: EntryAmountExpression
    @State private var replaceAmount = true
    @State private var saves = 0

    init(title: String, initial: Int64, identifier: String, deletable: Bool = false,
         canSaveAmount: ((Int64) -> Bool)? = nil,
         close: @escaping () -> Void, commit: @escaping (Int64?) -> Bool,
         @ViewBuilder accessory: @escaping (Int64) -> Accessory) {
        self.title = title
        self.initial = initial
        self.identifier = identifier
        self.deletable = deletable
        self.canSaveAmount = canSaveAmount
        self.close = close
        self.commit = commit
        self.accessory = accessory
        _expression = State(initialValue: EntryAmountExpression(cents: initial))
    }

    private var suffix: String { identifier.prefix(1).uppercased() + identifier.dropFirst() }
    private var currentCents: Int64 { expression.evaluatedCents ?? 0 }
    private var saveEnabled: Bool {
        guard expression.canSave else { return false }
        if let canSaveAmount { return canSaveAmount(currentCents) }
        return true
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                EntryScrimView(motion: motion, color: DS.Color.scrim, close: cancel).ignoresSafeArea()
                panel(bottom: geometry.safeAreaInsets.bottom)
                    .modifier(EntrySheetPositionModifier(motion: motion, reduced: reduced, onClose: close))
            }.ignoresSafeArea(.container, edges: .bottom)
        }.accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal).accessibilityAction(.escape, cancel)
            .accessibilityIdentifier(identifier)
    }

    private func panel(bottom: CGFloat) -> some View {
        VStack(spacing: DS.Space.s8) {
            VStack(spacing: DS.Space.s4) {
                Capsule(style: .continuous).fill(DS.Color.grabber)
                    .frame(width: HomeSpec.sheetGrabberWidth, height: DS.Size.barCalm)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DS.Space.s4)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(coordinateSpace: .global).onChanged { motion.drag($0) }
                        .onEnded { motion.release($0, reduced: reduced, onClose: close) })
                    .accessibilityHidden(true)
                HStack {
                    Button(action: cancel) {
                        DSIconView(icon: .close, size: DS.Size.icon, color: DS.Color.ink3)
                            .frame(width: DS.Size.tapMin, height: DS.Size.tapMin).contentShape(Rectangle())
                    }.dsPressStyle().accessibilityLabel("取消").accessibilityIdentifier("cancel" + suffix)
                    Text(title).dsText(DS.Font.tTitle).foregroundStyle(DS.Color.ink).frame(maxWidth: .infinity)
                    if deletable {
                        Button { save(nil) } label: {
                            Text("删除").dsText(DS.Font.tLabelStrong).foregroundStyle(DS.Color.warnInk)
                                .frame(minWidth: DS.Size.tapMin, minHeight: DS.Size.tapMin).contentShape(Rectangle())
                        }.dsPressStyle().accessibilityIdentifier("delete" + suffix)
                    } else {
                        Color.clear.frame(width: DS.Size.tapMin, height: DS.Size.tapMin)
                    }
                }
                Text(SettingsDisplay.typed(expression.formattedDisplay)).dsText(DS.Font.nDetail)
                    .foregroundStyle(currentCents > 0 && !saveEnabled ? DS.Color.warnInk : DS.Color.ink)
                    .lineLimit(1).minimumScaleFactor(HomeSpec.numberMinimumScale).accessibilityIdentifier(identifier + "Amount")
                accessory(currentCents)
            }
            DSKeypad(canSave: saveEnabled, onKey: press, onSave: {
                if let amount = expression.evaluatedCents, saveEnabled { save(amount) }
            }).clipShape(.rect(cornerRadius: DS.Radius.m, style: .continuous))
                .sensoryFeedback(DSMotion.Haptic.save, trigger: saves)
        }.padding(.horizontal, DS.Space.s16).padding(.top, DS.Space.s12)
            .padding(.bottom, max(DS.Space.s12, bottom))
            .dsSurface(DS.Color.raised, radius: DS.Radius.sheet)
    }

    private func cancel() { motion.close(reduced: reduced, onClose: close) }

    private func save(_ amount: Int64?) {
        guard !motion.closing, commit(amount) else { return }
        if amount != nil { saves += 1 }
        motion.close(reduced: reduced, sealed: true, onClose: close)
    }

    private func press(_ key: String) {
        if replaceAmount && (key.first?.isNumber == true || key == ".") { expression.reset() }
        replaceAmount = false
        expression.press(key)
    }
}

extension AmountKeypadOverlay where Accessory == EmptyView {
    init(title: String, initial: Int64, identifier: String, deletable: Bool = false,
         close: @escaping () -> Void, commit: @escaping (Int64?) -> Bool) {
        self.init(title: title, initial: initial, identifier: identifier, deletable: deletable,
                  canSaveAmount: nil, close: close, commit: commit) { _ in EmptyView() }
    }
}
