<p align="center"><img src="Assets/AppIcon-512.png" width="96" alt="CapSnap" /></p>
<h1 align="center">CapSnap</h1>

<div align="center">

**Caps Lock을 누르는 순간, 한영이 바뀝니다.**

Instant Korean–English switching on Caps Lock key-down.

<img src="https://img.shields.io/badge/macOS-14%2B-303136?style=flat-square&labelColor=55575C" alt="macOS 14+" />
<img src="https://img.shields.io/badge/Permissions-0%20by%20default-385E50?style=flat-square&labelColor=55575C" alt="Permissions: 0 by default" />
<img src="https://img.shields.io/badge/Apple-Notarized-303136?style=flat-square&labelColor=55575C" alt="Apple Notarized" />
<img src="https://img.shields.io/badge/DMG-1.4%20MB-303136?style=flat-square&labelColor=55575C" alt="DMG 1.4 MB" />
<img src="https://img.shields.io/badge/License-GPLv3-303136?style=flat-square&labelColor=55575C" alt="License GPLv3" />

한국어 · [English](README.en.md)

<p align="center">
  <a href="https://github.com/sobamemil/capsnap/releases/latest">
    <img src="https://img.shields.io/badge/DMG_%EB%8B%A4%EC%9A%B4%EB%A1%9C%EB%93%9C-v1.0.0-1D1D1F?style=for-the-badge&logo=apple&logoColor=white&labelColor=303136" alt="DMG 다운로드" />
  </a>
</p>

<a href="docs/media/demo-hero.gif"><img src="docs/media/demo-hero.gif" width="640" alt="CapSnap HUD Demo" /></a>

</div>

Caps Lock을 누르는 즉시 한영을 전환하는 macOS 메뉴 막대 앱입니다. 한영 입력기 2개 환경에서는 별도 권한 없이 동작합니다. 입력기 3개 이상 또는 400ms 길게 누르기를 사용하면 확장 모드로 동작하며, 이때만 이벤트 전송 권한(`CGPreflightPostEventAccess`)을 요구합니다.

## 설치

### 직접 다운로드

<a href="https://github.com/sobamemil/capsnap/releases/latest"><img src="https://img.shields.io/badge/DMG_%EB%8B%A4%EC%9A%B4%EB%A1%9C%EB%93%9C-v1.0.0-1D1D1F?style=for-the-badge&logo=apple&logoColor=white&labelColor=303136" alt="DMG 다운로드" /></a>

Apple 공증을 마친 DMG(1.4 MB)입니다. 파일을 열어 `Applications` 폴더로 옮긴 뒤 실행합니다.

### Homebrew

```bash
brew install --cask sobamemil/tap/capsnap
```

최초 실행 시 설정 창에서 **적용**을 클릭하면 키 매핑이 활성화됩니다.

## 전환 표시 테마

<p align="center"><a href="docs/media/themes-gallery.png"><img src="docs/media/themes-gallery.png" width="800" alt="CapSnap 전환 표시 7종" /></a></p>

기본 스타일부터 노치 연동 고양이까지 7종을 설정에서 미리 보고 선택할 수 있습니다.

## macOS 기본 전환과의 차이

macOS는 짧은 탭과 대문자 잠금용 길게 누르기를 구분하려고 Caps Lock 입력을 지연 처리합니다. CapSnap은 키 입력 시점에 즉시 전환하고 대문자 잠금을 `Shift + Caps Lock`으로 분리합니다.

| 항목 | macOS 기본 전환 | CapSnap 기본 설정 |
| :--- | :--- | :--- |
| 전환 시점 | 길게 누름 판정 대기 후 | 키 입력 즉시 |
| 대문자 잠금 | Caps Lock 길게 누르기 | `Shift + Caps Lock` |
| 화면 표시 | 시스템 기본 | 7종 |
| 추가 권한 | 없음 | 없음 |

한영 입력기 2개 구성의 기본 모드에서는 권한이 필요하지 않습니다. 확장 모드(입력기 3개 이상, 400ms 길게 누르기)에서만 이벤트 전송 권한(`CGPreflightPostEventAccess`)을 요구하며, 입력 모니터링 권한은 사용하지 않습니다.

## 설정

<p align="center"><a href="docs/media/settings-preview.png"><img src="docs/media/settings-preview.png" width="520" alt="CapSnap 설정 화면" /></a></p>

- 대문자 잠금 방식 선택 (`Shift + Caps Lock`, 끄기, 400ms 길게 누르기)
- 메뉴 막대 아이콘 설정 (`⇪`, `한/A`, 숨기기)
- 전환 효과음 및 트랙패드 햅틱
- 전체화면 앱에서 전환 표시 숨김
- 외장 키보드 연결 및 잠자기 복귀 시 매핑 자동 재적용

## 기술 정보

<details><summary>동작 원리</summary>

**기본 모드**

- `IOHIDEventSystemClient`로 커널 HID 단계에서 `Caps Lock -> F19`(`0x700000039 -> 0x70000006E`) 매핑을 적용하고 macOS 입력 소스 전환 단축키(`61`)에 연결합니다.
- 전역 `CGEventTap`으로 키 입력을 가로채지 않으므로 접근성과 입력 모니터링 권한이 필요하지 않습니다.
- 키 해제 시점이 아니라 입력 시점에 OS 및 WindowServer 경로로 전환합니다.
- 보안 입력(Secure Event Input: 비밀번호 입력란, 시스템 인증 창, 터미널 `sudo` 프롬프트) 환경에서도 단독 Caps Lock 입력은 OS가 커널 매핑과 `61` 단축키로 직접 처리합니다. `Shift` 겹침 보정과 확장 모드에서는 `CGEvent` 펄스 대신 `@MainActor` `TISSelectInputSource`를 사용합니다.

**기본 모드와 확장 모드**

| 항목 | 기본 모드 | 확장 모드 |
| :--- | :--- | :--- |
| 활성 조건 | 한영 2개 + `Shift + Caps Lock` 또는 끄기 (`61` 사용 가능) | 입력기 3개 이상, `400ms` 길게 누르기, 또는 `61` 충돌 (`60` 사용 가능 및 이벤트 전송 권한 허용 시) |
| 전환 경로 | 커널 HID(`Caps Lock -> F19` 등 유휴 기능키)와 `61` 연결 (`Shift` 겹침 보정 시에만 Carbon 수신 후 펄스 또는 `@MainActor` `TIS` 전환) | 커널 HID 트리거 + Carbon `RegisterEventHotKey`. 입력기 2개는 `CGEvent` 펄스로 `60` 호출, 3개 이상은 `InputSourceSelectionTracker`(한국어·라틴 또는 최근 사용 2개)로 `@MainActor` `TISSelectInputSource` 직접 호출 |
| 필요 권한 | 없음 | 이벤트 전송(`CGPreflightPostEventAccess`), 입력 모니터링 미사용 |
| 보안 입력 중 | 단독 입력은 OS가 `61`로 직접 처리 (`Shift` 겹침 보정은 `@MainActor` `TIS`) | `IsSecureEventInputEnabled()` 감지 시 `CGEvent` 대신 `@MainActor` `TISSelectInputSource` 사용 (OS 보안 정책에 따라 제한 가능) |

**Swift 6 `@MainActor` 격리**

- `TISCopyCurrentKeyboardInputSource`, `TISSelectInputSource` 등 `HIToolbox` 호출은 모두 `@MainActor`에 격리됩니다.
- 백그라운드 스레드 `TIS*` 호출로 발생하는 macOS 26, 27 메인 큐 어설션 크래시를 컴파일 타임에 차단합니다.

</details>

<details><summary>충돌 진단 및 자동 복구</summary>

**오입력 방지**

- 일반 타이핑 중 Caps Lock 단독 입력으로는 대문자 잠금이 활성화되지 않습니다.
- 대문자 잠금 정책은 `Shift + Caps Lock`(기본값, 기본 모드), 끄기(기본 모드), `400ms` 길게 누르기(확장 모드, 이벤트 전송 권한 필요) 3종입니다.
- 대문자 입력 직후 `Shift`가 완전히 떨어지기 전에 Caps Lock을 누르는 `Shift` 겹침 타이밍을 구분하여 오동작을 줄입니다.

**이벤트 기반 복구 (폴링 없음)**

- 주기적인 `hidutil` 폴링 루프를 실행하지 않습니다.
- `IORegistry` HID 장치 연결/해제 알림, `NSWorkspace` 잠자기 복귀, 화면 잠금 해제 이벤트에만 반응합니다.
- USB 또는 블루투스 키보드 연결 및 잠자기 복귀 시 `0.3초`, `2.0초` 2단계로 매핑을 재적용하고 잔류 대문자 잠금 상태를 해제합니다.

**자동 충돌 진단 항목**

이중 전환이나 무응답 시 흔한 원인 4가지를 자동으로 검사합니다.

1. 시스템 설정 보조 키 변경 또는 잔류 `hidutil` LaunchAgent(`UserKeyMapping`)
2. `Karabiner-Elements` 가상 키보드 데몬(`karabiner_grabber`, `Karabiner-VirtualHIDDevice`) 실행 여부
3. 동일 키를 점유하는 다른 한영 전환 앱 동시 실행
4. macOS 기본 `Caps Lock 키로 ABC 입력 소스 전환` 옵션 활성화

</details>

<details><summary>알려진 한계</summary>

시스템 프레임워크와 일부 비공개 인터페이스에 의존하므로 OS 및 하드웨어 제약이 존재합니다.

- **입력기 3개 이상 및 400ms 길게 누르기**: 일본어, 중국어 등을 추가하거나 `400ms` 길게 누르기를 선택하면 확장 모드와 이벤트 전송 권한(`CGPreflightPostEventAccess`)이 필요합니다(입력 모니터링 미사용). 입력기 3개 이상에서는 `InputSourceSelectionTracker`가 한국어·라틴 조합(또는 최근 사용 2개)을 기억하여 `@MainActor` `TISSelectInputSource`로 전환하며, `400ms` 길게 누름 확정 시 직전 입력 소스 ID를 복원합니다. 앱과 입력기 조합에 따라 동작이 일부 다를 수 있습니다.
- **블루투스 키보드 LED**: 내장 키보드와 대다수 유선 키보드는 `F19` 매핑 시 LED가 점등되지 않습니다. OS 신호 대신 펌웨어에서 LED를 자체 제어하는 일부 블루투스 키보드는 실제 대문자 상태와 LED 표시가 불일치할 수 있습니다.
- **자체 입력 상태 캐시 앱**: `문서마다 다른 입력 소스 자동 전환` 활성화 시, 또는 일부 크로스플랫폼 앱, 게임, 원격 데스크톱에서는 창 전환 직후 메뉴 막대 표시와 실제 입력 상태가 일시적으로 어긋날 수 있습니다.
- **단축키 `61`, `60` 및 기능키**: 기본 모드는 단축키 `61`(다음 입력 소스), 확장 모드는 `60`(이전 입력 소스)과 `F19`, `F18`, `F17`, `F16`, `F13` 중 유휴 키를 순서대로 할당합니다. 모두 점유된 경우 기존 설정을 덮어쓰지 않고 충돌 안내만 표시합니다.
- **비공개 API 의존**: `IOHIDEventSystemClientCreate`는 `IOKit.framework`에 공개 헤더가 없어 소형 C 브리지로 선언합니다. `CGSGetSymbolicHotKeyValue`, `CGSIsSymbolicHotKeyEnabled`는 `dlsym`으로 조회하고, 단축키 반영은 `/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings`를 실행합니다. 향후 macOS 업데이트에서 이름, 경로, 동작이 변경될 수 있습니다.
- **예외 처리 동작**
  - `IOHIDEventSystemClientCreate` 또는 키보드 목록 조회 실패 시 기존 백업을 유지하고 Carbon 및 단축키 변경을 되돌린 뒤 메뉴 막대 앱을 유지합니다.
  - `CGSessionCopyCurrentDictionary`가 `nil`이거나 세션 상태를 확인할 수 없으면 잠금 상태로 간주하여 해제 확인 전까지 매핑 재적용 및 하드웨어 Caps Lock 쓰기를 보류합니다.
  - `CGSGetSymbolicHotKeyValue` 누락 또는 오류 시 저장된 `com.apple.symbolichotkeys` 설정 값으로 적용 여부를 판별합니다.
  - `activateSettings` 누락, 실패, `1.5초` 초과 시 메인 스레드 블로킹 없이 종료하며, 이 경우 단축키가 즉시 반영되지 않을 수 있습니다.
  - 이벤트 전송 권한 부재, 유휴 기능키 2개 미만, `60` 충돌 시 확장 모드를 비활성화합니다. `61`이 비어 있으면 기본 모드로 대체하고, 모두 점유 시 기존 단축키를 변경하지 않습니다.
  - `Shift` 겹침 보정 또는 확장 모드 펄스 중 보안 입력 활성화, `CGPreflightPostEventAccess` 미허용, `CGEvent` 생성 실패 시 `@MainActor` `InputSourceSelectionTracker`와 `TISSelectInputSource`로 전환합니다.

</details>

<details><summary>소스에서 빌드</summary>

**요구 사항**

- macOS 14.0 이상
- Xcode 16.3 / Swift 6.2 이상 (`Package.swift`: `swift-tools-version: 6.2`)

**테스트 및 실행**

```bash
swift test
./Scripts/bundle.sh
open dist/CapSnap.app
```

`./Scripts/bundle.sh`는 `dist/CapSnap.app`을 생성하고 `Assets/AppIcon.icns`가 있으면 아이콘으로 포함하여 ad-hoc 서명합니다. Dock 아이콘 없이 메뉴 막대에서만 실행됩니다.

디버그 빌드 및 배포용 ZIP:

```bash
./Scripts/bundle.sh --debug
VERSION=1.0.0 ./Scripts/bundle.sh --zip
```

버전 및 Developer ID 서명 지정:

```bash
VERSION=1.0.0 BUILD_NUMBER=1 SIGN_IDENTITY="Developer ID Application: ..." ./Scripts/bundle.sh --zip
```

Developer ID 서명, 공증, 스테이플링, Gatekeeper 검증을 포함한 DMG 릴리스:

```bash
VERSION=1.0.0 ./Scripts/release.sh
```

결과물은 `dist/CapSnap.app`과 `dist/CapSnap-1.0.0.dmg`입니다.

</details>

## 기여 및 후원

- 버그 제보, 충돌 사례, 새로운 HUD 테마 제안과 PR을 환영합니다. 자세한 절차는 [CONTRIBUTING.md](CONTRIBUTING.md)를 확인해 주세요.

<div align="center">
  <br />
  <p><b>CapSnap이 도움이 되셨다면 저장소 ⭐ Star와 커피 한 잔으로 응원해 주세요!</b></p>
  <p>
    <a href="https://buymeacoffee.com/sobamemil" target="_blank">
      <img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="44" />
    </a>
    &nbsp;&nbsp;
    <a href="https://github.com/sponsors/sobamemil" target="_blank">
      <img src="docs/media/btn-github-sponsors.svg" alt="GitHub Sponsors" height="44" />
    </a>
    &nbsp;&nbsp;
    <a href="https://qr.kakaopay.com/Ej7plTuEi" target="_blank">
      <img src="docs/media/btn-kakaopay.svg" alt="카카오페이 후원" height="44" />
    </a>
  </p>
</div>

## 라이선스

GNU General Public License v3.0 (`GPL-3.0`). Copyright (c) 2026 sobamemil (SobaLabs). See [LICENSE](LICENSE).
