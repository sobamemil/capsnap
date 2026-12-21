# CapSnap 디자인 및 UX 라이팅 스펙

문서 목적: CapSnap macOS 앱의 전면 리디자인 기준을 정의한다. 구현 워커는 이 문서의 레이아웃, 컨트롤, 색상, 타이포그래피, 카피, 금지 항목을 그대로 따른다.

---

## 1. 디자인 원칙과 금지 목록

### 핵심 방향
- macOS 순정 시스템 설정(System Settings) 앱의 하위 설정 창처럼 절제되고 밀도 높은 네이티브 UI를 만든다.
- 처음 켠 사용자가 설명서를 읽지 않고도 3초 안에 무엇을 켜고 고르는지 이해할 수 있어야 한다.
- 장식용 컴포넌트, 상태 과시용 배지, 마케팅 문구를 모두 제거하고 기능과 정보 위계만 남긴다.

### 절대 금지 요소 (위반 시 검수 즉시 반려)
1. **타이틀바 겹침 구조 금지**: `.fullSizeContentView`, `titlebarAppearsTransparent = true` 사용 금지. 반드시 표준 macOS 타이틀바를 써서 신호등 버튼과 콘텐츠가 겹칠 수 없게 한다.
2. **AI 클리셰 장식 금지**:
   - 보라, 남색, 청록 그라데이션 및 네온 발광 효과(glow)
   - 상단 상태 히어로 카드(`StatusHeaderCard`), 그라데이션 아이콘 박스
   - 3단 커스텀 선택 카드(`CapsBehaviorPickerCards`)
   - 커스텀 반투명 카드 컨테이너(`capSnapCard()`)
   - 색깔 pill 배지 남발(`정상 동작`, `권장 · 무권한`, `Tier 1 전용`, `켜져 있음` 등)
   - 형광 발광 도트(HUD `dotView`, 메뉴바 컷아웃 경고 도트, 앱 아이콘 LED)
   - `DesignComponents.swift`의 기존 카드/배지 컴포넌트는 전부 제거하거나 대체한다.
3. **메인 UI 기술 용어 및 영문 원문 노출 금지**:
   - 아래 단어와 패턴은 메인 설정 화면, 초기 설정 마법사, 메뉴바 드롭다운, 툴팁에 절대 노출하지 않는다.
   - 금지어: `Tier 0`, `Tier 1`, `동작 계층`, `커널`, `HID`, `60번 슬롯`, `61번 슬롯`, `PostEvent`, `UserKeyMapping`, `TISSelectInputSource`, `TISRomanSwitchState`, `hidutil`, `LaunchAgent`, `확장 펄스 브리지`, `0ms`, `오버랩 방어`, `비정상 대문자 잠금 고착 자동 소거`, `0x` 16진수 코드, `ConflictItem.detail` 영문 원문, `fallbackReason` 영문 원문.
   - 모든 기술 진단 값은 하단 `진단 정보 보기` 접힘 영역 내부에만 격리한다.

---

## 2. 컬러, 타이포그래피, 간격 토큰

커스텀 RGB 색상을 만들지 않고 macOS 시스템 시맨틱 토큰만 사용한다.

| 용도 | 토큰 | 비고 |
| --- | --- | --- |
| 창/폼 배경 | `Form` + `.formStyle(.grouped)` 기본 배경 | 라이트/다크 자동 대응 |
| 주 텍스트 | `.primary` (`NSColor.labelColor`) | 컨트롤 레이블, 제목 |
| 보조 설명 | `.secondary` (`NSColor.secondaryLabelColor`) | 1줄 도움말, 진단 키 |
| 푸터/버전 | `.tertiary` (`NSColor.tertiaryLabelColor`) | 최하단 버전 표기 |
| 구분선 | 시스템 `Divider` / `Form(.grouped)` 기본 hairline | 1px hairline |
| 강조색 | `.accentColor` | 기본 버튼(`.borderedProminent`), 활성 토글에만 사용 |
| 경고 아이콘 | `.orange` | 주의 안내 아이콘에만 제한 사용 (배경 박스 금지) |
| 오류 아이콘 | `.red` | 차단 안내 아이콘에만 제한 사용 (배경 박스 금지) |

### 타이포그래피
- 기본 본문/컨트롤 레이블: macOS 시스템 기본 (`.body`, 13pt Regular, SF Pro / Apple SD Gothic Neo)
- 보조 설명: `.caption` (11pt Regular, `.secondary`, 최대 2줄, 가급적 1줄)
- 초기 설정 제목: `.headline` 또는 16pt Semibold (`.rounded` 디자인 변형 금지, 기본 시스템 서체 사용)
- 진단 영역 기술 값: `.caption` + `.monospacedDigit()` 또는 `.monospaced`

---

## 3. 설정 창 (`SettingsView`) 스펙

### 윈도우 규격 (`StatusMenuController.openSettingsWindow`)
- `styleMask`: `[.titled, .closable]`
- `window.title`: `"CapSnap"`
- `window.titlebarAppearsTransparent = false`
- `window.isMovableByWindowBackground = false`
- 창 크기:
  - 고정 폭: `400pt`
  - 기본 높이: 콘텐츠 높이에 자연스럽게 맞춤 (약 `340pt`에서 `440pt` 사이). `진단 정보 보기`를 펼치면 스크롤 또는 높이 확장으로 자연스럽게 수용한다 (`frame(width: 400)` + `minHeight: 340, maxHeight: 560`).
  - `NSHostingController`는 기본 safe area를 유지하여 타이틀바 아래부터 콘텐츠가 시작되게 한다.

### 레이아웃 구조 (`Form` + `.formStyle(.grouped)`)

```text
+------------------------------------------+
| (o) ( ) ( )           CapSnap            |  <- 표준 macOS 타이틀바 (겹침 0%)
+------------------------------------------+
| [조건부] 문제 있을 때만 조용한 안내 1행     |  <- 평소 완전히 숨김
+------------------------------------------+
| Caps Lock으로 한영 전환             [ON] |
| ---------------------------------------- |
| 대문자 잠금         [Shift + Caps Lock v] |
| Shift를 누른 채 Caps Lock을 누르면...      |
| (길게 누르기 선택 시에만)                   |
| 누르는 시간         [----o----]   0.4초   |
+------------------------------------------+
| 전환할 때 화면에 표시               [ON] |
| 로그인 시 자동 실행                [OFF] |
+------------------------------------------+
| > 진단 정보 보기                          |  <- 기본 접힘 (DisclosureGroup)
+------------------------------------------+
|               CapSnap 0.1.0              |  <- 11pt tertiary, 중앙 또는 우측
+------------------------------------------+
```

### Section 0: 조건부 문제 안내 (평소 숨김)
- **노출 조건**: `!coordinator.isPaused` 이면서 충돌(`!coordinator.conflicts.isEmpty`), 권한 부족(`preferences.capsBehavior == .holdToLock && !coordinator.hasPostEventPermission`), 엔진 오류(`coordinator.hasEngineFailure`), 키보드 경고(`coordinator.hasKeyboardWarning`) 중 하나라도 있을 때만 표시한다.
- **정상 상태 및 사용자가 직접 일시 중지한 상태에서는 이 섹션을 렌더링하지 않는다.**
- **레이아웃**: 네이티브 `Section` 안의 단일 `HStack(alignment: .center, spacing: 10)` 행. 커스텀 색깔 배경 박스나 pill 배지를 넣지 않는다.
  - 좌측: SF Symbol `exclamationmark.triangle.fill` (14pt, 차단/오류는 `.red`, 주의는 `.orange`)
  - 중앙: 1~2줄 일상 한국어 안내 문구 (`.callout`, `.primary`)
  - 우측: 단일 행동 버튼 (`.buttonStyle(.bordered)`, `.controlSize(.small)`)
- **우선순위별 카피 매핑** (가장 심각한 1건만 표시, 나머지는 `진단 정보 보기`에서 확인):

| 우선순위 | 조건 | 메인 안내 문구 (일상 한국어) | 버튼 레이블 | 버튼 동작 |
| --- | --- | --- | --- | --- |
| 1 | `nativeCapsLockSwitchEnabled` | macOS 기본 Caps Lock 전환이 켜져 있어 두 번 바뀔 수 있어요. | 바로 끄기 | `disableNativeCapsLockSwitchNow()` |
| 2 | `systemModifierMapping` | 시스템 설정에서 Caps Lock이 다른 키로 바뀌어 있어요. | 설정 열기 | `openModifierKeysSettings()` |
| 3 | `karabinerActive` | Karabiner-Elements가 Caps Lock을 먼저 사용하고 있어요. | 다시 확인 | `refreshConflicts()` |
| 4 | `competingAppRunning` | 다른 한영 전환 앱이 함께 실행 중이에요. | 다시 확인 | `refreshConflicts()` |
| 5 | 권한 필요 (`!hasPostEventPermission` && (`holdToLock` 또는 `requiresPostEventPermission`)) | 이 방식을 쓰려면 손쉬운 사용 권한이 필요해요. | 권한 허용 | `requestPostEventPermission()` (시스템 설정 필요 시 `openAccessibilityPrivacySettings()`) |
| 6 | 단축키/외부 매핑 충돌 (`resolutionUnavailable`, `symbolicHotKeyMismatch`, `externalMappingSuspended`, `foreignUserKeyMapping`, `engineApplyError`) | 다른 키보드 설정과 겹쳐 전환을 적용하지 못했어요. | 다시 적용 | `reapplyWithManualOverride()` (외부 매핑 보류 시 `unstickCapsLockNow()`) |
| 7 | `hasKeyboardWarning` | 연결된 키보드에 설정을 적용하지 못했어요. | 다시 적용 | `unstickCapsLockNow()` |

### Section 1: 핵심 동작 (섹션 헤더 생략)
1. **Caps Lock으로 한영 전환**
   - 컨트롤: `Toggle("Caps Lock으로 한영 전환", isOn: ...)` (`.toggleStyle(.switch)`)
   - 바인딩: `get: !coordinator.isPaused`, `set: enabled ? coordinator.resume() : coordinator.pause()`
   - 보조 문구 없음 (레이블 자체로 의미가 완전함).

2. **대문자 잠금**
   - 컨트롤: 네이티브 `Picker("대문자 잠금", selection: $preferences.capsBehavior)` (`.pickerStyle(.menu)`)
   - 선택지 레이블:
     - `.shiftCapsLock`: `"Shift + Caps Lock"`
     - `.disabled`: `"사용 안 함"`
     - `.holdToLock`: `"길게 누르기"`
   - 행 아래 1줄 보조 설명 (`.caption`, `.secondary`, 현재 선택에 따라 변경):
     - `.shiftCapsLock`: `"Shift를 누른 채 Caps Lock을 누르면 대문자가 고정돼요."`
     - `.disabled`: `"Caps Lock은 한영 전환에만 사용하고 대문자 잠금은 꺼둬요."`
     - `.holdToLock`: `"Caps Lock을 잠깐 길게 누르면 대문자가 고정돼요."`
   - **조건부 행 (`preferences.capsBehavior == .holdToLock`일 때만 표시)**:
     - `누르는 시간`: `Slider(in: 250...700, step: 50)` + 우측 값 텍스트 `String(format: "%.2f초", Double(preferences.holdThresholdMs) / 1000.0)` (예: `0.40초`, `.monospacedDigit()`, `.secondary`).
     - 다른 모드에서는 이 행을 비활성 상태로 남기지 않고 완전히 숨긴다.

3. **메인 화면에서 제거하는 세부 설정**:
   - `Shift 오버랩 방어 시간` 슬라이더: 메인 화면에서 제거 (내부 기본값 `120ms` 자동 유지).
   - `단독 Caps Lock 입력 시 대문자 잠금 해제` 토글: 메인 화면에서 제거 (내부 기본값 유지).
   - `비정상 대문자 잠금 고착 자동 소거` 토글: 메인 화면에서 제거 (내부 기본값 `true` 자동 유지).

### Section 2: 표시 및 실행 (섹션 헤더 생략)
1. **전환할 때 화면에 표시**
   - 컨트롤: `Toggle("전환할 때 화면에 표시", isOn: $preferences.hudEnabled)` (`.toggleStyle(.switch)`)
   - 보조 설명 (`.caption`, `.secondary`): `"한영이 바뀔 때 화면 위쪽에 잠깐 알려줘요."`
   - 별도의 `미리보기` 버튼을 두지 않는다. 사용자가 이 토글을 `OFF -> ON`으로 켤 때 `coordinator.hudController.show(.language(badge: coordinator.currentBadgeText))`를 1회 호출해 자연스럽게 미리 보여준다.

2. **로그인 시 자동 실행**
   - 컨트롤: `Toggle("로그인 시 자동 실행", isOn: ...)` (`.toggleStyle(.switch)`)
   - `coordinator.launchAtLoginRequiresApproval == true`인 경우에만 바로 아래에 1줄 안내(`"시스템 설정 > 로그인 항목에서 허용해 주세요."`, `.caption`, `.secondary`) + `열기` 버튼(`.controlSize(.small)`)을 조용히 표시한다.
   - `launchAtLoginError`가 있을 때도 영어 오류 원문 대신 `"자동 실행을 설정하지 못했어요. 시스템 설정에서 직접 추가해 주세요."`로 치환해 표시한다.

### Section 3: 진단 정보 보기 (기본 접힘)
- 컨트롤: `Section` 내부 `DisclosureGroup("진단 정보 보기", isExpanded: $showDiagnostics)` (`@State private var showDiagnostics = false`).
- 펼쳤을 때만 아래 항목을 네이티브 `LabeledContent`로 간결히 표시한다 (`.caption` / `.callout`, `.secondary` 키):
  - `현재 입력기`: `"\(coordinator.currentSourceName) (\(coordinator.enabledInputSourceCount)개 활성)"`
  - `적용된 키보드`: `"\(coordinator.mappedKeyboardCount)대"` (실패 대수가 있으면 `", 실패 \(coordinator.failedKeyboardCount)대"`)
  - `동작 방식`:
    - 일시 중지: `"일시 중지됨"`
    - 오류/보류: `"적용 보류"`
    - Tier 0: `"기본 방식 (권한 불필요)"`
    - Tier 1: `"확장 방식 (손쉬운 사용)"`
  - `키 매핑`: `coordinator.mappingSummaryText` (내부 진단 전용이므로 여기에만 표시)
  - `손쉬운 사용 권한`: `coordinator.hasPostEventPermission ? "허용됨" : "미허용"`
  - `감지된 항목`: 충돌이 없으면 `"없음"`, 있으면 각 `ConflictItem`의 한국어 1줄 요약과 필요 시 액션 버튼 배치 (여전히 16진수 코드와 영문 원문은 사용자가 복사할 필요가 없으면 숨기고, 한국어 요약만 표시).
  - 하단 보조 액션 행 (`HStack`):
    - `다시 적용` (`coordinator.unstickCapsLockNow()`, `.controlSize(.small)`)
    - `초기 설정 다시 열기` (`onOpenWizard()`, `.controlSize(.small)`)
- **최하단 푸터**:
  - `Text("CapSnap 0.1.0")` (`.caption2`, `.tertiary`)을 하단에 간결히 배치. 리포지토리 주소, 마케팅 슬로건 제거.

---

## 4. 초기 설정 마법사 (`SetupWizardView`) 스펙

### 윈도우 규격 (`StatusMenuController.openWizardWindow`)
- `styleMask`: `[.titled, .closable]`
- `window.title`: `"CapSnap 시작하기"`
- `window.titlebarAppearsTransparent = false`
- `window.isMovableByWindowBackground = false`
- 고정 폭 `380pt`, 스크롤이 필요 없는 컴팩트 높이 (약 `320pt`에서 `360pt`).

### 레이아웃 구조 (3줄 체크리스트 + 단일 `적용` 버튼)

```text
+----------------------------------------+
| (o) ( )         CapSnap 시작하기        |  <- 표준 타이틀바
+----------------------------------------+
|  [AppIcon 44pt]  CapSnap 시작하기       |
|                  Caps Lock으로 바로     |
|                  한영을 전환해요.        |
+----------------------------------------+
|  [✓] macOS 기본 Caps Lock 전환 끄기     |  <- 켜져 있으면 적용 시 자동 해제
|  ------------------------------------  |
|  대문자 잠금        [Shift + Caps Lock] |  <- Picker (.menu)
|  ------------------------------------  |
|  로그인 시 자동 실행               [OFF] |  <- Toggle (.switch)
+----------------------------------------+
|                                [ 적용 ] |  <- 단일 Prominent 버튼
+----------------------------------------+
```

### 상세 동작
1. **헤더 영역** (상단 여백 `16pt`, 좌우 `20pt`):
   - 좌측: `NSApp.applicationIconImage` (`44 x 44pt`)
   - 우측:
     - `CapSnap 시작하기` (15pt Semibold, `.primary`)
     - `Caps Lock으로 바로 한영을 전환해요.` (12pt Regular, `.secondary`)
2. **3줄 체크리스트 (`Form` + `.formStyle(.grouped)`)**:
   - **1행 — macOS 기본 Caps Lock 전환 끄기**:
     - `coordinator.isNativeCapsSwitchEnabled == false`이면 `checkmark.circle.fill` (`.secondary`, 14pt) + `macOS 기본 전환 꺼짐`
     - `true`이면 `Toggle("macOS 기본 Caps Lock 전환 끄기", isOn: $disableNativeOnApply)` (기본값 `true`)로 표시해, 사용자가 아래 `적용`을 누를 때 한 번에 꺼지게 한다.
   - **2행 — 대문자 잠금**:
     - 네이티브 `Picker("대문자 잠금", selection: $preferences.capsBehavior)` (`Shift + Caps Lock` / `사용 안 함` / `길게 누르기`).
     - `길게 누르기` 선택 + 권한 미승인 시 행 하단에 1줄 안내(`"적용 후 손쉬운 사용 권한을 허용해 주세요."`, `.caption`, `.secondary`)만 조용히 표시.
   - **3행 — 로그인 시 자동 실행**:
     - 네이티브 `Toggle("로그인 시 자동 실행", isOn: ...)`
3. **하단 푸터 바**:
   - 상단 1px `Divider()`
   - 우측 정렬 단일 버튼 `적용` (`.buttonStyle(.borderedProminent)`, `.keyboardShortcut(.defaultAction)`).
   - 클릭 시:
     1. `disableNativeOnApply && coordinator.isNativeCapsSwitchEnabled`이면 `coordinator.disableNativeCapsLockSwitchNow()` 호출
     2. `preferences.capsBehavior == .holdToLock && !coordinator.hasPostEventPermission`이면 `coordinator.requestPostEventPermission()` 호출
     3. `preferences.hasCompletedWizard = true`
     4. `coordinator.reapplyNow(manualUserOverride: false)`
     5. `onFinish()`로 마법사 창 닫기

---

## 5. 메뉴바 아이콘 및 드롭다운 (`StatusMenuController`)

### 메뉴바 아이콘 (장식·테두리·도트 제거, 순정 미니멀 타이포)
- 기존 둥근 사각형 테두리, 점선, 우측 상단 컷아웃 alert dot, `.rounded` bold 폰트를 모두 제거한다.
- **렌더링 규격** (`isTemplate = true`, 1x/2x `@MainActor` 비트맵 유지):
  - 서체: SF Pro / Apple SD Gothic Neo **Medium 12.5pt** (macOS 메뉴바 기본 텍스트 및 Apple 순정 입력기 아이콘과 동일한 시각 무게).
  - 표시 문자열:
    - 한글 입력: `"한"`
    - 영문 입력: `"A"` (또는 기존 `"EN"` 대신 1글자 `"A"`로 폭 흔들림 최소화. `currentBadgeText`가 `"EN"`이면 `"A"`로 매핑하거나 2글자 이내 유지).
    - 대문자 잠금 켜짐: 글자 우측 `2pt` 간격에 SF Symbol `capslock` (`10pt`, `.medium`) 추가.
    - 일시 중지: 동일 텍스트를 `alpha = 0.42`로 조용히 흐림 처리 (점선 금지).
    - 차단 충돌 또는 적용 실패: 도트 대신 글자 우측 `2pt` 간격에 SF Symbol `exclamationmark.triangle` (`10pt`, `.medium`) 1개만 모노크롬으로 표시.
  - 좌우 여백: 각 `4pt`, 이미지 높이 `18pt`, 수직 광학 중앙 정렬.
- **툴팁 (`button.toolTip`)**:
  - 정상: `"CapSnap · \(coordinator.currentSourceName)"`
  - 일시 중지: `"CapSnap · 일시 중지됨"`
  - 문제 있음: `"CapSnap · 확인 필요"`
  - `Tier 0`, `Tier 1` 문자열 제거.

### 드롭다운 메뉴 (`NSMenu`)
기술 용어를 모두 제거하고 6개 핵심 항목으로 축소한다.

```text
한영 전환 켜짐 · 두벌식            (비활성 상태 텍스트)
[문제 있을 때만] 확인이 필요해요    (클릭 시 설정 창 열기)
------------------------------
한영 전환 일시 중지                (일시 중지 중이면 "한영 전환 다시 켜기")
대문자 잠금 해제                   (대문자 잠금 켜짐 또는 복구 필요 시; 평소 "다시 적용")
------------------------------
설정...                      ⌘,
CapSnap 종료                 ⌘Q
```

- 제거 항목: `Tier 0 · 무권한 0ms`, `Caps Lock → F19`, `충돌 다시 검사`, `설정 마법사...` (설정 창 `진단 정보 보기` 내부로 이동).

---

## 6. 전환 HUD (`HUDPanelController`)

### 변경 요약
- 기존 형광 파랑/민트/노랑 발광 `dotView`와 `shadowRadius: 5` 글로우를 완전히 삭제한다.
- 강제 `.vibrantDark` 고정 대신 시스템 현재 외관(라이트/다크)을 따르는 `NSVisualEffectView` (`.hudWindow`, `.behindWindow`, `.active`)를 사용한다.
- `0.92 -> 1.0` 팝 스케일 애니메이션을 제거하고 순수 페이드 전환만 사용한다.

### 시각 규격
- **형태**: 슬림 캡슐, 높이 `34pt`, `cornerRadius = 17pt` (`.continuous`), 좌우 내부 패딩 `16pt`, 최소 폭 `60pt`.
- **테두리**: 1px hairline (`NSColor.separatorColor` 또는 라이트 `black 0.08` / 다크 `white 0.14`).
- **내용**:
  - 한영 전환 (`.language`): 도트와 아이콘 없이 중앙 정렬 단일 텍스트 (`"한"` 또는 `"A"`/`"EN"`), `NSFont.systemFont(ofSize: 15, weight: .semibold)`, `NSColor.labelColor`.
  - 대문자 잠금 (`.capsLock`): SF Symbol `capslock.fill` (켜짐) / `capslock` (꺼짐) `12.5pt` Semibold + 간격 `6pt` + `"대문자 잠금"` / `"대문자 해제"`, `NSFont.systemFont(ofSize: 13, weight: .medium)`, `NSColor.labelColor`.
- **애니메이션**:
  - 등장: `alpha 0 -> 1`, `0.08s`, `.easeOut` (스케일 변환 없음)
  - 유지: `0.40s`
  - 퇴장: `alpha 1 -> 0`, `0.18s`, `.easeIn`
- **위치**: 활성 화면 상단 중앙 (`visible.maxY - panelSize.height - 20`), `orderFrontRegardless()`로 포커스 비탈취 유지.

---

## 7. 앱 아이콘 (`Assets/AppIcon.icns`, `Assets/AppIcon-512.png`) 스펙

### 아트 디렉션: Apple 매트 알루미늄 화이트 키 표면 + 스위스 모노크롬 타이포
- **배경 실루엣**: 표준 macOS 스쿼클 (`100, 100, 824, 824`, superellipse `n = 5.0`).
- **표면 팔레트 (100% 무채색, 보라/남색/네온 0%)**:
  - 베이스: 매트 오프화이트 (`#FAFAFC` 상단 → `#ECECF0` 하단, 아주 미세한 자연광 그라데이션)
  - 외곽선: 2px hairline (`rgba(0, 0, 0, 0.11)`), 밝은 배경에서도 실루엣이 단단하게 서도록 절제된 드롭섀도우(`offset: (0, 14), blur: 26, alpha: 0.18`)
  - 내부 키 프레임: 가짜 3D 스커트나 두꺼운 베벨 없이, 스쿼클 안쪽에 정갈한 단일 2D 키 경계선(`inset 56`, 얇은 `2px` hairline `rgba(0, 0, 0, 0.07)` + 상단 1px 미세 반사광 `rgba(255, 255, 255, 0.85)`)으로 MacBook 키캡의 정밀함만 암시
- **조형 요소 (단 2가지, LED 도트 없음)**:
  1. **좌상단 Caps Lock 기호 (`⇪`)**: 실제 Mac 키보드 Caps Lock 각인처럼 좌상단에 정밀 벡터로 작도한 기하학 윤곽 심볼 (`#7C7C82` 미드 그레이, 균일한 선 굵기).
  2. **중앙 주역 타이포 (`한 | A`)**:
     - `한` (`AppleSDGothicNeo-Bold`, 딥 차콜 `#18181B`)
     - 중앙 얇은 수직 hairline 구분선 (`#C6C6CC`, 둥근 끝단)
     - `A` (`SF Pro` Bold, 딥 차콜 `#18181B`, `한`과 광학 높이 및 스트로크 무게 균형 맞춤)
- **크기별 광학 최적화**:
  - `64px` ~ `1024px`: 좌상단 `⇪` + 중앙 `한 | A` 전체 구성
  - `32px`: 가독성 확보를 위해 `한 | A` 비율 확대 및 선 굵기 보정
  - `16px`: 획 뭉개짐 방지를 위해 중앙에 굵고 선명한 기하학 `⇪` 심볼 단독 표시

---

## 8. 구현 체크리스트 (다음 UI 구현 턴용)

- [ ] `StatusMenuController.swift`: 설정/마법사 창의 `.fullSizeContentView`, `titlebarAppearsTransparent = true` 제거, 폭 `400pt` / `380pt` 적용
- [ ] `StatusMenuController.swift`: 메뉴바 아이콘에서 테두리·점선·경고 도트 제거, 순수 모노크롬 타이포로 변경, 드롭다운 메뉴 6항목 축소 및 기술어 제거
- [ ] `SettingsView.swift`: `Form(.grouped)` 전환, 조건부 안내 1행 + 핵심 설정 4개 + `진단 정보 보기` `DisclosureGroup` 구조로 재작성
- [ ] `SetupWizardView.swift`: 3줄 체크리스트 + `적용` 단일 버튼 구조로 재작성
- [ ] `DesignComponents.swift`: `StatusHeaderCard`, `CapsBehaviorPickerCards`, `capSnapCard` 등 구식 AI 카드 컴포넌트 삭제
- [ ] `HUDPanelController.swift`: `dotView` 및 네온 색상, 스케일 팝 애니메이션 삭제, 시맨틱 적응형 슬림 캡슐 적용
- [ ] 실물 스크린샷 검수: 설정 창(정상/오류/진단 펼침), 마법사 창, 메뉴바, 전환 HUD를 실제 캡처해 디자인 디렉터 검수 통과 후 완료
