# File Detective

확장자와 실제 내용이 다른 파일을 찾아내는 macOS 앱입니다. 파일이나 폴더를 앱 창 또는 메뉴 막대의 여우 아이콘에 놓으면, 각 파일의 표기 확장자와 바이트로 판별한 실제 포맷을 비교해 세 가지로 판정합니다.

| 판정 | 표시 | 뜻 |
|---|---|---|
| 불일치 | 빨강 ✕ | 표기 확장자와 실제 포맷이 다름 (예: `.png`인데 실제 GIF) |
| 일치 | 초록 ✓ | 표기 확장자와 실제 포맷이 같음 |
| 판단 불가 | 회색 ? | 보증 대상이 아닌 확장자, 확장자 없음, 파생 포맷(epub, docm 등), 암호화 문서, 읽기 실패 |

- 판별은 파일 내용으로만 합니다. 확장자나 파일명으로 추측하지 않습니다.
- 보증 포맷 34종: 이미지(PNG, JPEG, GIF, WebP, BMP, TIFF, ICO, HEIC, AVIF), 문서(PDF, DOCX, XLSX, PPTX, HWPX, DOC, XLS, PPT, HWP), 영상·음성(MP4, MOV, M4A, WebM, MKV, AVI, WAV, MP3, OGG, FLAC, AAC), 압축(ZIP, 7Z, RAR, GZ, TAR).
- 결과마다 근거를 보여 줍니다. 앞부분 16바이트(시그니처 강조), ZIP 엔트리, CFB 스트림, ISO BMFF brand, EBML DocType 같은 것들입니다.
- 폴더는 하위 폴더까지 검사합니다. 숨김 파일, 심볼릭 링크, 앱 번들 같은 패키지 내부는 건너뜁니다. 한 번에 최대 10,000개까지 검사합니다.
- 검사 이력은 최근 500회까지 `~/Library/Application Support/FileDetective/History`에 남습니다. 파일 이름, 경로, 판정, 근거(앞 16바이트까지)만 저장하고 파일 내용은 저장하지 않습니다. ZIP 엔트리와 CFB 스트림은 형식을 가르는 표준 이름(`[Content_Types].xml`, `mimetype`, `word/` 같은 최상위 폴더, `WordDocument` 같은 스트림)만 남기고 나머지 내부 파일명은 버립니다. 검사 중에 새 파일을 놓으면 진행 중이던 검사는 중단되고, 중단된 검사는 이력에 남지 않습니다.
- 네트워크를 쓰지 않습니다.

## 구성

| 경로 | 내용 |
|---|---|
| `App/` | SwiftUI 앱. 메뉴 막대 아이콘과 드롭은 AppKit(`NSStatusItem`, `NSPopover`)으로 처리 |
| `Packages/DetectiveKit/` | UI 없는 Swift 패키지. `DetectiveCore`(판별 엔진), `ScanKit`(폴더 순회, 동시 검사, 정렬, 이력), `fdetect`(CLI) |
| `Design/icon/` | 아이콘 원본 SVG와 렌더 스크립트 |
| `scripts/make-fixtures.sh` | 테스트 샘플 생성기 |
| `project.yml` | XcodeGen 프로젝트 정의 (`.xcodeproj`는 저장소에 넣지 않음) |

## 빌드

필요: macOS 14 이상, Xcode 16 이상(Swift 6), Homebrew.

```sh
brew install xcodegen
xcodegen generate
xcodebuild -scheme FileDetective -configuration Release -derivedDataPath build build
codesign --force --deep -s - build/Build/Products/Release/FileDetective.app
codesign -dv build/Build/Products/Release/FileDetective.app   # Signature=adhoc 확인
```

결과물은 `build/Build/Products/Release/FileDetective.app`입니다. Applications 폴더로 옮겨 써도 됩니다.

엔진 테스트:

```sh
cd Packages/DetectiveKit
swift test
```

## 서명되지 않은 앱 실행

Developer ID 서명이 없는(ad-hoc 서명) 앱이라 처음 실행할 때 Gatekeeper가 막을 수 있습니다. macOS 15부터는 우클릭 › 열기로 우회되지 않습니다. 다음 중 하나를 쓰세요.

1. 앱을 한 번 실행해 경고를 띄운 뒤 **시스템 설정 › 개인정보 보호 및 보안**으로 가서 아래쪽의 **"그래도 열기"** 를 누릅니다.
2. 또는 터미널에서 격리 속성을 지웁니다.

   ```sh
   xattr -dr com.apple.quarantine /path/to/FileDetective.app
   ```

직접 빌드한 앱에는 격리 속성이 붙지 않으므로 보통 바로 열립니다. 다른 컴퓨터에서 내려받은 앱에만 해당합니다.

## 사용법

- **창에 놓기**: 메인 창에 파일이나 폴더를 놓거나 **파일 선택…**(⌘O)으로 고릅니다. 결과는 불일치가 맨 위에 오도록 정렬됩니다. 위쪽 칩(전체 / 불일치 / 일치 / 판단 불가)으로 거를 수 있고, 행을 고르면 오른쪽에 표기·실제 포맷, 판정 사유, 근거 바이트가 나옵니다. ↑↓로 이동하고 Return으로 Finder에서 보기를 엽니다.
- **메뉴 막대에 놓기**: 메뉴 막대의 여우 아이콘에 놓으면 바로 검사합니다. 불일치가 있으면 아이콘에 빨간 점이 붙고, 아이콘을 눌러 팝오버를 열면 점이 사라집니다.
- **Dock 아이콘에 놓기**: Dock의 앱 아이콘에 놓아도 검사합니다. `open -a FileDetective <경로…>`도 같습니다.
- **이력**: 검사 이력(⌘Y)에서 날짜별 회차를 보고, 회차를 열어 당시 결과를 다시 볼 수 있습니다. 파일명으로 찾을 수 있고, **전체 삭제**로 모두 지울 수 있습니다.
- 창을 닫아도 앱은 메뉴 막대에 남습니다. Dock 아이콘을 누르면 창이 다시 열립니다. 완전히 끝내려면 ⌘Q를 누릅니다.

## fdetect (CLI)

앱과 같은 엔진을 쓰는 명령줄 도구입니다.

```sh
cd Packages/DetectiveKit
swift run fdetect <파일 또는 폴더…> [--json] [--relative-to DIR] [--no-time]
```

| 옵션 | 뜻 |
|---|---|
| `--json` | JSON으로 출력 |
| `--relative-to DIR` | 경로를 `DIR` 기준 상대 경로로 출력 |
| `--no-time` | 소요 시간을 빼서 출력을 결정적으로 만듦 (기대 결과 비교용) |

폴더는 하위까지 순회하고, 출력은 경로순으로 정렬됩니다. 기대 결과와 비교하는 예:

```sh
swift run fdetect Tests/Fixtures/real --json --relative-to Tests/Fixtures/real --no-time | diff - Tests/Fixtures/expected.json
```

## 테스트 샘플 (Fixtures)

`Packages/DetectiveKit/Tests/Fixtures/`에 실제 인코더로 만든 샘플이 있습니다. 자세한 규칙은 `Packages/DetectiveKit/Tests/Fixtures/real/README.md`에 있습니다.

```sh
scripts/make-fixtures.sh   # 저장소 루트에서 실행. sips, textutil, ffmpeg, cwebp, 7zz, LibreOffice 필요
```

**수집 필요**: 아래 샘플은 도구로 만들 수 없어 직접 구해 넣어야 합니다. 합성 파일로 대신하지 않습니다. 넣기 전까지 해당 포맷의 실제 샘플 검증(AC-E1)은 **미충족**입니다.

| 포맷 | 넣을 위치 | 구하는 방법 |
|---|---|---|
| HWP | `Tests/Fixtures/real/HWP/` | 한컴오피스로 저장한 문서 1개 |
| HWPX | `Tests/Fixtures/real/HWPX/` | 한컴오피스로 저장한 문서 1개 |
| RAR | `Tests/Fixtures/real/RAR/` | 공개 샘플 1개 |
| 암호화 DOCX | `Tests/Fixtures/nearmiss/collected/` | 암호를 건 Word 문서 1개 |

개인정보가 없는 파일만 쓰고, 출처를 `Tests/Fixtures/real/README.md`에 적어 주세요. 다음 `make-fixtures.sh` 실행 때 `manifest.json`에 자동으로 등록됩니다.

## 수동 체크리스트

자동 테스트로 확인할 수 없는 항목입니다. 결과(통과/실패, 스크린샷)는 `.omc/logs/manual-check.md`에 적습니다.

| # | 절차 | 기대 결과 |
|---|---|---|
| M1 | Finder에서 `FileDetective.app` 실행 (첫 실행은 "그래도 열기") | 메인 창 + 메뉴 막대 아이콘 표시, 크래시 없음 |
| M2 | `Fixtures/real` 중 6개 파일을 창에 드롭 | 6행, 1초 이내 표시 |
| M3 | 하위 폴더가 있는 폴더 드롭 | 하위 파일까지 모두 표시, 숨김 파일 제외 |
| M4 | Dock, Finder 앱 폴더, ⌘Tab 확인 | 세 곳 모두 여우 탐정 아이콘 |
| M5 | 메인 창 닫기 | 앱 계속 실행, 메뉴 막대 아이콘 유지 |
| M6 | `.png`로 이름 바꾼 GIF를 메뉴 막대 아이콘에 드롭 | 검사 실행, 아이콘에 빨간 점 |
| M7 | 메뉴 막대 아이콘 클릭 | 팝오버: 요약 칩, 결과 목록(불일치 상단), 메인 창/이력 버튼. 빨간 점 해제 |
| M8 | 메인 창에서 불일치 행 선택 | 빨강 + ✕, 상세에 표기 PNG / 실제 GIF / 47 49 46 38 하이라이트 / 경로 |
| M9 | 앱 종료(⌘Q) 후 재실행 → 이력 열기 | 직전 회차 존재 |
| M10 | 회차 클릭 → 결과 재표시, 전체 삭제 → 확인 | 결과 동일 표시, 삭제 후 0건 |
| M11 | 메뉴 막대 아이콘 18pt 실물 확인 | 여우·모자 식별 가능 (불가 시 돋보기 제거 결정) |
| M12 | `~/Documents` 안의 하위 폴더 있는 폴더를 창과 메뉴 막대 아이콘에 각각 드롭 | 권한 프롬프트 없음, 하위 파일까지 전부 검사 |

M11에서 돋보기가 잘 보이지 않으면 돋보기 없는 아이콘으로 다시 만듭니다.

```sh
MENUBAR_VARIANT=nomag Design/icon/render-icons.sh
```

## 플랫폼 메모

- App Sandbox를 쓰지 않습니다. 놓은 폴더를 재귀로 읽고 `/usr/bin/file`을 2차 의견으로 실행해야 하기 때문입니다. 그래서 App Store로 배포할 수 없습니다.
- iCloud에서 아직 내려받지 않은 파일은 강제로 받지 않고 "판단 불가"로 둡니다.
- 지금은 ad-hoc 서명만 합니다. 팀에 배포하려면 Developer ID 서명과 공증이 필요합니다.
