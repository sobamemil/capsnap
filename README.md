<p align="center"><img src="Assets/AppIcon-512.png" width="96" alt="CapSnap" /></p>
<h1 align="center">CapSnap</h1>

<div align="center">

**Caps Lock을 누르는 순간, 한영이 바뀝니다.**

Instant Korean–English switching on Caps Lock key-down.

<img src="https://img.shields.io/badge/macOS-14%2B-303136?style=flat-square&labelColor=55575C" alt="macOS 14+" />
<img src="https://img.shields.io/badge/Permissions-0%20by%20default-385E50?style=flat-square&labelColor=55575C" alt="Permissions: 0 by default" />
<img src="https://img.shields.io/badge/Apple-Notarized-303136?style=flat-square&labelColor=55575C" alt="Apple Notarized" />
<img src="https://img.shields.io/badge/DMG-1.4%20MB-303136?style=flat-square&labelColor=55575C" alt="DMG 1.4 MB" />
<img src="https://img.shields.io/badge/License-MIT-303136?style=flat-square&labelColor=55575C" alt="License MIT" />

한국어 · [English](README.en.md)

<a href="docs/media/demo-hero.gif"><img src="docs/media/demo-hero.gif" width="640" alt="CapSnap HUD Demo" /></a>

</div>

CapSnap은 Caps Lock 키다운 시점에 한영 입력 소스를 바꾸는 macOS 메뉴 막대 유틸리티입니다. 한영 입력 소스 2개를 쓰는 기본 설정에서는 추가 권한이 필요 없습니다. 일본어, 중국어 등 3개 이상 입력 소스를 켜거나 400ms 길게 누르기를 사용하면 다중 입력 소스 Tier 1 경로로 동작하며 이벤트 전송 권한(`CGPreflightPostEventAccess`) 승인이 필요합니다.

## 설치

```bash
brew install --cask sobamemil/tap/capsnap
```

[공증된 DMG 다운로드 · 1.4 MB](https://github.com/sobamemil/capsnap/releases/latest)

> 처음 실행하면 ‘적용’을 눌러 설정을 마치세요.

## 7가지 전환 표시

<p align="center"><a href="docs/media/themes-gallery.png"><img src="docs/media/themes-gallery.png" width="800" alt="CapSnap 7가지 전환 표시" /></a></p>

> 조용한 기본 표시부터 노치에 매달리는 고양이까지, 설정에서 미리 보고 고르세요.

## 왜 CapSnap인가요?

macOS 기본 전환은 Caps Lock을 길게 누르는 동작과 구분하려고 기다립니다. CapSnap은 키를 누르는 순간에 전환하고 대문자 잠금은 `Shift + Caps Lock`으로 옮깁니다.

| 구분 | macOS 기본 전환 | CapSnap 기본 설정 |
| :--- | :--- | :--- |
| 전환 시점 | 길게 누르기와 구분하는 대기 | 키를 누르는 순간 |
| 대문자 잠금 | Caps Lock 길게 누르기 | `Shift + Caps Lock` |
| 전환 표시 | 시스템 기본 | 7가지 스타일 |
| 추가 권한 | 없음 | 없음 |

> 한영 입력기 2개를 사용하는 기본 설정에서는 추가 권한이 필요 없습니다. 입력기 3개 이상이나 400ms 길게 누르기 등 확장 방식에서는 이벤트 전송 권한(`CGPreflightPostEventAccess`) 승인이 필요하며, 입력 모니터링 권한은 사용하지 않습니다.

## 설정과 주요 기능

<p align="center"><a href="docs/media/settings-preview.png"><img src="docs/media/settings-preview.png" width="520" alt="CapSnap 설정 화면" /></a></p>

- 대문자 잠금 방식 선택 (`Shift + Caps Lock`, 끄기, 400ms 길게 누르기)
- 메뉴 막대 아이콘 표시 또는 숨기기 (`⇪`, `한/A`, 숨기기)
- 전환음과 트랙패드 진동
- 전체화면에서 전환 표시 숨기기
- 외장 키보드 연결과 잠자기 복귀 시 자동 재적용

## 기술 문서

<details><summary>어떻게 권한 없이 전환하나요?</summary>

**기본 경로 (Tier 0)**

- 인프로세스 `IOHIDEventSystemClient`로 커널 HID 레벨에서 `Caps Lock -> F19`(`0x700000039 -> 0x70000006E`) 매핑을 적용하고, macOS 시스템 입력 소스 전환 단축키(Symbolic HotKey `61`)에 직결합니다.
- 전역 `CGEventTap`을 설치하지 않습니다. 기본 설정에서는 접근성(Accessibility) 권한과 입력 모니터링(Input Monitoring) 권한이 모두 필요 없습니다.
- 키를 떼는 Key-Up이 아니라 누르는 Key-Down 시점에 OS 커널과 WindowServer 경로로 입력 소스를 전환하며, 인위적 지연을 두지 않습니다.
- 비밀번호 입력창, 시스템 인증 대화상자, 터미널 `sudo` 프롬프트처럼 보안 입력(Secure Event Input)이 켜진 구간에서도 Tier 0 단독 Caps Lock 입력은 커널 HID 매핑과 심볼릭 단축키 `61`번 직결 경로를 OS가 직접 처리하므로 이벤트 탭 차단 없이 전환됩니다. `Shift` 오버랩 보정과 Tier 1 경로는 보안 입력 중 `CGEvent` 펄스 대신 `@MainActor` `TISSelectInputSource` 경로로 폴백합니다.
- CapSnap은 전역 이벤트 탭으로 키보드 입력을 가로채지 않습니다.

**Tier 0 / Tier 1 비교**

| 구분 | Tier 0 (기본 모드) | Tier 1 (확장 모드) |
| :--- | :--- | :--- |
| 적용 조건 | 한영 2개 입력 소스 + `Shift + Caps Lock` 또는 대문자 끄기 (`61`번 슬롯 비점유) | 3개 이상 입력 소스, `400ms 홀드`, 또는 `61`번 외부 점유 시 (`60`번 비점유 + 이벤트 전송 권한 승인) |
| 전환 경로 | 커널 HID(`Caps Lock -> F19` 등 비점유 기능키) + macOS 단축키 `61` 직결 (`Shift` 오버랩 보정 시에만 Carbon 수신 후 펄스 또는 `@MainActor` `TIS` 폴백) | 커널 HID 트리거 키 매핑 + Carbon `RegisterEventHotKey` 수신 후, 2개 입력 소스는 `CGEvent` 펄스로 단축키 `60` 트리거, 3개 이상 다국어는 `InputSourceSelectionTracker`(한국어·라틴 또는 상위 2개 MRU 추적) 기반 `@MainActor` `TISSelectInputSource` 직접 전환 |
| 필요 권한 | 없음 | 이벤트 전송 권한(`CGPreflightPostEventAccess`), 입력 모니터링 권한 미사용 |
| Secure Input 동작 | 단독 탭은 커널 HID + 단축키 `61`번 직결로 OS가 직접 처리 (`Shift` 오버랩 보정 폴백은 `@MainActor` `TIS` 경로 사용) | `IsSecureEventInputEnabled()` 감지 시 `CGEvent` 펄스 대신 `@MainActor` `TISSelectInputSource`(`InputSourceSelectionTracker`) 경로로 폴백하며, OS 보안 입력 세션 정책에 따라 제한될 수 있음 |

**Swift 6 `@MainActor` 격리**

- Swift 6 언어 모드에서 `HIToolbox`(`TISCopyCurrentKeyboardInputSource`, `TISSelectInputSource` 등) 호출 경로 전체를 `@MainActor`로 격리했습니다.
- Swift 6 `@MainActor` 격리로 비메인 스레드의 `TIS*` 호출을 컴파일 단계에서 막습니다. 백그라운드 스레드에서 `HIToolbox` API를 호출할 때 macOS 26 및 27 버전에서 발생할 수 있는 메인 큐 어설션 크래시를 예방하기 위한 조치입니다.

</details>

<details><summary>키보드 충돌과 자동 복구</summary>

**대문자 고착 방지와 Shift 오버랩 방어**

- 일반 타이핑 중 Caps Lock 키를 단독으로 눌렀을 때 대문자 잠금이 켜지지 않도록 막습니다.
- 대문자 잠금이 필요한 사용자를 위해 세 가지 정책을 제공합니다. `Shift + Caps Lock`(기본값, Tier 0), 대문자 잠금 끄기(Tier 0), `400ms 홀드`(길게 누를 때만 대문자 잠금, Tier 1 이벤트 전송 권한 필요)
- 영문 대문자를 빠르게 입력한 직후 Shift 키에서 손가락이 완전히 떨어지기 전에 Caps Lock을 누르는 Shift 오버랩 구간을 구분해, 한영 전환 대신 대문자 잠금이 오작동하는 현상을 방어합니다.

**무폴링 자가 복구**

- 1초마다 `hidutil`이나 프로세스를 호출하는 폴링 루프를 사용하지 않습니다.
- `IORegistry`의 HID 장치 연결 및 해제 알림과 `NSWorkspace` 잠자기 복귀, 화면 잠금 해제 알림만 이벤트 기반으로 구독합니다.
- USB 또는 블루투스 외장 키보드를 새로 연결하거나 맥북 잠자기에서 깨어날 때 0.3초와 2.0초 2단 디바운스(0.3초 1차 적용, 2.0초 시점 2차 적용)로 매핑을 재적용하고, 비정상적으로 남아 있는 대문자 잠금 상태를 자동으로 해제합니다.

**4대 충돌 자동 탐지**

한영 전환이 두 번 연속 일어나거나 매핑이 무시되는 대표적인 4가지 충돌 원인을 자동으로 진단합니다.

1. **보조 키 및 영구 매핑 충돌:** macOS 시스템 설정의 보조 키(Modifier Keys) 변경 값과 `FOCD`류 `hidutil` LaunchAgent(`UserKeyMapping`) 잔존 여부
2. **가상 키보드 데몬 충돌:** `Karabiner-Elements` 가상 HID 데몬(`karabiner_grabber`, `Karabiner-VirtualHIDDevice`) 활성 여부
3. **타 한영 전환 앱 중복 실행:** 동일 키를 가로채는 외부 한영 전환 유틸리티 동시 실행 여부
4. **OS 기본 옵션 충돌:** macOS 기본 `Caps Lock 키로 ABC 입력 소스 전환` 옵션 활성화 여부

</details>

<details><summary>알려진 한계와 호환성</summary>

CapSnap은 시스템 프레임워크와 일부 비공개 인터페이스에 의존해 동작하므로 아래와 같은 OS, 하드웨어, 시스템 정책 수준의 제약이 있습니다.

- **다국어(3개 이상)와 400ms 홀드:** 한국어와 영어 외에 일본어, 중국어 등 3개 이상의 입력 소스를 활성화해 두거나 `400ms 홀드` 대문자 잠금을 선택하면 Tier 0 단축키 순환만으로는 처리할 수 없습니다. 이 경우 Tier 1 경로로 동작하며 이벤트 전송 권한(`CGPreflightPostEventAccess`) 승인이 필요합니다. 3개 이상의 입력 소스가 활성화된 Tier 1에서는 제3 언어로 순환이 밀리지 않도록 `InputSourceSelectionTracker`가 최근 사용한 한국어·라틴 쌍(또는 최근 사용한 상위 2개 MRU 입력 소스)을 추적해 `@MainActor` `TISSelectInputSource`로 결정론적 전환을 수행합니다. `400ms 홀드` 확정 시에는 직전 원본 입력 소스 ID로 직접 복원합니다. 입력 모니터링 권한은 사용하지 않습니다. 다만 언어별 전환 동작은 시스템 입력 소스 구성과 앱의 입력 처리 방식에 따라 달라질 수 있습니다.
- **블루투스 키보드별 물리 LED 편차:** 커널 HID 단계에서 Caps Lock을 `F19`로 매핑하면 맥북 내장 키보드와 대다수 유선 키보드에서는 불필요한 Caps Lock LED 점등이 억제됩니다. 다만 일부 블루투스 키보드는 OS의 HID LED 리포트와 무관하게 키 스위치 입력 시 자체 펌웨어가 물리 LED를 직접 토글하므로 실제 대문자 상태와 키보드 LED 표시가 일치하지 않을 수 있습니다.
- **앱별 자체 입력기 캐시:** macOS의 `문서마다 다른 입력 소스 자동 전환` 설정을 켜 두었거나, 일부 크로스플랫폼 앱, 게임, 원격 데스크톱 클라이언트가 자체 입력 컨텍스트를 별도로 캐시하는 환경에서는 창 포커스 이동 직후 메뉴 막대 표시와 앱 내부 입력 상태가 한 박자 늦게 동기화될 수 있습니다.
- **시스템 단축키 61번·60번 및 기능키 점유 보호:** Tier 0은 시스템 단축키 `61`번(입력 메뉴에서 다음 소스 선택), Tier 1은 `60`번(이전 입력 소스 선택)과 후보 기능키(`F19`, `F18`, `F17`, `F16`, `F13` 우선순위 자동 선택)를 사용합니다. 외부 단축키가 `61`번과 `60`번 슬롯을 모두 점유하고 있거나 후보 기능키가 모두 사용 중이면 기존 사용자 단축키를 덮어쓰지 않고 매핑 적용을 보류한 뒤 충돌 진단에서 안내합니다.
- **비공개·비표준 인터페이스 의존:** CapSnap은 공개 SDK 헤더에 선언되지 않았거나 비공개 경로에 있는 인터페이스를 사용합니다. `IOHIDEventSystemClientCreate`는 IOKit.framework에 존재하지만 공개 헤더에 선언되지 않아 별도 C 브리지에서 선언해 사용하고, `CGSGetSymbolicHotKeyValue`와 `CGSIsSymbolicHotKeyEnabled`는 `dlsym`으로 동적 조회하며, `/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings`를 실행해 단축키 변경을 반영합니다. macOS 업데이트나 시스템 정책 변경으로 이 인터페이스의 이름, 경로, 동작이 바뀌면 해당 기능이 제한될 수 있습니다.
- **인터페이스 실패 시 폴백 동작:** `IOHIDEventSystemClientCreate` 호출이나 로컬 HID 키보드 열거에 실패하면 기존 백업 레코드를 보존한 채 Carbon 및 심볼릭 단축키 변경을 롤백하고 매핑 적용을 보류하며 메뉴바 앱 실행을 계속합니다. `CGSessionCopyCurrentDictionary` 조회가 `nil`이거나 세션 키 판별에 실패하면 잠금 상태(fail-closed)로 간주해 실제 잠금 해제가 확인될 때까지 매핑 재적용과 하드웨어 Caps Lock 쓰기를 차단합니다. `CGSGetSymbolicHotKeyValue` 심볼을 찾지 못하거나 오류가 반환되면 저장된 `com.apple.symbolichotkeys` 환경설정 값으로 단축키 적용 상태를 검증합니다. `activateSettings`가 없거나 실행에 실패하거나 1.5초 안에 끝나지 않으면 메인 스레드를 막지 않고 종료 처리하며, 이 경우 단축키 변경이 즉시 반영되지 않을 수 있습니다. 이벤트 전송 권한이 없거나 비점유 기능키가 2개 미만이거나 `60`번 슬롯이 외부 단축키에 점유되어 Tier 1을 사용할 수 없을 때는, `61`번 슬롯이 비어 있는 경우에 한해 Tier 0 커널 직결 경로로 폴백하고 `61`번까지 외부 점유 중이면 기존 단축키를 덮어쓰지 않고 적용을 보류합니다. `Shift` 오버랩 보정 또는 Tier 1 펄스 전환 시 `Secure Input`이 활성화되어 있거나 `CGPreflightPostEventAccess` 확인 또는 `CGEvent` 생성에 실패하면 `@MainActor` `InputSourceSelectionTracker` + `TISSelectInputSource` 기반 선호 입력 소스 토글로 폴백합니다.

</details>

<details><summary>소스에서 빌드하기</summary>

**요구 사항**

- macOS 14.0 이상
- Xcode 16.3 / Swift 6.2 이상 (`Package.swift`의 `swift-tools-version: 6.2` 기준)

**테스트와 번들링**

```bash
swift test
```

```bash
./Scripts/bundle.sh
open dist/CapSnap.app
```

`./Scripts/bundle.sh`는 `dist/CapSnap.app`을 조립하고 `Assets/AppIcon.icns`가 있으면 앱 아이콘으로 포함하며 로컬 ad-hoc 서명을 적용합니다. 앱은 Dock 아이콘 없이 메뉴 막대에서 실행됩니다.

디버그 빌드 번들링과 배포용 ZIP 패키징:

```bash
./Scripts/bundle.sh --debug
VERSION=1.0.0 ./Scripts/bundle.sh --zip
```

`dist/CapSnap-1.0.0.zip`이 생성됩니다. 버전 지정과 Developer ID 코드 서명:

```bash
VERSION=1.0.0 BUILD_NUMBER=1 SIGN_IDENTITY="Developer ID Application: ..." ./Scripts/bundle.sh --zip
```

Developer ID 서명, 공증, 스테이플링, Gatekeeper 검증을 포함한 DMG 릴리스:

```bash
VERSION=1.0.0 ./Scripts/release.sh
```

`dist/CapSnap.app`과 `dist/CapSnap-1.0.0.dmg`가 생성됩니다.

</details>

## 감사 및 라이선스

CapSnap의 아키텍처 설계와 macOS 버전별 엣지 케이스 검증은 아래 오픈소스 프로젝트를 참고했습니다. 제작자와 기여자에게 감사를 전합니다.

- **gksdud**: macOS 한영 전환 유틸리티 구성 및 사용성 참고
- **keystone**: 경량 키 리매핑 및 입력 전환 설계 참고
- **FOCD**: `hidutil` 기반 `Caps Lock -> F19` 매핑 아이디어 및 즉시 전환 경로 검증
- **hankey**: 한국어 입력 소스 전환 시 발생하는 실사용 엣지 케이스 참고
- **HangulKeyChanger**: macOS 한영 전환 단축키 연동 방식 참고
- **macism**: `HIToolbox` 입력 소스 선택 동작 및 앱별 전환 특성 검증
- **kawa**: macOS 입력 소스 단축키 관리 구조 참고

MIT License. Copyright (c) 2026 sobamemil (SobaLabs). 자세한 내용은 [LICENSE](LICENSE) 파일을 확인하세요.
