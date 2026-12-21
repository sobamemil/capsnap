import Core
import SwiftUI

struct SetupWizardView: View {
    let coordinator: EngineCoordinator
    @Bindable var preferences: PreferencesStore
    let onFinish: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("CapSnap 빠른 설정 마법사")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                        Text("권한 없이 지연 없는 0ms Caps Lock 한영 전환을 바로 구성합니다.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)

                    StatusHeaderCard(coordinator: coordinator)

                    nativeCapsLockStepCard

                    ConflictDiagnosticsSection(coordinator: coordinator)

                    capsBehaviorStepCard

                    loginItemStepCard
                }
                .padding(.horizontal, 22)
                .padding(.top, 14)
                .padding(.bottom, 18)
            }

            Divider()

            HStack(spacing: 10) {
                Button {
                    coordinator.unstickCapsLockNow()
                } label: {
                    Label("매핑 복구 및 대문자 해제", systemImage: "wrench.and.screwdriver")
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    preferences.hasCompletedWizard = true
                    coordinator.reapplyNow(manualUserOverride: false)
                    onFinish()
                } label: {
                    Text("설정 완료")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 10)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 13)
            .background(.ultraThinMaterial)
        }
        .frame(width: 530, height: 640)
    }

    // MARK: - Step 1: Native Caps Lock Switch

    private var nativeCapsLockStepCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                StepBadge(number: 1, title: "macOS 기본 Caps Lock 전환 비활성화")
                Spacer()
                if coordinator.isNativeCapsSwitchEnabled {
                    StatusMiniTag(text: "켜져 있음", color: .orange)
                } else {
                    StatusMiniTag(text: "비활성화 완료", color: .green)
                }
            }

            Text("시스템 기본 'Caps Lock으로 ABC 전환'이 켜져 있으면 전환 지연과 이중 토글이 발생합니다.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button("입력 소스 설정 열기") {
                    coordinator.openInputSourcesSettings()
                }
                .controlSize(.small)

                if coordinator.isNativeCapsSwitchEnabled {
                    Button("원클릭 비활성화 적용") {
                        coordinator.disableNativeCapsLockSwitchNow()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                Spacer()
            }
        }
        .capSnapCard(padding: 15)
    }

    // MARK: - Step 2: Caps Lock Behavior

    private var capsBehaviorStepCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            StepBadge(number: 2, title: "대문자 잠금(Caps Lock) 방식 선택")

            CapsBehaviorPickerCards(
                selection: $preferences.capsBehavior,
                holdThresholdMs: preferences.holdThresholdMs
            )

            if preferences.capsBehavior == .holdToLock && !coordinator.hasPostEventPermission {
                HStack(spacing: 10) {
                    Image(systemName: "hand.tap.fill")
                        .foregroundStyle(coordinator.isResolutionUnavailable ? .red : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("길게 눌러 잠금 모드는 Tier 1 이벤트 전송 권한이 필요합니다.")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(
                            coordinator.isResolutionUnavailable
                                ? "현재 입력 소스 단축키(60·61번 슬롯) 또는 후보 기능키가 점유되어 있어 권한 승인 또는 충돌 해소가 필요합니다."
                                : "권한 승인 전에는 안전한 Tier 0 커널 직결 모드로 자동 폴백됩니다."
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("권한 요청") {
                        coordinator.requestPostEventPermission()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill((coordinator.isResolutionUnavailable ? Color.red : Color.orange).opacity(0.1))
                )
            }
        }
        .capSnapCard(padding: 15)
    }

    // MARK: - Step 3: Login Item

    private var loginItemStepCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                StepBadge(number: 3, title: "로그인 시 CapSnap 자동 시작")
                Spacer()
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

            Text("맥을 재시동해도 별도 스크립트나 LaunchAgent 없이 커널 매핑이 즉시 적용됩니다.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            if coordinator.launchAtLoginRequiresApproval {
                HStack {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(.orange)
                    Text("시스템 설정 > 일반 > 로그인 항목에서 백그라운드 실행 허용이 필요합니다.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("로그인 항목 열기") {
                        coordinator.openLoginItemsSettings()
                    }
                    .controlSize(.small)
                }
            } else if let error = coordinator.launchAtLoginError {
                Text("로그인 항목 설정 안내: \(error)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .capSnapCard(padding: 15)
    }
}

private struct StepBadge: View {
    let number: Int
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            Text("\(number)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.accentColor))

            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
        }
    }
}

private struct StatusMiniTag: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.15)))
            .foregroundStyle(color)
    }
}
