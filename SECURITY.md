# Security Policy

## 보안 및 프라이버시 원칙

CapSnap은 macOS 키보드 입력 전환을 다루는 도구이므로 다음 원칙을 지킵니다.

1. **기본 모드 무권한 동작**: 한영 입력기 2개 환경에서는 커널 HID 매핑(`IOHIDEventSystemClient`)과 macOS 단축키(`61`)를 사용하여 접근성 및 입력 모니터링 권한을 요구하지 않습니다.
2. **입력 모니터링 미사용**: 확장 모드에서도 `CGPreflightPostEventAccess`(이벤트 전송)만 사용하며, 키 로깅이 가능한 입력 모니터링 권한은 사용하지 않습니다.
3. **네트워크 통신 없음**: CapSnap은 완전한 로컬 앱으로, 외부 서버로 텔레메트리나 사용자 데이터를 전송하지 않습니다.
4. **Apple 공증 배포**: 공식 릴리즈 DMG는 Developer ID 서명 및 Apple 공증(Notarization)을 거쳐 배포합니다.

## 지원 버전

보안 패치는 최신 릴리즈 버전을 기준으로 제공합니다.

| 버전 | 보안 지원 |
| :--- | :--- |
| 최신 릴리즈 (`1.x`) | 지원 |
| 이전 버전 | 최신 버전으로 업데이트 권장 |

## 취약점 제보 방법

공개 이슈(GitHub Issues)에 보안 취약점 상세 내용이나 악용 방법을 직접 게시하지 마세요.

- GitHub 저장소의 **Security → Report a vulnerability (Private Vulnerability Reporting)** 기능을 통해 비공개로 제보해 주세요.
- 영향 받는 버전, 재현 단계, 예상 영향 범위를 함께 알려 주시면 확인 후 대응하겠습니다.
