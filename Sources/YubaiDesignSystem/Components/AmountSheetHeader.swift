import SwiftUI

public struct AmountPreset: Identifiable, Equatable {
    public var id: String
    public var title: String
    public var amount: Int64
    public var identifier = ""
}

public struct AmountSheetRow: Identifiable, Equatable {
    public var label: String
    public var value: String
    public var amber = false
    public var id: String { label }
}

/// 半屏记金额：标题、两颗现成数、大金额、最多两行结果、数字键盘。
/// 超支补法、发工资、账单付了、算式页就地改共用。金额状态由调用方的 `EntryKeypad` 持有。
/// Numeric sheets keep the title and its monetary fact beside the keypad.
public struct AmountSheetHeader: View {
    public let title: String
    public var subtitle: String? = nil
    public let cancel: () -> Void
    public var body: some View {
        VStack(alignment: .leading, spacing: YubaiSpace.space4) {
            ManualSheetHeader(title: title, showsAction: false, cancel: cancel, action: {})
            if let subtitle { Text(subtitle).yubaiFont(YubaiFont.caption).foregroundStyle(YubaiColor.labelSecondary) }
        }
    }
    public init(title: String, subtitle: String? = nil, cancel: @escaping () -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.cancel = cancel
    }
}
