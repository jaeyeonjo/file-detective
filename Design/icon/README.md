# 아이콘

승인된 "여우 탐정" 시안(트렌치코트, 디어스토커 모자, 돋보기)을 옮긴 원본입니다. 디자인은 그대로 두고 좌표만 옮겼습니다.

| 파일 | 용도 |
|---|---|
| `fox-detective.svg` | 앱 아이콘 원본. 1024 캔버스, macOS 격자 기준 824×824 본체(여백 100), 모서리 반경 약 189. 시안의 200 캔버스(본체 4..196)를 4.2917배로 옮겼고 본체 밖으로 나가는 코트는 잘라 냈습니다. "채택" 배지는 시안 표시용이라 넣지 않았습니다. |
| `menubar.svg` | 메뉴 막대 템플릿 실루엣(기본안). 여우 머리, 모자, 돋보기. 시안의 22×22 좌표 그대로이고 18pt로 출력합니다. |
| `menubar-alert.svg` | 위 실루엣에 오른쪽 위 알림 점을 더한 것. 점 둘레에 1단위 투명 틈을 둡니다. |
| `menubar-nomag.svg`, `menubar-nomag-alert.svg` | 돋보기를 뺀 대안(M11에서 가독성이 부족하다고 판단할 때). |
| `render-icons.sh` | `rsvg-convert`로 `App/Resources/Assets.xcassets`를 다시 만듭니다. |

시안의 메뉴 막대 아이콘은 모자 테두리, 챙 선, 돋보기 렌즈를 배경색(`#e8e9ec`)으로 칠해 구분했습니다. 템플릿 이미지에서는 배경이 투명해야 하므로 이 부분을 마스크로 뚫었습니다. 모양은 시안과 같습니다.

## 다시 만들기

```sh
brew install librsvg
Design/icon/render-icons.sh                        # 기본: 돋보기 있음
MENUBAR_VARIANT=nomag Design/icon/render-icons.sh  # 돋보기 없는 대안
```

생성물:

- `AppIcon.appiconset`: `icon_{16,32,64,128,256,512,1024}.png`와 macOS용 `Contents.json`(16/32/128/256/512 각 @1x·@2x)
- `MenuBarIcon.imageset`, `MenuBarIconAlert.imageset`: 18×18pt PNG @1x(18px)·@2x(36px). `template-rendering-intent: template`.
  - PDF를 쓰지 않은 이유: 실루엣의 구분선을 SVG 마스크로 뚫었는데, `rsvg-convert -f pdf` 결과(cairo soft mask)를 Quartz가 빈 그림으로 그립니다(`sips`로 확인). PNG는 정확히 나옵니다.

## 알림 점을 빨갛게 그리는 방법 (앱 코드에서 처리)

템플릿 이미지는 시스템이 전체를 한 색(밝은 막대에서는 검정, 어두운 막대에서는 흰색)으로 칠합니다. 그래서 에셋 안에 빨간 점을 넣어도 빨갛게 나오지 않습니다. 템플릿을 끄면 실루엣이 막대 모드를 따라가지 못합니다. 그래서 역할을 나눴습니다.

- `MenuBarIconAlert`는 점까지 포함한 **템플릿** 에셋입니다. 실루엣과 점이 막대 색으로 칠해지고, 점 둘레 틈 덕분에 귀와 붙어 보이지 않습니다. 코드에서 빨간 점을 그리지 못하는 경우에도 알림 표시는 남습니다.
- 앱은 그 위에 **빨간 점을 코드로** 덧그립니다. 색은 `NSColor.systemRed`를 권장합니다(시안 `#dc2626`과 가깝고 막대 모드별로 시스템이 맞춰 줍니다).

점 위치(18×18pt 이미지 기준, 왼쪽 위 원점, y는 아래로 증가):

- 중심 `(15.14, 3.27)` pt, 반지름 `2.70` pt
- 22 단위 원본 좌표 `(18.5, 4)`, r `3.3`에 18/22를 곱한 값

권장 구현(`StatusItemController`). 이미지 하나로 합성하고 `drawingHandler`가 그릴 때마다 막대 모양새를 따르게 합니다.

```swift
func alertImage() -> NSImage {
    let base = NSImage(named: "MenuBarIconAlert")!   // template
    let size = NSSize(width: 18, height: 18)
    let image = NSImage(size: size, flipped: true) { rect in
        // 1) 실루엣을 현재 막대 글자색으로 칠한다
        NSColor.labelColor.set()
        rect.fill()
        base.draw(in: rect, from: .zero, operation: .destinationIn, fraction: 1,
                  respectFlipped: true, hints: nil)   // 빠뜨리면 위아래가 뒤집힘
        // 2) 빨간 점을 덮는다
        NSColor.systemRed.setFill()
        NSBezierPath(ovalIn: NSRect(x: 15.14 - 2.70, y: 3.27 - 2.70, width: 5.40, height: 5.40)).fill()
        return true
    }
    image.isTemplate = false   // 점의 빨강을 유지
    return image
}
// 기본 상태: button.image = NSImage(named: "MenuBarIcon")  (isTemplate = true, 에셋 설정을 따름)
// 불일치 상태: button.image = alertImage()
```

이 코드는 스크래치 빌드로 확인했습니다(실루엣이 막대 글자색, 점이 빨강, 점이 틈 자리에 정확히 겹침). `labelColor`는 그리는 시점의 `NSAppearance`를 따르므로 상태 막대 버튼 안에서는 막대 모드에 맞게 풀립니다. 다만 템플릿이 아닌 이미지라 시스템의 비활성(흐림) 처리는 자동으로 붙지 않습니다.

대안으로는 `button.image`를 템플릿 `MenuBarIconAlert`로 두고 위치가 같은 빨간 `CALayer` 원을 버튼 레이어에 얹는 방법이 있습니다. 어느 쪽이든 점 좌표는 위 값을 씁니다.

## 가독성 메모 (M11 전 사전 판단)

- 18pt@2x(36px): 여우 귀, 모자 돔과 챙 선, 돋보기 렌즈와 손잡이가 모두 구분됩니다.
- 18pt@1x(18px): 모자와 귀는 읽힙니다. 돋보기는 고리 모양으로 남지만 손잡이는 1~2픽셀로 흐려집니다.
- 실제 메뉴 막대 확인(M11)은 앱 빌드 후 해야 합니다. 부족하면 `MENUBAR_VARIANT=nomag`로 다시 만듭니다.
