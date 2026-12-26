# Contributing to CapSnap

CapSnap에 관심을 가져 주시고 기여해 주셔서 감사합니다. 버그 제보, 문서 개선, 코드 PR 모두 환영합니다.

## 개발 환경

- macOS 14.0 이상
- Xcode 16.3 / Swift 6.2 이상

```bash
swift test
./Scripts/bundle.sh
open dist/CapSnap.app
```

## PR 가이드라인

1. 변경 범위가 명확하도록 기능·수정 단위로 PR을 나눠 주세요.
2. `HIToolbox` (`TIS*`) 호출은 반드시 `@MainActor`에 격리해야 합니다.
3. 기본 모드(한영 2개 입력기)에서 추가 권한 없이 동작하는 원칙을 유지해 주세요.
4. PR 제출 전 `swift test`와 `./Scripts/bundle.sh`가 모두 통과하는지 확인해 주세요.
5. 사용자에게 보이는 동작이 바뀌면 `README.md`, `README.en.md`, `CHANGELOG.md`를 함께 갱신해 주세요.

## 라이선스

기여하신 코드는 이 저장소의 라이선스([GPL-3.0](LICENSE))에 따라 배포됩니다.
