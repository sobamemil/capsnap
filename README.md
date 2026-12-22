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

<p align="center">
  <a href="https://github.com/sobamemil/capsnap/releases/latest">
    <img src="https://img.shields.io/badge/DMG_%EB%8B%A4%EC%9A%B4%EB%A1%9C%EB%93%9C-v1.0.0-1D1D1F?style=for-the-badge&logo=apple&logoColor=white&labelColor=303136" alt="DMG 다운로드" />
  </a>
</p>

<a href="docs/media/demo-hero.gif"><img src="docs/media/demo-hero.gif" width="640" alt="CapSnap HUD Demo" /></a>

</div>

macOS 기본 Caps Lock 한영 전환이 한 박자 늦게 느껴져서 직접 만든 메뉴 막대 앱이에요. 한국어와 영어 입력기 2개만 쓰면 따로 권한을 켜지 않아도 바로 동작해요. 일본어나 중국어처럼 입력기를 3개 이상 켜 두었거나 400ms 길게 누르기를 고르면 확장 모드로 바뀌고, 이때만 이벤트 전송 권한(`CGPreflightPostEventAccess`)을 요청해요.

## 설치

### 직접 다운로드

<a href="https://github.com/sobamemil/capsnap/releases/latest"><img src="https://img.shields.io/badge/DMG_%EB%8B%A4%EC%9A%B4%EB%A1%9C%EB%93%9C-v1.0.0-1D1D1F?style=for-the-badge&logo=apple&logoColor=white&labelColor=303136" alt="DMG 다운로드" /></a>

Apple 공증을 마친 DMG(1.4 MB)예요. 내려받아서 `Applications` 폴더에 넣고 실행하면 돼요.

### Homebrew로 설치

```bash
brew install --cask sobamemil/tap/capsnap
```

처음 실행하면 설정 창에서 **적용**을 한 번 눌러 주세요. 그래야 키 매핑이 켜져요.

## 전환 표시 7가지

<p align="center"><a href="docs/media/themes-gallery.png"><img src="docs/media/themes-gallery.png" width="800" alt="CapSnap 7가지 전환 표시" /></a></p>

조용한 기본 표시부터 노치에 매달리는 고양이까지, 설정에서 미리 보고 고를 수 있어요.

## 기본 전환과 뭐가 다른가요?

macOS는 Caps Lock을 짧게 눌러 한영을 바꾸는 건지, 길게 눌러 대문자 잠금을 켜는 건지 구분하려고 잠깐 기다려요. CapSnap은 키가 눌리는 순간 바로 바꾸고, 대문자 잠금은 `Shift + Caps Lock`으로 옮겼어요.

| 항목 | macOS 기본 전환 | CapSnap 기본 설정 |
| :--- | :--- | :--- |
| 바뀌는 시점 | 길게 누르는지 기다린 뒤 | 키를 누르는 순간 |
| 대문자 잠금 | Caps Lock 길게 누르기 | `Shift + Caps Lock` |
| 화면 표시 | 시스템 기본 | 7가지 스타일 |
| 추가 권한 | 없음 | 없음 |

한영 입력기 2개만 쓰는 기본 모드에서는 추가 권한이 필요 없어요. 입력기 3개 이상이나 400ms 길게 누르기를 쓰는 확장 모드에서만 이벤트 전송 권한(`CGPreflightPostEventAccess`)이 필요하고, 입력 모니터링 권한은 쓰지 않아요.

## 설정과 기능

<p align="center"><a href="docs/media/settings-preview.png"><img src="docs/media/settings-preview.png" width="520" alt="CapSnap 설정 화면" /></a></p>

- 대문자 잠금 방식 고르기 (`Shift + Caps Lock`, 끄기, 400ms 길게 누르기)
- 메뉴 막대 아이콘 설정 (`⇪`, `한/A`, 숨기기)
- 전환할 때 효과음과 트랙패드 진동
- 전체화면 앱에서는 전환 표시 숨기기
- 외장 키보드를 꽂거나 잠자기에서 깨어나면 매핑 다시 맞추기

## 기술 메모

<details><summary>권한 없이 어떻게 전환하나요?</summary>

**기본 모드**

- 앱 안에서 `IOHIDEventSystemClient`로 커널 HID 단계의 `Caps Lock -> F19`(`0x700000039 -> 0x70000006E`) 매핑을 걸고, macOS 입력 소스 전환 단축키(`61`번)에 바로 연결해요.
- 전역 `CGEventTap`으로 키 입력을 가로채지 않아요. 그래서 접근성과 입력 모니터링 권한을 둘 다 켜지 않아도 돼요.
- 키를 뗄 때가 아니라 누를 때 OS와 WindowServer 경로로 바로 바뀌어요.
- 비밀번호 칸, 시스템 인증 창, 터미널 `sudo` 프롬프트처럼 보안 입력(Secure Event Input)이 켜진 곳에서도 Caps Lock을 그냥 누르면 OS가 커널 매핑과 `61`번 단축키를 직접 처리해요. 다만 `Shift`가 겹친 순간을 보정할 때나 확장 모드에서는 `CGEvent` 펄스 대신 `@MainActor` `TISSelectInputSource`로 돌아가요.

**기본 모드와 확장 모드**

| 항목 | 기본 모드 | 확장 모드 |
| :--- | :--- | :--- |
| 언제 쓰나요 | 한영 2개 + `Shift + Caps Lock` 또는 끄기 (`61`번이 비어 있을 때) | 입력기 3개 이상, `400ms` 길게 누르기, 또는 `61`번을 다른 앱이 쓰는 경우 (`60`번이 비어 있고 이벤트 전송 권한 허용 시) |
| 전환 경로 | 커널 HID(`Caps Lock -> F19` 등 비어 있는 기능키)를 `61`번 단축키에 연결 (`Shift` 겹침 보정 때만 Carbon으로 받아 펄스 또는 `@MainActor` `TIS`로 전환) | 커널 HID 트리거 + Carbon `RegisterEventHotKey`. 입력기 2개면 `CGEvent` 펄스로 `60`번 호출, 3개 이상이면 `InputSourceSelectionTracker`(한국어·라틴 또는 최근 쓴 2개)로 `@MainActor` `TISSelectInputSource` 직접 호출 |
| 필요한 권한 | 없음 | 이벤트 전송(`CGPreflightPostEventAccess`), 입력 모니터링 미사용 |
| 보안 입력 중 | 단독 입력은 OS가 `61`번으로 직접 처리 (`Shift` 겹침 보정은 `@MainActor` `TIS`) | `IsSecureEventInputEnabled()` 감지 시 `CGEvent` 대신 `@MainActor` `TISSelectInputSource` 사용 (보안 입력 정책에 따라 제한될 수 있음) |

**Swift 6 `@MainActor` 격리**

- `TISCopyCurrentKeyboardInputSource`, `TISSelectInputSource` 같은 `HIToolbox` 호출은 전부 `@MainActor`에 묶어 뒀어요.
- 백그라운드 스레드에서 `TIS*` 함수를 부르면 macOS 26, 27에서 메인 큐 어설션 크래시가 날 수 있는데, Swift 6 컴파일러가 아예 막아 줘요.

</details>

<details><summary>충돌 검사와 자동 복구</summary>

**대문자가 실수로 켜지지 않게**

- 평소 타이핑하다 Caps Lock만 누르면 대문자 잠금이 켜지지 않아요.
- 대문자 잠금은 `Shift + Caps Lock`(기본값, 기본 모드), 끄기(기본 모드), `400ms` 길게 누르기(확장 모드, 이벤트 전송 권한 필요) 중에서 고르면 돼요.
- 영문 대문자를 치고 `Shift`에서 손가락이 아직 안 떨어졌는데 Caps Lock을 누르는 타이밍도 따로 구분해요. 그래서 한영이 바뀌어야 할 때 대문자 잠금이 켜지는 실수를 줄여 줘요.

**폴링 없이 알아서 다시 맞추기**

- 1초마다 `hidutil`을 돌리는 식의 폴링은 하지 않아요.
- `IORegistry`의 HID 장치 연결/해제 알림과 `NSWorkspace` 잠자기 복귀, 화면 잠금 해제 알림만 받아서 움직여요.
- USB나 블루투스 키보드를 연결하거나 잠자기에서 깨어나면 `0.3초` 뒤에 한 번, `2.0초` 뒤에 한 번 더 매핑을 다시 걸어요. 이상하게 켜져 남아 있는 대문자 잠금도 같이 풀어 줘요.

**자주 겪는 충돌 4가지**

한영이 두 번씩 바뀌거나 매핑이 먹히지 않을 때 흔한 원인 4가지를 앱이 스스로 확인해요.

1. 시스템 설정의 보조 키가 바뀌어 있거나, `FOCD` 같은 `hidutil` LaunchAgent(`UserKeyMapping`)가 남아 있는 경우
2. `Karabiner-Elements` 가상 키보드 데몬(`karabiner_grabber`, `Karabiner-VirtualHIDDevice`)이 켜져 있는 경우
3. 같은 키를 잡는 다른 한영 전환 앱이 함께 켜져 있는 경우
4. macOS 기본 `Caps Lock 키로 ABC 입력 소스 전환` 옵션이 켜져 있는 경우

</details>

<details><summary>알려진 한계</summary>

시스템 프레임워크와 일부 비공개 인터페이스에 기대는 앱이라, 아래 상황은 OS나 하드웨어 쪽 한계가 있어요.

- **입력기 3개 이상과 400ms 길게 누르기**: 일본어, 중국어 등을 같이 쓰거나 `400ms` 길게 누르기를 켜면 기본 모드의 단축키 순환만으로는 안 돼서 확장 모드로 돌아가요. 이때 이벤트 전송 권한(`CGPreflightPostEventAccess`)이 필요하고 입력 모니터링 권한은 쓰지 않아요. 입력기가 3개 이상이면 다른 언어로 밀리지 않도록 `InputSourceSelectionTracker`가 최근에 쓴 한국어·라틴 짝(또는 상위 2개)을 기억했다가 `@MainActor` `TISSelectInputSource`로 바로 바꿔 줘요. `400ms` 길게 누르기로 확정되면 직전 입력 소스 ID로 되돌려 놓고요. 다만 앱이나 입력기 조합에 따라 움직임이 조금씩 다를 수 있어요.
- **블루투스 키보드 LED**: 맥북 내장 키보드나 대부분 유선 키보드는 `F19`로 매핑하면 불필요한 LED가 안 켜져요. 일부 블루투스 키보드는 OS 신호를 보지 않고 키보드 펌웨어가 스스로 불을 켜고 끄기 때문에, 실제 대문자 상태와 LED가 어긋날 수 있어요.
- **앱마다 따로 들고 있는 입력기 상태**: `문서마다 다른 입력 소스 자동 전환`을 켜 뒀거나, 자체 입력 상태를 캐시하는 크로스플랫폼 앱, 게임, 원격 데스크톱에서는 창을 바꾼 직후 메뉴 막대 표시와 실제 입력이 잠깐 어긋날 수 있어요.
- **단축키 61번, 60번과 기능키 자리**: 기본 모드는 시스템 단축키 `61`번(다음 입력 소스), 확장 모드는 `60`번(이전 입력 소스)과 `F19`, `F18`, `F17`, `F16`, `F13` 중 비어 있는 키를 순서대로 골라 써요. `61`번과 `60`번이 둘 다 차 있거나 쓸 수 있는 기능키가 없으면 기존 단축키를 덮어쓰지 않고 적용을 멈춘 뒤 충돌 안내만 띄워요.
- **비공개 API 의존**: `IOHIDEventSystemClientCreate`는 `IOKit.framework` 안에 있지만 공개 헤더에 없어서 작은 C 브리지로 선언해 써요. `CGSGetSymbolicHotKeyValue`와 `CGSIsSymbolicHotKeyEnabled`는 `dlsym`으로 찾고, 단축키 변경을 반영할 때는 `/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings`를 실행해요. macOS가 업데이트되면서 이름이나 경로가 바뀌면 관련 기능이 제한될 수 있어요.
- **중간에 실패하면 이렇게 동작해요**
  - `IOHIDEventSystemClientCreate`나 키보드 목록 조회에 실패하면 기존 백업은 그대로 두고 Carbon과 단축키 변경을 되돌린 뒤 메뉴 막대 앱만 계속 띄워 둬요.
  - `CGSessionCopyCurrentDictionary`가 `nil`이거나 잠금 여부를 알 수 없으면 일단 잠긴 상태로 보고, 실제로 풀릴 때까지 매핑 재적용과 하드웨어 Caps Lock 쓰기를 막아요.
  - `CGSGetSymbolicHotKeyValue`를 못 찾거나 오류가 나면 저장된 `com.apple.symbolichotkeys` 설정 값으로 적용 여부를 확인해요.
  - `activateSettings`가 없거나 실패하거나 `1.5초` 안에 안 끝나면 메인 스레드를 붙잡지 않고 그냥 넘어가요. 이때는 단축키 변경이 바로 반영되지 않을 수 있어요.
  - 이벤트 전송 권한이 없거나 빈 기능키가 2개 미만이거나 `60`번을 다른 단축키가 쓰고 있으면 확장 모드는 못 써요. 대신 `61`번이 비어 있으면 기본 모드로 내려가고, `61`번까지 차 있으면 아무것도 건드리지 않고 멈춰요.
  - `Shift` 겹침 보정이나 확장 모드 펄스 전환 중에 보안 입력이 켜져 있거나 `CGPreflightPostEventAccess`, `CGEvent` 생성에 실패하면 `@MainActor` `InputSourceSelectionTracker`와 `TISSelectInputSource`로 바로 전환해요.

</details>

<details><summary>직접 빌드하기</summary>

**필요한 환경**

- macOS 14.0 이상
- Xcode 16.3 / Swift 6.2 이상 (`Package.swift`의 `swift-tools-version: 6.2`)

**테스트와 실행**

```bash
swift test
```

```bash
./Scripts/bundle.sh
open dist/CapSnap.app
```

`./Scripts/bundle.sh`는 `dist/CapSnap.app`을 만들고 `Assets/AppIcon.icns`가 있으면 아이콘으로 넣은 뒤 로컬 ad-hoc 서명을 해요. Dock 아이콘 없이 메뉴 막대에서만 떠요.

디버그 번들과 배포용 ZIP 만들기:

```bash
./Scripts/bundle.sh --debug
VERSION=1.0.0 ./Scripts/bundle.sh --zip
```

`dist/CapSnap-1.0.0.zip`이 만들어져요. 버전과 Developer ID 서명을 지정하려면:

```bash
VERSION=1.0.0 BUILD_NUMBER=1 SIGN_IDENTITY="Developer ID Application: ..." ./Scripts/bundle.sh --zip
```

Developer ID 서명, 공증, 스테이플링, Gatekeeper 확인까지 포함한 DMG 릴리스:

```bash
VERSION=1.0.0 ./Scripts/release.sh
```

`dist/CapSnap.app`과 `dist/CapSnap-1.0.0.dmg`가 나와요.

</details>

## 참고한 프로젝트와 라이선스

만들면서 `gksdud`, `keystone`, `FOCD`, `hankey`, `HangulKeyChanger`, `macism`, `kawa`를 많이 참고했어요. 좋은 아이디어를 공개해 주신 분들과 기여자들께 감사해요.

MIT License. Copyright (c) 2026 sobamemil (SobaLabs). 자세한 내용은 [LICENSE](LICENSE)에 있어요.
