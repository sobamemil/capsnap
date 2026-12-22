import AppKit
import Core
import SwiftUI

struct SettingsView: View {
    let coordinator: EngineCoordinator
    @Bindable var preferences: PreferencesStore
    let onOpenWizard: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var showDiagnostics = false

    private let contentWidth: CGFloat = 400
    private let contentHeight: CGFloat = 506

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let issue = activeIssue {
                    groupedSection {
                        groupedRow {
                            issueRow(issue)
                        }
                    }
                }

                groupedSection {
                    groupedRow {
                        capsLockToggleRow
                    }
                    sectionDivider
                    groupedRow {
                        capsBehaviorRow
                    }
                    if preferences.capsBehavior == .holdToLock {
                        sectionDivider
                        groupedRow {
                            holdThresholdRow
                        }
                    }
                }

                groupedSection {
                    groupedRow {
                        hudToggleRow
                    }
                    if preferences.hudEnabled {
                        sectionDivider
                        groupedRow {
                            styleRow
                        }
                        sectionDivider
                        groupedRow {
                            fullscreenRow
                        }
                    }
                    sectionDivider
                    groupedRow {
                        feedbackRow
                    }
                    sectionDivider
                    groupedRow {
                        menuBarBlock
                    }
                    sectionDivider
                    groupedRow {
                        launchAtLoginRow
                    }
                    if coordinator.launchAtLoginRequiresApproval {
                        sectionDivider
                        groupedRow {
                            loginApprovalRow
                        }
                    }
                    if coordinator.launchAtLoginError != nil {
                        sectionDivider
                        groupedRow {
                            loginFailureRow
                        }
                    }
                }

                groupedSection {
                    groupedRow {
                        diagnosticsHeaderRow
                    }
                    if showDiagnostics {
                        sectionDivider
                        groupedRow {
                            diagnosticsContent
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(width: contentWidth, height: contentHeight)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.12), value: preferences.hudEnabled)
        .onDisappear {
            coordinator.cancelHUDPreview()
        }
    }

    // MARK: - Layout Building Blocks

    private func groupedSection<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.black.opacity(0.035))
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            }
    }

    private func groupedRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
    }

    private var sectionDivider: some View {
        Color.clear
            .frame(height: 1)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.primary.opacity(0.055))
                    .frame(height: 1.0 / max(1.0, displayScale))
            }
            .padding(.horizontal, 10)
    }

    private func trailingPicker<Value: Hashable, Content: View>(
        _ title: String,
        selection: Binding<Value>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Picker(title, selection: selection, content: content)
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)
            .fixedSize()
    }

    // MARK: - Behavior Rows

    private var capsLockToggleRow: some View {
        Toggle(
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
        ) {
            HStack(spacing: 0) {
                Text("Caps Lock으로 한영 전환")
                Spacer(minLength: 0)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .frame(minHeight: 28)
    }

    private var capsBehaviorRow: some View {
        descriptionPickerRow(
            title: "대문자 잠금",
            selection: $preferences.capsBehavior,
            help: behaviorHelpText
        ) {
            Text("Shift + Caps Lock").tag(CapsLockBehavior.shiftCapsLock)
            Text("사용 안 함").tag(CapsLockBehavior.disabled)
            Text("길게 누르기").tag(CapsLockBehavior.holdToLock)
        }
    }

    private var holdThresholdRow: some View {
        HStack(spacing: 10) {
            Text("누르는 시간")
            Spacer(minLength: 8)
            Slider(
                value: Binding(
                    get: { Double(preferences.holdThresholdMs) },
                    set: { preferences.holdThresholdMs = UInt64($0.rounded()) }
                ),
                in: 250...700,
                step: 50
            )
            .controlSize(.small)
            .frame(width: 132)

            Text(String(format: "%.2f초", Double(preferences.holdThresholdMs) / 1000.0))
                .font(.body.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 46, alignment: .trailing)
        }
        .frame(minHeight: 28)
    }

    // MARK: - Display & Launch Rows

    private var hudToggleRow: some View {
        Toggle(isOn: $preferences.hudEnabled) {
            HStack(spacing: 0) {
                Text("전환할 때 화면에 표시")
                Spacer(minLength: 0)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .frame(minHeight: 28)
    }

    private var styleRow: some View {
        HStack(spacing: 6) {
            Text("스타일")
            Spacer(minLength: 4)
            NativePopupPicker(
                options: HUDTheme.allCases.map {
                    NativePopupPicker<HUDTheme>.Option(value: $0, label: themeLabel(for: $0))
                },
                selection: $preferences.hudTheme,
                accessibilityLabel: "스타일"
            )
            .frame(width: 156, height: 20)

            Button {
                coordinator.previewHUD(screen: NSApp.keyWindow?.screen)
            } label: {
                Text("미리보기")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(width: 68)
        }
        .padding(.leading, 12)
        .frame(minHeight: 28)
    }

    private var fullscreenRow: some View {
        Toggle(isOn: $preferences.hideHUDInFullscreen) {
            HStack(spacing: 0) {
                Text("전체화면에서는 숨기기")
                    .padding(.leading, 12)
                Spacer(minLength: 0)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .frame(minHeight: 28)
    }

    private var feedbackRow: some View {
        descriptionPickerRow(
            title: "전환 피드백",
            selection: $preferences.feedbackMode,
            help: "전환할 때 짧은 소리나 트랙패드 진동으로 알려줘요."
        ) {
            Text("사용 안 함").tag(SwitchFeedbackMode.none)
            Text("소리").tag(SwitchFeedbackMode.sound)
            Text("진동").tag(SwitchFeedbackMode.haptic)
            Text("소리 + 진동").tag(SwitchFeedbackMode.soundAndHaptic)
        }
    }

    private var menuBarBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("메뉴 막대 아이콘")
                Spacer(minLength: 8)
                trailingPicker("메뉴 막대 아이콘", selection: $preferences.menuBarIconMode) {
                    Text("심볼 (⇪)").tag(MenuBarIconMode.symbol)
                    Text("언어 (한·A)").tag(MenuBarIconMode.language)
                    Text("숨기기").tag(MenuBarIconMode.hidden)
                }
            }
            .frame(minHeight: 28)

            if preferences.menuBarIconMode == .hidden {
                Text("숨겨도 Spotlight에서 CapSnap을 다시 열면 설정 창이 열려요.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(minHeight: 14, alignment: .leading)
                    .padding(.bottom, 2)
            }
        }
    }

    private var launchAtLoginRow: some View {
        Toggle(
            isOn: Binding(
                get: { coordinator.isLaunchAtLoginEnabled },
                set: { coordinator.setLaunchAtLogin($0) }
            )
        ) {
            HStack(spacing: 0) {
                Text("로그인 시 자동 실행")
                Spacer(minLength: 0)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .frame(minHeight: 28)
    }

    private var loginApprovalRow: some View {
        HStack(spacing: 8) {
            Text("시스템 설정 > 로그인 항목에서 허용해 주세요.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button("열기") {
                coordinator.openLoginItemsSettings()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.vertical, 4)
        .frame(minHeight: 28)
    }

    private var loginFailureRow: some View {
        Text("자동 실행을 설정하지 못했어요. 시스템 설정에서 직접 추가해 주세요.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 28)
    }

    private var diagnosticsHeaderRow: some View {
        Button {
            if reduceMotion {
                showDiagnostics.toggle()
            } else {
                withAnimation(.easeInOut(duration: 0.12)) {
                    showDiagnostics.toggle()
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(showDiagnostics ? 90 : 0))
                    .frame(width: 10)

                Text("진단 정보 보기")
                    .font(.body)
                    .foregroundStyle(.primary)

                Spacer(minLength: 4)

                Text(versionLabel)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("진단 정보 보기")
        .accessibilityValue(showDiagnostics ? "펼침" : "접힘")
    }

    private func descriptionPickerRow<Value: Hashable, Content: View>(
        title: String,
        selection: Binding<Value>,
        help: String,
        @ViewBuilder options: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(title)
                Spacer(minLength: 8)
                trailingPicker(title, selection: selection, content: options)
            }
            .frame(minHeight: 20)

            Text(help)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 42)
    }

    private var versionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return "CapSnap \(version ?? "1.0")"
    }

    private func themeLabel(for theme: HUDTheme) -> String {
        switch theme {
        case .minimal: return "기본"
        case .mechanicalSwitcher: return "기계식 스위처"
        case .splitFlap: return "공항 스플릿 플랩"
        case .notchMochiCat: return "노치 찹쌀떡 냥이"
        case .pixelShiba: return "픽셀 시바"
        case .mochiKeycap: return "모찌 키캡"
        case .postageStamp: return "우표 스탬프"
        }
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
                perform: { coordinator.openModifierKeysSettings() }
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
        .padding(.vertical, 6)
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

                Spacer(minLength: 0)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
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
        .frame(maxWidth: .infinity)
    }
}

private struct NativePopupPicker<Value: Hashable>: NSViewRepresentable {
    struct Option {
        let value: Value
        let label: String
    }

    let options: [Option]
    @Binding var selection: Value
    let accessibilityLabel: String

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.controlSize = .small
        button.font = .systemFont(ofSize: 13)
        button.target = context.coordinator
        button.action = #selector(Coordinator.selectionChanged(_:))
        button.setAccessibilityLabel(accessibilityLabel)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        let labels = options.map(\.label)
        if context.coordinator.labels != labels {
            button.removeAllItems()
            button.addItems(withTitles: labels)
            context.coordinator.labels = labels
        }
        if let index = options.firstIndex(where: { $0.value == selection }),
           button.indexOfSelectedItem != index {
            button.selectItem(at: index)
        }
        button.setAccessibilityLabel(accessibilityLabel)
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: NativePopupPicker
        var labels: [String] = []

        init(_ parent: NativePopupPicker) {
            self.parent = parent
        }

        @objc func selectionChanged(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            guard index >= 0, index < parent.options.count else { return }
            let value = parent.options[index].value
            if parent.selection != value {
                parent.selection = value
            }
        }
    }
}
