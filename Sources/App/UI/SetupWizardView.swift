import Core
import SwiftUI

struct SetupWizardView: View {
    let coordinator: EngineCoordinator
    @Bindable var preferences: PreferencesStore
    let onFinish: () -> Void

    @State private var disableNativeOnApply = true

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 12)

            Form {
                Section {
                    nativeCapsLockRow

                    Picker("대문자 잠금", selection: $preferences.capsBehavior) {
                        Text("Shift + Caps Lock").tag(CapsLockBehavior.shiftCapsLock)
                        Text("사용 안 함").tag(CapsLockBehavior.disabled)
                        Text("길게 누르기").tag(CapsLockBehavior.holdToLock)
                    }
                    .pickerStyle(.menu)

                    if preferences.capsBehavior == .holdToLock && !coordinator.hasPostEventPermission {
                        Text("적용 후 손쉬운 사용 권한을 허용해 주세요.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Toggle(
                        "로그인 시 자동 실행",
                        isOn: Binding(
                            get: { coordinator.isLaunchAtLoginEnabled },
                            set: { coordinator.setLaunchAtLogin($0) }
                        )
                    )
                    .toggleStyle(.switch)
                }
            }
            .formStyle(.grouped)
            .padding(.bottom, -5)

            Divider()

            HStack {
                Spacer()
                Button("적용") {
                    apply()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(width: 380)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            if let appIcon = NSApp.applicationIconImage {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 44, height: 44)
                    .offset(x: -4)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("CapSnap 시작하기")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                Text("Caps Lock으로 바로 한영을 전환해요.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var nativeCapsLockRow: some View {
        if coordinator.isNativeCapsSwitchEnabled {
            Toggle("macOS 기본 Caps Lock 전환 끄기", isOn: $disableNativeOnApply)
                .toggleStyle(.switch)
        } else {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                Text("macOS 기본 전환 꺼짐")
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
        }
    }

    private func apply() {
        if disableNativeOnApply && coordinator.isNativeCapsSwitchEnabled {
            coordinator.disableNativeCapsLockSwitchNow()
        }
        if preferences.capsBehavior == .holdToLock && !coordinator.hasPostEventPermission {
            coordinator.requestPostEventPermission()
        }
        preferences.hasCompletedWizard = true
        coordinator.reapplyNow(manualUserOverride: false)
        onFinish()
    }
}
