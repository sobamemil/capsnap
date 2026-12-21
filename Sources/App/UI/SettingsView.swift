import Core
import SwiftUI

struct SettingsView: View {
    let coordinator: EngineCoordinator
    @Bindable var preferences: PreferencesStore
    let onOpenWizard: () -> Void

    @State private var showDiagnostics = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if let issue = activeIssue {
                    Section {
                        issueRow(issue)
                    }
                }

                Section {
                    Toggle(
                        "Caps Lock으로 한영 전환",
                        isOn: Binding(
                            get: { !coordinator.isPaused },
                            set: { enabled in
                                if enabled {
                                    coordinator.resume()
                                } else {
                                    coordinator.pause()
                                }
                            }
                        )
                    )
                    .toggleStyle(.switch)

                    VStack(alignment: .leading, spacing: 4) {
                        Picker("대문자 잠금", selection: $preferences.capsBehavior) {
                            Text("Shift + Caps Lock").tag(CapsLockBehavior.shiftCapsLock)
                            Text("사용 안 함").tag(CapsLockBehavior.disabled)
                            Text("길게 누르기").tag(CapsLockBehavior.holdToLock)
                        }
                        .pickerStyle(.menu)

                        Text(behaviorHelpText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if preferences.capsBehavior == .holdToLock {
                        LabeledContent("누르는 시간") {
                            HStack(spacing: 10) {
                                Slider(
                                    value: Binding(
                                        get: { Double(preferences.holdThresholdMs) },
                                        set: { preferences.holdThresholdMs = UInt64($0.rounded()) }
                                    ),
                                    in: 250...700,
                                    step: 50
                                )
                                .frame(width: 132)

                                Text(String(format: "%.2f초", Double(preferences.holdThresholdMs) / 1000.0))
                                    .font(.body.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 46, alignment: .trailing)
                            }
                        }
                    }
                }

                Section {
                    Toggle(
                        isOn: Binding(
                            get: { preferences.hudEnabled },
                            set: { newValue in
                                let wasEnabled = preferences.hudEnabled
                                preferences.hudEnabled = newValue
                                if !wasEnabled && newValue {
                                    coordinator.hudController.show(.language(badge: coordinator.currentBadgeText))
                                }
                            }
                        )
                    ) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("전환할 때 화면에 표시")
                            Text("한영이 바뀔 때 화면 위쪽에 잠깐 알려줘요.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)

                    Toggle(
                        "로그인 시 자동 실행",
                        isOn: Binding(
                            get: { coordinator.isLaunchAtLoginEnabled },
                            set: { coordinator.setLaunchAtLogin($0) }
                        )
                    )
                    .toggleStyle(.switch)

                    if coordinator.launchAtLoginRequiresApproval {
                        HStack(spacing: 8) {
                            Text("시스템 설정 > 로그인 항목에서 허용해 주세요.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 4)
                            Button("열기") {
                                coordinator.openLoginItemsSettings()
                            }
                            .controlSize(.small)
                        }
                    }

                    if coordinator.launchAtLoginError != nil {
                        Text("자동 실행을 설정하지 못했어요. 시스템 설정에서 직접 추가해 주세요.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    DisclosureGroup("진단 정보 보기", isExpanded: $showDiagnostics) {
                        diagnosticsContent
                    }
                }
            }
            .formStyle(.grouped)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, -2)

            Divider()

            Text("CapSnap 0.1.0")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
                .padding(.bottom, 10)
        }
        .frame(width: 400)
    }

    // MARK: - Conditional Issue Row

    private struct IssueBanner {
        let text: String
        let buttonTitle: String
        let isBlocking: Bool
        let perform: () -> Void
    }

    private var activeIssue: IssueBanner? {
        guard !coordinator.isPaused else { return nil }
        let kinds = Set(coordinator.conflicts.map(\.kind))

        if kinds.contains(.nativeCapsLockSwitchEnabled) {
            return IssueBanner(
                text: "macOS 기본 Caps Lock 전환이 켜져 있어 두 번 바뀔 수 있어요.",
                buttonTitle: "바로 끄기",
                isBlocking: false,
                perform: { coordinator.disableNativeCapsLockSwitchNow() }
            )
        }

        if kinds.contains(.systemModifierMapping) {
            return IssueBanner(
                text: "시스템 설정에서 Caps Lock이 다른 키로 바뀌어 있어요.",
                buttonTitle: "설정 열기",
                isBlocking: true,
                perform: {
                    if !coordinator.fixCapsLockModifierMapping() {
                        coordinator.openModifierKeysSettings()
                    }
                }
            )
        }

        if kinds.contains(.karabinerActive) {
            return IssueBanner(
                text: "Karabiner-Elements가 Caps Lock을 먼저 사용하고 있어요.",
                buttonTitle: "다시 확인",
                isBlocking: true,
                perform: { coordinator.refreshConflicts() }
            )
        }

        if kinds.contains(.competingAppRunning) {
            return IssueBanner(
                text: "다른 한영 전환 앱이 함께 실행 중이에요.",
                buttonTitle: "다시 확인",
                isBlocking: false,
                perform: { coordinator.refreshConflicts() }
            )
        }

        let requiresPermission = !coordinator.hasPostEventPermission
            && (preferences.capsBehavior == .holdToLock
                || coordinator.currentResolution?.requiresPostEventPermission == true)
        if requiresPermission {
            return IssueBanner(
                text: "이 방식을 쓰려면 손쉬운 사용 권한이 필요해요.",
                buttonTitle: "권한 허용",
                isBlocking: coordinator.isResolutionUnavailable,
                perform: {
                    coordinator.requestPostEventPermission()
                    if !coordinator.hasPostEventPermission {
                        coordinator.openAccessibilityPrivacySettings()
                    }
                }
            )
        }

        let mappingConflictKinds: Set<ConflictKind> = [
            .resolutionUnavailable,
            .symbolicHotKeyMismatch,
            .externalMappingSuspended,
            .foreignUserKeyMapping,
        ]
        let hasMappingConflict = !kinds.isDisjoint(with: mappingConflictKinds)
            || coordinator.engineApplyError != nil
            || coordinator.hasEngineFailure
        if hasMappingConflict {
            let isExternalSuspended = kinds.contains(.externalMappingSuspended)
            let isBlocking = coordinator.isResolutionUnavailable
                || coordinator.engineApplyError != nil
                || kinds.contains(.resolutionUnavailable)
            return IssueBanner(
                text: "다른 키보드 설정과 겹쳐 전환을 적용하지 못했어요.",
                buttonTitle: "다시 적용",
                isBlocking: isBlocking,
                perform: {
                    if isExternalSuspended {
                        coordinator.unstickCapsLockNow()
                    } else {
                        coordinator.reapplyWithManualOverride()
                    }
                }
            )
        }

        if coordinator.hasKeyboardWarning {
            return IssueBanner(
                text: "연결된 키보드에 설정을 적용하지 못했어요.",
                buttonTitle: "다시 적용",
                isBlocking: false,
                perform: { coordinator.unstickCapsLockNow() }
            )
        }

        return nil
    }

    private func issueRow(_ issue: IssueBanner) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(issue.isBlocking ? Color.red : Color.orange)

            Text(issue.text)
                .font(.callout)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button(issue.buttonTitle) {
                issue.perform()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    // MARK: - Behavior Help

    private var behaviorHelpText: String {
        switch preferences.capsBehavior {
        case .shiftCapsLock:
            return "Shift를 누른 채 Caps Lock을 누르면 대문자가 고정돼요."
        case .disabled:
            return "Caps Lock은 한영 전환에만 사용하고 대문자 잠금은 꺼둬요."
        case .holdToLock:
            return "Caps Lock을 잠깐 길게 누르면 대문자가 고정돼요."
        }
    }

    // MARK: - Diagnostics

    private var diagnosticsContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            diagnosticRow("현재 입력기", "\(coordinator.currentSourceName) (\(coordinator.enabledInputSourceCount)개 활성)")

            diagnosticRow("적용된 키보드", mappedKeyboardSummary)

            diagnosticRow("동작 방식", operationModeSummary)

            diagnosticRow("키 매핑", coordinator.mappingSummaryText, monospaced: true)

            diagnosticRow("손쉬운 사용 권한", coordinator.hasPostEventPermission ? "허용됨" : "미허용")

            detectedItemsRow

            HStack(spacing: 8) {
                Button("다시 적용") {
                    coordinator.unstickCapsLockNow()
                }
                .controlSize(.small)

                Button("초기 설정 다시 열기") {
                    onOpenWizard()
                }
                .controlSize(.small)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
    }

    private var mappedKeyboardSummary: String {
        var text = "\(coordinator.mappedKeyboardCount)대"
        if coordinator.failedKeyboardCount > 0 {
            text += ", 실패 \(coordinator.failedKeyboardCount)대"
        }
        return text
    }

    private var operationModeSummary: String {
        if coordinator.isPaused {
            return "일시 중지됨"
        }
        if coordinator.isResolutionUnavailable || coordinator.engineApplyError != nil {
            return "적용 보류"
        }
        if coordinator.isTier0Active {
            return "기본 방식 (권한 불필요)"
        }
        if coordinator.isTier1Active {
            return "확장 방식 (손쉬운 사용)"
        }
        return "대기 중"
    }

    @ViewBuilder
    private var detectedItemsRow: some View {
        if coordinator.conflicts.isEmpty {
            diagnosticRow("감지된 항목", "없음")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("감지된 항목")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(coordinator.conflicts) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(ConflictKoreanCopy.summary(for: item.kind))
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            conflictActions(for: item)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func conflictActions(for item: ConflictItem) -> some View {
        switch item.kind {
        case .nativeCapsLockSwitchEnabled:
            Button("바로 끄기") {
                coordinator.disableNativeCapsLockSwitchNow()
            }
            .controlSize(.small)

        case .systemModifierMapping:
            Button("한 번에 고치기") {
                coordinator.fixCapsLockModifierMapping()
            }
            .controlSize(.small)
            Button("설정 열기") {
                coordinator.openModifierKeysSettings()
            }
            .controlSize(.small)

        case .karabinerActive, .competingAppRunning:
            Button("다시 확인") {
                coordinator.refreshConflicts()
            }
            .controlSize(.small)

        case .resolutionUnavailable:
            if !coordinator.hasPostEventPermission
                && coordinator.currentResolution?.requiresPostEventPermission == true {
                Button("권한 허용") {
                    coordinator.requestPostEventPermission()
                }
                .controlSize(.small)
            } else {
                Button("다시 적용") {
                    coordinator.reapplyWithManualOverride()
                }
                .controlSize(.small)
            }

        case .externalMappingSuspended:
            Button("다시 적용") {
                coordinator.unstickCapsLockNow()
            }
            .controlSize(.small)

        case .foreignUserKeyMapping, .symbolicHotKeyMismatch:
            Button("다시 적용") {
                coordinator.reapplyWithManualOverride()
            }
            .controlSize(.small)
        }
    }

    private func diagnosticRow(_ title: String, _ value: String, monospaced: Bool = false) -> some View {
        LabeledContent {
            Text(value)
                .font(monospaced ? .caption.monospaced() : .caption)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
        } label: {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
