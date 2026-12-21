import Core
import SwiftUI

struct SettingsView: View {
    let coordinator: EngineCoordinator
    @Bindable var preferences: PreferencesStore
    let onOpenWizard: () -> Void

    private var soloUnlockHelpText: String {
        if preferences.capsBehavior == .disabled {
            return "대문자 잠금 완전 끄기 모드에서는 대문자 잠금이 사용되지 않습니다."
        }
        if preferences.capsBehavior == .holdToLock {
            return "길게 눌러 잠금 모드에서는 다시 길게 눌러 대문자 잠금을 해제합니다."
        }
        if !coordinator.isTier1Active {
            return "Tier 0(무권한 커널 직결) 모드에서는 단독 Caps Lock이 커널 단축키로 직결되므로 Shift + Caps Lock으로만 잠금을 해제할 수 있습니다. (Tier 1 활성 시 지원)"
        }
        return "대문자가 잠긴 상태에서 단독 탭 시 잠금을 풀고 입력 소스를 전환합니다."
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                StatusHeaderCard(coordinator: coordinator)

                behaviorSectionCard

                timingAndControlsCard

                interfaceAndStartupCard

                engineStatusCard

                ConflictDiagnosticsSection(coordinator: coordinator)

                footerRow
            }
            .padding(.horizontal, 22)
            .padding(.top, 14)
            .padding(.bottom, 20)
        }
        .frame(width: 540, height: 660)
    }

    // MARK: - Behavior Section

    private var behaviorSectionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("대문자 잠금 모드", systemImage: "capslock")
                .font(.system(size: 13, weight: .semibold))

            CapsBehaviorPickerCards(
                selection: $preferences.capsBehavior,
                holdThresholdMs: preferences.holdThresholdMs
            )
        }
        .capSnapCard(padding: 15)
    }

    // MARK: - Timing & Guard Fine-Tuning

    private var timingAndControlsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("타이밍 및 잠금 세부 설정", systemImage: "slider.horizontal.3")
                .font(.system(size: 13, weight: .semibold))

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Shift 오버랩 방어 시간")
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Text("\(preferences.shiftOverlapGuardMs)ms")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.primary.opacity(0.07))
                        )
                }

                Slider(
                    value: Binding(
                        get: { Double(preferences.shiftOverlapGuardMs) },
                        set: { preferences.shiftOverlapGuardMs = UInt64($0.rounded()) }
                    ),
                    in: 0...250,
                    step: 10
                )
                .disabled(preferences.capsBehavior != .shiftCapsLock)

                Text("영문 대문자 타이핑 직후 Shift에서 손이 떨어지기 전에 Caps Lock을 눌렀을 때 한영 전환으로 보정합니다. (0ms에서 250ms)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Divider().opacity(0.45)

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("길게 눌러 잠금(홀드) 기준 시간")
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Text("\(preferences.holdThresholdMs)ms")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.primary.opacity(0.07))
                        )
                }

                Slider(
                    value: Binding(
                        get: { Double(preferences.holdThresholdMs) },
                        set: { preferences.holdThresholdMs = UInt64($0.rounded()) }
                    ),
                    in: 250...700,
                    step: 25
                )
                .disabled(preferences.capsBehavior != .holdToLock)

                Text("길게 눌러 잠금 모드에서 대문자 잠금이 발동하는 유지 시간입니다. (250ms에서 700ms)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Divider().opacity(0.45)

            // M1: Tier 0 registers Shift+FKey only; expose active toggle only when Tier 1 + shiftCapsLock is active.
            Toggle(
                isOn: Binding(
                    get: {
                        coordinator.isUnlockOnSoloPressSupported && preferences.unlockOnSoloPress
                    },
                    set: { newValue in
                        if coordinator.isUnlockOnSoloPressSupported {
                            preferences.unlockOnSoloPress = newValue
                        }
                    }
                )
            ) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("단독 Caps Lock 입력 시 대문자 잠금 해제")
                            .font(.system(size: 12.5, weight: .medium))
                        if !coordinator.isTier1Active {
                            Text("Tier 1 전용")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.secondary.opacity(0.14)))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(soloUnlockHelpText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .disabled(!coordinator.isUnlockOnSoloPressSupported)
        }
        .capSnapCard(padding: 15)
    }

    // MARK: - HUD, Self-Healing & Login Item

    private var interfaceAndStartupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("화면 표시 및 자동 보호", systemImage: "sparkles.rectangle.stack")
                .font(.system(size: 13, weight: .semibold))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("전환 플로팅 HUD 캡슐 표시")
                        .font(.system(size: 12.5, weight: .medium))
                    Text("포커스를 빼앗지 않는 상단 반투명 캡슐로 한/EN 및 CAPS 상태를 표시합니다.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("미리보기") {
                    coordinator.hudController.show(.language(badge: coordinator.currentBadgeText))
                }
                .controlSize(.small)
                Toggle("", isOn: $preferences.hudEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            Divider().opacity(0.45)

            Toggle(isOn: $preferences.autoSanitizeStuckCaps) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("비정상 대문자 잠금 고착 자동 소거")
                        .font(.system(size: 12.5, weight: .medium))
                    Text("잠자기 복귀나 입력기 전환 시 의도치 않게 켜진 하드웨어 Caps Lock을 즉시 해제합니다.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)

            Divider().opacity(0.45)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("로그인 시 CapSnap 자동 시작")
                        .font(.system(size: 12.5, weight: .medium))
                    Text("macOS 로그인 항목에 등록해 부팅 직후 자동으로 매핑을 활성화합니다.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if coordinator.launchAtLoginRequiresApproval {
                    Button("허용 설정") {
                        coordinator.openLoginItemsSettings()
                    }
                    .controlSize(.small)
                }
                Toggle(
                    "",
                    isOn: Binding(
                        get: { coordinator.isLaunchAtLoginEnabled },
                        set: { coordinator.setLaunchAtLogin($0) }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
            }
        }
        .capSnapCard(padding: 15)
    }

    // MARK: - Runtime Engine & Permission Details

    private var engineStatusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("엔진 상태 및 권한 정보", systemImage: "cpu")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(coordinator.isPaused ? "엔진 재개" : "일시 중지") {
                    coordinator.togglePause()
                }
                .controlSize(.small)

                Button("지금 복구") {
                    coordinator.unstickCapsLockNow()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow {
                    Text("동작 계층")
                        .foregroundStyle(.secondary)
                    Text(coordinator.tierSummaryTitle)
                        .fontWeight(.medium)
                }
                GridRow {
                    Text("HID 키 매핑")
                        .foregroundStyle(.secondary)
                    if coordinator.isResolutionUnavailable || coordinator.engineApplyError != nil {
                        Text(coordinator.mappingSummaryText)
                            .foregroundStyle(.red)
                            .fontWeight(.medium)
                    } else {
                        Text("\(coordinator.mappingSummaryText) (단축키 슬롯 \(coordinator.activeSymbolicSlot.rawValue)번)")
                            .fontWeight(.medium)
                    }
                }
                GridRow {
                    Text("활성 입력 소스")
                        .foregroundStyle(.secondary)
                    Text("\(coordinator.currentSourceName) · 총 \(coordinator.enabledInputSourceCount)개 활성")
                        .fontWeight(.medium)
                }
                GridRow {
                    Text("이벤트 전송 권한")
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        if coordinator.hasPostEventPermission {
                            Text("승인됨")
                                .foregroundStyle(.green)
                                .fontWeight(.semibold)
                        } else if coordinator.isTier0Active && preferences.capsBehavior != .holdToLock && coordinator.enabledInputSourceCount <= 2 {
                            Text("불필요 (Tier 0 무권한 직결)")
                                .foregroundStyle(.secondary)
                        } else {
                            Text(coordinator.isResolutionUnavailable ? "미승인 (권한 승인 필요)" : "미승인 (Tier 0 안전 폴백 동작 중)")
                                .foregroundStyle(coordinator.isResolutionUnavailable ? .red : .orange)
                            Button("권한 요청") {
                                coordinator.requestPostEventPermission()
                            }
                            .controlSize(.mini)
                            Button("손쉬운 사용 설정") {
                                coordinator.openAccessibilityPrivacySettings()
                            }
                            .controlSize(.mini)
                        }
                    }
                }
            }
            .font(.system(size: 12))

            if let fallbackReason = coordinator.currentResolution?.fallbackReason {
                let isUnavailable = coordinator.isResolutionUnavailable
                HStack(spacing: 7) {
                    Image(systemName: isUnavailable ? "xmark.octagon.fill" : "info.circle.fill")
                        .foregroundStyle(isUnavailable ? .red : .orange)
                    Text(fallbackReason)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill((isUnavailable ? Color.red : Color.orange).opacity(0.09))
                )
            }
        }
        .capSnapCard(padding: 15)
    }

    // MARK: - Footer

    private var footerRow: some View {
        HStack {
            Text("CapSnap 0.1.0 · SobaLabs (sobamemil/capsnap)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            Button("설정 마법사 다시 열기") {
                onOpenWizard()
            }
            .buttonStyle(.link)
            .font(.system(size: 11.5))
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }
}
