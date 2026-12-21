import Core
import SwiftUI

// MARK: - Card Surface Modifier

struct CapSnapCardModifier: ViewModifier {
    var paddingAmount: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(paddingAmount)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .shadow(color: .black.opacity(0.05), radius: 6, x: 0, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 1)
            )
    }
}

extension View {
    func capSnapCard(padding: CGFloat = 16) -> some View {
        modifier(CapSnapCardModifier(paddingAmount: padding))
    }
}

// MARK: - Top Status Header Card

struct StatusHeaderCard: View {
    let coordinator: EngineCoordinator

    private var statusInfo: (label: String, icon: String, color: Color) {
        if coordinator.isPaused {
            return ("일시 중지", "pause.circle.fill", .secondary)
        }
        if coordinator.hasBlockerConflict {
            return ("충돌 차단", "xmark.octagon.fill", .red)
        }
        if coordinator.hasEngineFailure {
            return ("적용 실패", "xmark.octagon.fill", .red)
        }
        if coordinator.hasKeyboardWarning {
            if coordinator.mappedKeyboardCount == 0 {
                return ("키보드 미적용", "exclamationmark.triangle.fill", .orange)
            }
            return ("일부 실패", "exclamationmark.triangle.fill", .orange)
        }
        if coordinator.hasWarningConflict {
            return ("주의 필요", "exclamationmark.triangle.fill", .orange)
        }
        return ("정상 동작", "checkmark.circle.fill", .green)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.accentColor,
                                    Color.accentColor.opacity(0.72),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 40, height: 40)
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
                        )

                    Text(coordinator.currentBadgeText)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("CapSnap")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                        if coordinator.isCapsLockEngaged {
                            Label("CAPS ON", systemImage: "capslock.fill")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.orange.opacity(0.18)))
                                .foregroundStyle(.orange)
                        }
                    }
                    Text("커널 HID 직결 0ms 한영 전환 엔진")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: 5) {
                    Image(systemName: statusInfo.icon)
                        .font(.system(size: 11, weight: .semibold))
                    Text(statusInfo.label)
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(statusInfo.color.opacity(0.14))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(statusInfo.color.opacity(0.28), lineWidth: 1)
                )
                .foregroundStyle(statusInfo.color)
            }

            Divider()
                .opacity(0.5)

            HStack(spacing: 8) {
                MetadataPill(
                    icon: coordinator.hasEngineFailure ? "exclamationmark.octagon.fill" : "bolt.fill",
                    text: coordinator.tierSummaryTitle,
                    tint: coordinator.hasEngineFailure
                        ? .red
                        : (coordinator.isTier0Active ? .accentColor : .purple)
                )
                MetadataPill(
                    icon: "arrow.left.arrow.right",
                    text: coordinator.mappingSummaryText,
                    tint: coordinator.hasKeyboardWarning ? .orange : .primary
                )
                Spacer(minLength: 0)
                Text("키보드 \(coordinator.mappedKeyboardCount)대 적용")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(
                        (!coordinator.isPaused && coordinator.mappedKeyboardCount == 0)
                            ? .orange
                            : .secondary
                    )
            }

            if let alertMessage = coordinator.statusAlertMessage {
                HStack(spacing: 7) {
                    Image(systemName: coordinator.hasEngineFailure ? "xmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(coordinator.hasEngineFailure ? .red : .orange)
                    Text(alertMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill((coordinator.hasEngineFailure ? Color.red : Color.orange).opacity(0.09))
                )
            }
        }
        .capSnapCard(padding: 15)
    }
}

private struct MetadataPill: View {
    let icon: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.primary.opacity(0.88))
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }
}

// MARK: - Caps Lock Behavior Selectable Cards

struct CapsBehaviorPickerCards: View {
    @Binding var selection: CapsLockBehavior
    let holdThresholdMs: UInt64

    var body: some View {
        VStack(spacing: 8) {
            BehaviorChoiceRow(
                behavior: .shiftCapsLock,
                isSelected: selection == .shiftCapsLock,
                icon: "capslock.fill",
                title: "Shift + Caps Lock",
                badge: "권장 · 무권한",
                subtitle: "단독 입력은 즉시 한영 전환, Shift와 함께 누를 때만 대문자 잠금"
            ) {
                selection = .shiftCapsLock
            }

            BehaviorChoiceRow(
                behavior: .disabled,
                isSelected: selection == .disabled,
                icon: "hand.raised.slash.fill",
                title: "대문자 잠금 완전 끄기",
                badge: "무권한",
                subtitle: "대문자 고착을 원천 차단하고 Caps Lock을 한영 전환 전용으로 고정"
            ) {
                selection = .disabled
            }

            BehaviorChoiceRow(
                behavior: .holdToLock,
                isSelected: selection == .holdToLock,
                icon: "timer",
                title: "길게 눌러 잠금 (\(holdThresholdMs)ms)",
                badge: "Tier 1 권한",
                subtitle: "누르는 즉시 한영 전환 후 \(holdThresholdMs)ms 이상 유지하면 대문자 잠금 및 언어 원복"
            ) {
                selection = .holdToLock
            }
        }
    }
}

private struct BehaviorChoiceRow: View {
    let behavior: CapsLockBehavior
    let isSelected: Bool
    let icon: String
    let title: String
    let badge: String
    let subtitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                        .frame(width: 34, height: 34)
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(badge)
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule()
                                    .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.07))
                            )
                            .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    }
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 4)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.35))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.accentColor.opacity(0.08)
                            : Color(nsColor: .controlBackgroundColor).opacity(0.55)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor : Color.primary.opacity(0.08),
                        lineWidth: isSelected ? 1.5 : 1.0
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Conflict Diagnostic Panel

struct ConflictDiagnosticsSection: View {
    let coordinator: EngineCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("충돌 및 환경 진단", systemImage: "stethoscope")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    coordinator.refreshConflicts()
                } label: {
                    Label("다시 검사", systemImage: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if coordinator.conflicts.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("감지된 충돌이 없습니다")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("보조 키, 가상 키보드, 타 전환 앱 및 시스템 단축키가 모두 정상 상태입니다.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(11)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.green.opacity(0.09))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.green.opacity(0.24), lineWidth: 1)
                )
            } else {
                VStack(spacing: 8) {
                    ForEach(coordinator.conflicts) { item in
                        ConflictItemRow(item: item, coordinator: coordinator)
                    }
                }
            }
        }
        .capSnapCard(padding: 15)
    }
}

private struct ConflictItemRow: View {
    let item: ConflictItem
    let coordinator: EngineCoordinator

    private var style: (color: Color, icon: String, badge: String) {
        switch item.severity {
        case .blocker:
            return (.red, "xmark.octagon.fill", "차단")
        case .warning:
            return (.orange, "exclamationmark.triangle.fill", "주의")
        case .info:
            return (.blue, "info.circle.fill", "안내")
        }
    }

    private var localizedCopy: (title: String, detail: String) {
        switch item.kind {
        case .systemModifierMapping:
            return (
                "시스템 보조 키(Modifier Keys)에서 Caps Lock이 변경됨",
                "시스템 설정 > 키보드 > 키보드 단축키 > 보조 키에서 Caps Lock을 기본값(Caps Lock)으로 복원해야 CapSnap이 키 이벤트를 받을 수 있습니다. (\(item.detail))"
            )
        case .karabinerActive:
            return (
                "Karabiner-Elements 가상 키보드 활성 감지",
                "Karabiner 드라이버가 커널 HID 앞에서 Caps Lock과 기능키를 먼저 가로채고 있습니다. Karabiner에서 Caps Lock 규칙을 해제하거나 종료해 주세요."
            )
        case .resolutionUnavailable:
            return (
                "단축키 또는 키 매핑을 안전하게 적용할 수 없음",
                "기존 사용자 단축키를 덮어쓰지 않기 위해 매핑 적용을 보류했습니다. (\(item.detail))"
            )
        case .competingAppRunning:
            return (
                "다른 한영 전환 앱이 동시에 실행 중",
                "중복 전환 방지를 위해 실행 중인 다른 전환 유틸리티를 종료해 주세요. (\(item.detail))"
            )
        case .nativeCapsLockSwitchEnabled:
            return (
                "macOS 기본 Caps Lock 한영 전환이 켜져 있음",
                "시스템 기본 전환이 함께 켜져 있으면 한영이 두 번 연속 바뀔 수 있습니다. 아래 버튼으로 즉시 끌 수 있습니다."
            )
        case .externalMappingSuspended:
            return (
                "외부 사용자 키 매핑 변경 감지로 자동 복구 보류됨",
                "외부 도구(hidutil 등)로 변경된 매핑을 보호하기 위해 해당 키보드 자동 덮어쓰기를 중단했습니다. (\(item.detail))"
            )
        case .foreignUserKeyMapping:
            return (
                "외부 UserKeyMapping 매핑 잔존 감지",
                "기존 hidutil 스크립트나 LaunchAgent가 설정한 키 매핑이 감지되었습니다. (\(item.detail))"
            )
        case .symbolicHotKeyMismatch:
            return (
                "시스템 입력 소스 단축키가 계획값과 다름",
                "현재 활성화된 입력 소스 전환 단축키가 CapSnap 바인딩과 일치하지 않습니다. 재적용하면 즉시 복구됩니다."
            )
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: style.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(style.color)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(style.badge)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(style.color.opacity(0.18)))
                            .foregroundStyle(style.color)

                        Text(localizedCopy.title)
                            .font(.system(size: 12.5, weight: .semibold))
                    }

                    Text(localizedCopy.detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Spacer()
                actionButtons
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(style.color.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(style.color.opacity(0.24), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var actionButtons: some View {
        switch item.kind {
        case .nativeCapsLockSwitchEnabled:
            Button("입력 소스 설정") {
                coordinator.openInputSourcesSettings()
            }
            .controlSize(.small)

            Button("바로 끄기") {
                coordinator.disableNativeCapsLockSwitchNow()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

        case .systemModifierMapping:
            Button("보조 키 설정 열기") {
                coordinator.openModifierKeysSettings()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

        case .resolutionUnavailable:
            Button("단축키 설정") {
                coordinator.openKeyboardShortcutsSettings()
            }
            .controlSize(.small)

            if !coordinator.hasPostEventPermission && (coordinator.currentResolution?.requiresPostEventPermission == true) {
                Button("권한 요청") {
                    coordinator.requestPostEventPermission()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            } else {
                Button("다시 시도") {
                    coordinator.reapplyNow(manualUserOverride: false)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

        case .symbolicHotKeyMismatch:
            Button("단축키 설정") {
                coordinator.openKeyboardShortcutsSettings()
            }
            .controlSize(.small)

            Button("단축키 재적용") {
                coordinator.reapplyNow(manualUserOverride: false)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

        case .externalMappingSuspended:
            Button("지금 복구 (명시적 재적용)") {
                coordinator.unstickCapsLockNow()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

        case .foreignUserKeyMapping:
            Button("지금 복구 (명시적 재적용)") {
                coordinator.reapplyWithManualOverride()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

        case .karabinerActive, .competingAppRunning:
            Button("다시 확인") {
                coordinator.refreshConflicts()
            }
            .controlSize(.small)
        }
    }
}
