# CapSnap

<img src="Assets/AppIcon-512.png" width="96" alt="CapSnap Icon" />

Zero-permission, zero-event-tap macOS menu bar utility that switches Korean/English input immediately on Caps Lock key-down without artificial delay and prevents accidental uppercase lock.
Developed by SobaLabs (`sobamemil/capsnap`) in Swift 6 for macOS 14.0 and later, released under the MIT License.

## 소개

**CapSnap**은 macOS에서 Caps Lock 키다운 시점에 인위적 대기 없는 즉시 전환으로 한영 입력 소스를 바꾸고, 타이핑 도중 의도치 않게 대문자 잠금(Caps Lock)이 걸리는 문제를 막는 경량 오픈소스 메뉴바 유틸리티입니다.

- **저장소:** `sobamemil/capsnap`
- **지원 환경:** macOS 14.0 (Sonoma) 이상
- **언어 및 런타임:** Swift 6 (`@MainActor` 엄격 동시성 격리), IOKit HID, AppKit
- **라이선스:** MIT License

## 설치 (v1.0.0)

Homebrew Cask로 설치:

```bash
brew install --cask sobamemil/tap/capsnap
```

또는 공증된 DMG를 직접 내려받아 설치: [최신 릴리스 다운로드](https://github.com/sobamemil/capsnap/releases/latest)

### v1.0.0 주요 기능

- 접근성 및 입력 모니터링 권한 없이 Caps Lock 키다운 시점에 즉시 한영 전환
- 7가지 HUD 테마: 미니멀, 기계식 스위처, 스플릿 플랩, 노치 찹쌀떡 냥이, 픽셀 시바, 모찌 키캡, 우표 스탬프
- 메뉴바 아이콘 모드: 기호, 언어(`한`/`A`), 숨김
- 선택형 전환음과 트랙패드 햅틱 피드백
- 전체 화면 앱 사용 중 HUD 자동 숨김
- `Cmd+W`로 설정 창 닫기
- Apple Developer ID 서명 및 Apple 공증(notarized) DMG 배포

## 왜 또 만들었는가 (핵심 설계 차이)

macOS 기본 `Caps Lock 키로 ABC 입력 소스 전환` 기능은 대문자 잠금과 전환 입력을 구분하기 위해 자체 지연을 두므로 빠른 타이핑 중 첫 글자의 한영이 씹히거나 영문 대문자가 고착되기 쉽습니다. 이를 해결하려는 기존 도구들은 대부분 전역 이벤트 탭(`CGEventTap`)으로 모든 키 입력을 감시하거나, 1초 주기의 타이머 폴링 및 시스템 전역 LaunchAgent 스크립트에 의존합니다.

CapSnap은 macOS 커널 HID 매핑과 시스템 입력 단축키 경로를 인프로세스로 직결해 다음과 같이 설계했습니다.

### 1. 권한 0개 · 이벤트 탭 0개 · 인위적 대기 없는 Key-Down 즉시 전환 (Tier 0)

- 인프로세스 `IOHIDEventSystemClient`를 사용해 커널 HID 레벨에서 `Caps Lock -> F19`(`0x700000039 -> 0x70000006E`) 매핑을 적용하고, 이를 macOS 시스템 입력 소스 전환 단축키(Symbolic HotKey `61`)에 직결합니다.
- 전역 `CGEventTap`을 설치하지 않으므로 **접근성(Accessibility) 권한과 입력 모니터링(Input Monitoring) 권한이 모두 필요 없습니다.**
- 키를 떼는 시점(Key-Up)을 기다리지 않고 누르는 시점(Key-Down)의 OS 커널과 WindowServer 경로로 입력 소스를 전환합니다. 별도의 인위적 지연은 두지 않습니다.
- 비밀번호 입력창, 시스템 인증 대화상자, 터미널 `sudo` 프롬프트 등 **보안 입력(Secure Event Input)** 활성화 구간에서도 Tier 0 단독 Caps Lock 입력은 커널 HID 매핑과 심볼릭 단축키 `61`번 직결 경로를 OS가 직접 처리하므로 이벤트 탭 차단 없이 전환됩니다. (단, `Shift + Caps Lock` 오버랩 보정과 Tier 1 경로는 보안 입력 중 `CGEvent` 펄스 대신 `@MainActor` `TISSelectInputSource` 경로로 폴백합니다.)
- 사용자 공간 이벤트 탭에 키보드 스트림이 묶여 있지 않으므로 앱을 종료하거나 프로세스가 멈추더라도 키보드 입력이 먹통이 되지 않습니다.

### 2. 대문자 고착 방지 및 Shift 오버랩 방어

- 일반 타이핑 중 Caps Lock 키를 단독으로 눌렀을 때 대문자 잠금이 켜지지 않도록 차단합니다.
- 대문자 잠금이 필요한 사용자를 위해 다음 세 가지 정책을 선택할 수 있습니다.
  - `Shift + Caps Lock` (기본값, Tier 0 무권한 유지)
  - `대문자 잠금 완전 끄기` (Tier 0 무권한 유지)
  - `400ms 홀드` (길게 누를 때만 대문자 잠금, Tier 1 이벤트 전송 권한 필요)
- 영문 대문자를 빠르게 입력한 직후 Shift 키에서 손가락이 완전히 떨어지기 전에 Caps Lock을 누르는 **Shift 오버랩 구간**을 구분해, 한영 전환 대신 대문자 잠금이 오작동하는 현상을 방어합니다.

### 3. 무폴링 자가 복구

- 1초마다 `hidutil`이나 프로세스를 호출하는 폴링 루프를 사용하지 않습니다.
- `IORegistry`의 HID 장치 연결 및 해제 알림과 `NSWorkspace` 슬립 복귀, 화면 잠금 해제 알림만 이벤트 기반으로 구독합니다.
- USB 또는 블루투스 외장 키보드를 새로 연결하거나 맥북 잠자기에서 깨어날 때 0.3초와 2.0초 2단 디바운스(0.3초 1차 적용, 2.0초 시점 2차 적용)로 매핑을 재적용하고, 비정상적으로 남아 있는 대문자 잠금 상태를 자동으로 해제합니다.

### 4. 4대 충돌 자동 탐지

한영 전환이 두 번 연속 일어나거나 매핑이 무시되는 대표적인 4가지 충돌 원인을 자동으로 진단합니다.

1. **보조 키 및 영구 매핑 충돌:** macOS 시스템 설정의 보조 키(Modifier Keys) 변경 값과 `FOCD`류 `hidutil` LaunchAgent(`UserKeyMapping`) 잔존 여부
2. **가상 키보드 데몬 충돌:** `Karabiner-Elements` 가상 HID 데몬(`karabiner_grabber`, `Karabiner-VirtualHIDDevice`) 활성 여부
3. **타 한영 전환 앱 중복 실행:** 동일 키를 가로채는 외부 한영 전환 유틸리티 동시 실행 여부
4. **OS 기본 옵션 충돌:** macOS 기본 `Caps Lock 키로 ABC 입력 소스 전환` 옵션 활성화 여부

### 5. Swift 6 `@MainActor` 격리

- Swift 6 언어 모드에서 `HIToolbox`(`TISCopyCurrentKeyboardInputSource`, `TISSelectInputSource` 등) 호출 경로 전체를 `@MainActor`로 격리했습니다.
- Swift 6 `@MainActor` 격리로 비메인 스레드 `TIS*` 호출을 컴파일 단계에서 방지합니다. 이는 백그라운드 스레드에서 `HIToolbox` API를 호출할 때 macOS 26 및 27 버전에서 발생할 수 있는 메인 큐 어설션 크래시를 예방하기 위한 조치입니다.

## 동작 모드 요약

| 구분 | Tier 0 (기본 모드) | Tier 1 (확장 모드) |
| :--- | :--- | :--- |
| **적용 조건** | 한영 2개 입력 소스 + `Shift + Caps Lock` 또는 대문자 끄기 (`61`번 슬롯 비점유) | 3개 이상 입력 소스, `400ms 홀드`, 또는 `61`번 외부 점유 시 (`60`번 비점유 + 이벤트 전송 권한 승인) |
| **전환 경로** | 커널 HID(`Caps Lock -> F19` 등 비점유 기능키) + macOS 단축키 `61` 직결 (`Shift` 오버랩 보정 시에만 Carbon 수신 후 펄스 또는 `@MainActor` `TIS` 폴백) | 커널 HID 트리거 키 매핑 + Carbon `RegisterEventHotKey` 수신 후, 2개 입력 소스는 `CGEvent` 펄스로 단축키 `60` 트리거, 3개 이상 다국어는 `InputSourceSelectionTracker`(한국어·라틴 또는 상위 2개 MRU 추적) 기반 `@MainActor` `TISSelectInputSource` 직접 전환 |
| **필요 권한** | 없음 (권한 0개) | 이벤트 전송 권한(`CGPreflightPostEventAccess`), 입력 모니터링 권한 미사용 |
| **Secure Input 동작** | 단독 탭은 커널 HID + 단축키 `61`번 직결로 OS가 직접 처리 (`Shift` 오버랩 보정 폴백은 `@MainActor` `TIS` 경로 사용) | `IsSecureEventInputEnabled()` 감지 시 `CGEvent` 펄스 대신 `@MainActor` `TISSelectInputSource`(`InputSourceSelectionTracker`) 경로로 폴백하며, OS 보안 입력 세션 정책에 따라 제한될 수 있음 |

## 솔직한 한계 (Known Limits)

CapSnap은 시스템 프레임워크와 일부 비공개 인터페이스에 의존해 동작하므로 아래와 같은 OS, 하드웨어, 시스템 정책 수준의 제약이 존재합니다.

- **블루투스 키보드별 물리 LED 편차:** 커널 HID 단계에서 Caps Lock을 `F19`로 매핑하면 맥북 내장 키보드와 대다수 유선 키보드에서는 불필요한 Caps Lock LED 점등이 억제됩니다. 다만 일부 블루투스 키보드는 OS의 HID LED 리포트와 무관하게 키 스위치 입력 시 자체 펌웨어가 물리 LED를 직접 토글하므로 실제 대문자 상태와 키보드 LED 표시가 일치하지 않을 수 있습니다.
- **다국어(3개 이상) 및 400ms 홀드 사용 시 권한 요구:** 한국어와 영어 외에 일본어, 중국어 등 3개 이상의 입력 소스를 활성화해 두거나 `400ms 홀드` 대문자 잠금을 선택하면 Tier 0 단축키 순환만으로는 처리할 수 없습니다. 이 경우 Tier 1 경로로 동작하며 이벤트 전송 권한(`CGPreflightPostEventAccess`) 승인이 필요합니다. 3개 이상의 입력 소스가 활성화된 Tier 1에서는 제3 언어로 순환이 밀리지 않도록 `InputSourceSelectionTracker`가 최근 사용한 한국어·라틴 쌍(또는 최근 사용한 상위 2개 MRU 입력 소스)을 추적해 `@MainActor` `TISSelectInputSource`로 결정론적 전환을 수행하며, `400ms 홀드` 확정 시에는 직전 원본 입력 소스 ID로 직접 복원합니다. 입력 모니터링 권한은 사용하지 않습니다.
- **앱별 자체 입력기 캐시:** macOS의 `문서마다 다른 입력 소스 자동 전환` 설정을 켜 두었거나, 일부 크로스플랫폼 앱, 게임, 원격 데스크톱 클라이언트가 자체 입력 컨텍스트를 별도로 캐시하는 환경에서는 창 포커스 이동 직후 메뉴바 표시와 앱 내부 입력 상태가 한 박자 늦게 동기화될 수 있습니다.
- **시스템 단축키 61번·60번 및 기능키 점유 보호:** Tier 0은 시스템 단축키 `61`번(입력 메뉴에서 다음 소스 선택), Tier 1은 `60`번(이전 입력 소스 선택)과 후보 기능키(`F19`, `F18`, `F17`, `F16`, `F13` 우선순위 자동 선택)를 사용합니다. 외부 단축키가 `61`번과 `60`번 슬롯을 모두 점유하고 있거나 후보 기능키가 모두 사용 중이면 기존 사용자 단축키를 덮어쓰지 않고 매핑 적용을 보류한 뒤 충돌 진단에서 안내합니다.
- **비공개·비표준 인터페이스 의존:** CapSnap은 공개 SDK 헤더에 선언되지 않았거나 비공개 경로에 있는 인터페이스를 사용합니다. `IOHIDEventSystemClientCreate`는 IOKit.framework에 존재하지만 공개 헤더에 선언되지 않아 별도 C 브리지에서 선언해 사용하고, `CGSGetSymbolicHotKeyValue`와 `CGSIsSymbolicHotKeyEnabled`는 `dlsym`으로 동적 조회하며, `/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings`를 실행해 단축키 변경을 반영합니다. macOS 업데이트나 시스템 정책 변경으로 이 인터페이스의 이름, 경로, 동작이 바뀌면 해당 기능이 제한될 수 있습니다.
- **인터페이스 실패 시 폴백 동작:** `IOHIDEventSystemClientCreate` 호출이나 로컬 HID 키보드 열거에 실패하면 기존 백업 레코드를 보존한 채 Carbon 및 심볼릭 단축키 변경을 롤백하고 매핑 적용을 보류하며 메뉴바 앱 실행을 계속합니다. `CGSessionCopyCurrentDictionary` 조회가 `nil`이거나 세션 키 판별에 실패하면 잠금 상태(fail-closed)로 간주해 실제 잠금 해제가 확인될 때까지 매핑 재적용과 하드웨어 Caps Lock 쓰기를 차단합니다. `CGSGetSymbolicHotKeyValue` 심볼을 찾지 못하거나 오류가 반환되면 저장된 `com.apple.symbolichotkeys` 환경설정 값으로 단축키 적용 상태를 검증합니다. `activateSettings`가 없거나 실행에 실패하거나 1.5초 안에 끝나지 않으면 메인 스레드를 막지 않고 종료 처리하며, 이 경우 단축키 변경이 즉시 반영되지 않을 수 있습니다. 이벤트 전송 권한이 없거나 비점유 기능키가 2개 미만이거나 `60`번 슬롯이 외부 단축키에 점유되어 Tier 1을 사용할 수 없을 때는, `61`번 슬롯이 비어 있는 경우에 한해 Tier 0 커널 직결 경로로 폴백하고 `61`번까지 외부 점유 중이면 기존 단축키를 덮어쓰지 않고 적용을 보류합니다. `Shift` 오버랩 보정 또는 Tier 1 펄스 전환 시 `Secure Input`이 활성화되어 있거나 `CGPreflightPostEventAccess` 확인 또는 `CGEvent` 생성에 실패하면 `@MainActor` `InputSourceSelectionTracker` + `TISSelectInputSource` 기반 선호 입력 소스 토글로 폴백합니다.

## 빌드 및 실행 방법

### 요구 사항

- macOS 14.0 이상
- Xcode 16.3 / Swift 6.2 이상 (`Package.swift`의 `swift-tools-version: 6.2` 기준)

### 테스트 및 번들링

단위 테스트 실행:

```bash
swift test
```

릴리스 `.app` 번들 조립(`dist/CapSnap.app`, `Assets/AppIcon.icns`가 있으면 앱 아이콘으로 포함, 로컬 ad-hoc 서명 자동 적용):

```bash
./Scripts/bundle.sh
```

앱 실행(메뉴바 전용 앱으로 Dock 아이콘 없이 상단 메뉴바에서 실행됩니다):

```bash
open dist/CapSnap.app
```

### 추가 번들링 옵션

디버그 빌드 번들링 및 배포용 ZIP 패키징(`dist/CapSnap-0.1.0.zip`):

```bash
./Scripts/bundle.sh --debug
./Scripts/bundle.sh --zip
```

버전 지정 및 Developer ID 코드 서명:

```bash
VERSION=0.1.0 BUILD_NUMBER=1 SIGN_IDENTITY="Developer ID Application: ..." ./Scripts/bundle.sh --zip
```

## 기존 오픈소스 참고 (Acknowledgments)

CapSnap의 아키텍처 설계와 macOS 버전별 엣지 케이스 검증은 앞서 문제를 탐구하고 코드를 공개한 아래 오픈소스 프로젝트들에서 영감과 기술 검증을 받았습니다. 각 프로젝트의 제작자와 기여자에게 정중히 감사를 전합니다.

- **gksdud**: macOS 한영 전환 유틸리티 구성 및 사용성 참고
- **keystone**: 경량 키 리매핑 및 입력 전환 설계 참고
- **FOCD**: `hidutil` 기반 `Caps Lock -> F19` 매핑 아이디어 및 즉시 전환 경로 검증
- **hankey**: 한국어 입력 소스 전환 시 발생하는 실사용 엣지 케이스 참고
- **HangulKeyChanger**: macOS 한영 전환 단축키 연동 방식 참고
- **macism**: `HIToolbox` 입력 소스 선택 동작 및 앱별 전환 특성 검증
- **kawa**: macOS 입력 소스 단축키 관리 구조 참고

## 라이선스

MIT License. Copyright (c) 2026 sobamemil (SobaLabs). 자세한 내용은 [LICENSE](LICENSE) 파일을 확인하세요.
