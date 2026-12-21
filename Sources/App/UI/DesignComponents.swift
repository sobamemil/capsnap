import Core
import Foundation

/// Korean one-line summaries for diagnostic conflict items.
/// Technical details stay out of the main UI and are only surfaced inside diagnostics.
enum ConflictKoreanCopy {
    static func summary(for kind: ConflictKind) -> String {
        switch kind {
        case .systemModifierMapping:
            return "시스템에서 Caps Lock이 다른 키로 바뀌어 있음"
        case .karabinerActive:
            return "Karabiner-Elements가 Caps Lock을 먼저 사용 중"
        case .resolutionUnavailable:
            return "다른 키보드 설정과 겹쳐 적용을 보류함"
        case .competingAppRunning:
            return "다른 한영 전환 앱이 함께 실행 중"
        case .nativeCapsLockSwitchEnabled:
            return "macOS 기본 Caps Lock 전환이 켜져 있음"
        case .externalMappingSuspended:
            return "외부 키 매핑 변경을 지키기 위해 자동 적용 보류 중"
        case .foreignUserKeyMapping:
            return "기존 키 매핑이 Caps Lock과 겹침"
        case .symbolicHotKeyMismatch:
            return "시스템 입력 소스 단축키가 설정과 다름"
        }
    }
}
