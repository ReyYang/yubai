import SwiftUI
import YubaiCore
import YubaiDesignSystem
#if os(iOS)
import UIKit
#endif

/// YHU-18 密钥行内填入: the 密钥 row turns into the field; Return or 连接 checks the key with DeepSeek before it is kept.
/// A failure stays on the row (warn border, reason, 重新连接); leaving the row after a failure keeps the old key.
struct APIKeyRow: View {
    /// Bumped by the page when 云端 AI is switched on without a key: start typing here.
    let editRequest: Int
    /// The switch asked for the key, so a saved key also turns 云端 AI on.
    let enabling: Bool
    let hint: String
    let warning: String?
    /// Hold the saved key's row: 测试连接 / 删除密钥.
    var onHold: (() -> Void)? = nil
    let onSaved: () -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.dsReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editing = false
    @State private var key = ""
    @State private var verifying = false
    @State private var verifyError: DeepSeekKeyCheckResult?
    @State private var pulse = 0
    @State private var saved = 0
    @State private var submitting = false
    @State private var verifyTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    private var clean: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool { clean.hasPrefix("sk-") && clean.count > SettingsSpec.keyPrefix + SettingsSpec.keySuffix }

    var body: some View {
        Group {
            if editing { field } else { rest }
        }
        .sensoryFeedback(DSMotion.Haptic.save, trigger: saved)
        .onChange(of: editRequest) { _, _ in begin() }
        .onDisappear { verifyTask?.cancel(); verifyTask = nil }
    }

    private var rest: some View {
        InlineEditLayout(separator: false) {
            Text("密钥").dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink)
        } value: {
            Text(warning ?? hint).dsText(DS.Font.tBody).monospacedDigit()
                .foregroundStyle(warning == nil ? DS.Color.ink3 : DS.Color.warnInk).lineLimit(1)
        }
        .onTapGesture(perform: begin)
        .onLongPressGesture { onHold?() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("密钥")
        .accessibilityValue(warning ?? hint)
        .accessibilityHint("填入密钥")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { begin() }
        .accessibilityIdentifier("openCloudKey")
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: DS.Space.s8) {
            InlineEditLayout(separator: false) {
                Text("密钥").dsText(DS.Font.tBody).foregroundStyle(DS.Color.ink)
            } value: {
                HStack(spacing: DS.Space.s8) {
                    DSRowField(label: "密钥", text: $key, prompt: "sk-", font: SettingsSpec.key, submitLabel: .go, plain: true,
                               focus: $focused, identifier: "apiKeyField",
                               onSubmit: { submitting = true; connect() }, onEscape: giveUp)
                        .disabled(verifying)
                    if verifying {
                        APIKeyBreathingDots(color: DS.Color.accentInk)
                            .accessibilityLabel("验证连接中")
                            .accessibilityIdentifier("apiKeySave")
                    } else {
                        Button(action: connect) {
                            Text(verifyError == nil ? "连接" : "重新连接").dsText(DS.Font.tLabelStrong)
                                .foregroundStyle(valid ? DS.Color.accentInk : DS.Color.chevron)
                                .frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                        }
                        .dsPressStyle().disabled(!valid).fixedSize()
                        .accessibilityIdentifier("apiKeySave")
                    }
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                    .strokeBorder(verifyError == nil ? DS.Color.accent : DS.Color.warn, lineWidth: DS.Stroke.focus)
                    .padding(.leading, -DS.Space.s8)
                    .padding(.trailing, SettingsSpec.cardInset - DS.Space.s8)
                    .padding(.vertical, DS.Space.s4)
                    .allowsHitTesting(false)
            }
            .modifier(EntryShake(trigger: pulse))
            if let verifyError {
                HStack(spacing: DS.Space.s8) {
                    HStack(spacing: DS.Space.s4) {
                        DSIconView(icon: .warning, size: SettingsSpec.problemIcon, color: DS.Color.warnInk)
                        Text(APIKeyRow.reason(verifyError)).dsText(DS.Font.tSub).foregroundStyle(DS.Color.warnInk)
                    }.dsFillWidth()
                    if verifyError == .network {
                        Button(action: forceSave) {
                            Text("仍然保存").dsText(DS.Font.tSubStrong).foregroundStyle(DS.Color.warnStrong)
                                .frame(minHeight: DS.Size.tapMin).contentShape(Rectangle())
                        }.dsPressStyle().fixedSize().accessibilityIdentifier("apiKeyForceSave")
                    }
                }
                .padding(.trailing, SettingsSpec.cardInset)
                .padding(.bottom, DS.Space.s4)
                .accessibilityIdentifier("apiKeyFeedback")
                .transition(.opacity)
            }
        }
        .animation(DSMotion.animation(.layout, reduceMotion: reduced), value: verifyError)
        .onChange(of: key) { _, _ in if verifyError != nil { verifyError = nil } }
        .onChange(of: focused) { _, isFocused in
            guard !isFocused else { return }
            if submitting {
                submitting = false
                if verifyError != nil || (!clean.isEmpty && !valid) { focused = true }
                return
            }
            leave()
        }
    }

    // MARK: Actions

    private func begin() {
        guard !editing else { return }
        key = ""; verifyError = nil; editing = true
        if let fixture = store.settingsFixture, !fixture.hasSavedKey { key = fixture.apiKey ?? "" }
        focused = true
    }

    /// Leaving the row: a well-formed key is still checked; anything else keeps the saved key.
    private func leave() {
        if verifying { return }
        if valid && verifyError == nil { connect(); return }
        end()
    }

    private func giveUp() {
        verifyTask?.cancel(); verifyTask = nil
        verifying = false; submitting = false
        end()
    }

    private func end() {
        key = ""; verifyError = nil; focused = false
        editing = false
    }

    private func connect() {
        guard valid, !verifying else {
            if !valid && clean.isEmpty { end() }
            return
        }
        let value = clean
        if store.settingsFixture != nil {
            finish(health: .connected, toast: "已连上 DeepSeek"); return
        }
        verifying = true; verifyError = nil
        verifyTask?.cancel()
        verifyTask = Task {
            let result = await DeepSeekClient(configuration: DeepSeekConfiguration(apiKey: value)).verifyKey()
            guard !Task.isCancelled else { verifying = false; return }
            if case .connected = result {
                await persist(value, health: .connected, toast: "已连上 DeepSeek")
            } else {
                verifying = false
                verifyError = result
                pulse &+= 1
                focused = true
                AccessibilityNotification.Announcement("密钥，" + APIKeyRow.reason(result)).post()
            }
        }
    }

    private func forceSave() {
        guard valid, !verifying else { return }
        let value = clean
        verifying = true
        Task { await persist(value, health: .unverified, toast: "已离线保存") }
    }

    private func persist(_ value: String, health: CloudKeyHealth, toast: String) async {
        defer { verifying = false }
        do { try await Task.detached(priority: .userInitiated) { try APIKeyStore.shared.save(value) }.value }
        catch { store.navigation.error = error.localizedDescription; return }
        IntelligenceRuntime.cloud.clearUnavailable()
        IntelligenceRuntime.cloud.refresh(); await IntelligenceRuntime.cloud.waitForRefresh()
        IntelligenceRuntime.cloud.setKeyHealth(health)
        finish(health: health, toast: toast)
    }

    private func finish(health: CloudKeyHealth, toast: String) {
        store.ask.clearFailure()
        if enabling || !store.ledger.preferences.cloudAIEnabled {
            store.update("云端 AI", entryMotion: false, showToast: false) { $0.preferences.cloudAIEnabled = true }
        }
        saved &+= 1
        store.navigation.toast = toast
        end()
        onSaved()
    }

    static func reason(_ result: DeepSeekKeyCheckResult) -> String {
        switch result {
        case .unauthorized: return "密钥无效"
        case .insufficientBalance: return "账号余额不足"
        case .network: return "连不上 DeepSeek"
        case .serverError, .invalidResponse: return "验证失败"
        case .connected: return ""
        }
    }
}

/// 三点呼吸: the key is being checked.
struct APIKeyBreathingDots: View {
    let color: Color
    var body: some View {
        HStack(spacing: SettingsSpec.keyDotGap) {
            Circle().fill(color).frame(width: SettingsSpec.keyDotSize, height: SettingsSpec.keyDotSize)
            Circle().fill(color).frame(width: SettingsSpec.keyDotSize, height: SettingsSpec.keyDotSize)
            Circle().fill(color).frame(width: SettingsSpec.keyDotSize, height: SettingsSpec.keyDotSize)
        }.dsBreathe()
    }
}
