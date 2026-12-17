# Fixtures

모든 생성 샘플은 `scripts/make-fixtures.sh`가 실제 인코더로 만든다. 콘텐츠는 합성 데이터(ffmpeg `testsrc2` 테스트 패턴, 440 Hz 사인파, lorem 텍스트, 가짜 CSV)뿐이며 개인정보는 없다.

```sh
scripts/make-fixtures.sh   # 저장소 루트에서 실행. 멱등 (생성 디렉터리를 비우고 다시 만든다)
```

필요 도구: `sips`, `textutil`, `cupsfilter`, `zip`, `tar`(bsdtar), `gzip`, `xxd`(macOS 기본) + `ffmpeg`, `cwebp`(webp), `7zz`(sevenzip), LibreOffice(`/Applications/LibreOffice.app`, 경로는 `SOFFICE` 환경변수로 변경 가능).

## 디렉터리 규칙

| 경로 | 내용 |
|---|---|
| `real/<FORMAT>/` | 보증 포맷 실제 샘플. `<FORMAT>`은 계획 §3의 포맷 ID(`PNG`, `JPEG`, `HEIC`, `M4A`, `7Z` …). 확장자는 모두 정식 별칭 → 기대 verdict `match` |
| `nearmiss/<case>/` | 근접 오탐 코퍼스 (계열 확장자, ID3+AAC, 오디오 전용 MP4, MPEG-TS, 큰 앨범아트 MP3 등) |
| `nearmiss/text/` | 텍스트 분류 코퍼스 (AC-E4). 텍스트는 보증 포맷이 아니므로 `real/`에 두지 않는다 |
| `nearmiss/collected/` | 사용자 수집 근접 오탐 파일 (스크립트가 지우지 않음) |
| `manifest.json` | 모든 fixture의 경로 → 기대 실제 포맷 + 표기 확장자 기준 기대 verdict |

`real/HWP/`, `real/HWPX/`, `real/RAR/`, `nearmiss/collected/`는 스크립트가 지우지 않으며, 안의 파일은 다음 실행 때 `manifest.json`에 자동 등록된다.

## 생성 명령 (real/)

| FORMAT | 파일 | 생성 |
|---|---|---|
| PNG | sample.png | `sips -s format png` (원본: ffmpeg `testsrc2` 64x64) |
| JPEG | sample.jpg, sample.jpeg | `sips -s format jpeg` (.jpeg는 동일 바이트 별칭 복사) |
| GIF | sample.gif | `sips -s format gif` |
| TIFF | sample.tiff, sample.tif | `sips -s format tiff` |
| BMP | sample.bmp | `sips -s format bmp` |
| ICO | sample.ico | `sips -s format ico` |
| HEIC | sample.heic | `sips -s format heic` (ftyp major `heic`, compat `mif1`) |
| AVIF | sample.avif | `sips -s format avif` (ftyp major `avif`) |
| WEBP | sample.webp, lossless.webp | `cwebp -q 80` (VP8), `cwebp -lossless` (VP8L). sips는 webp 쓰기 미지원 |
| PDF | cupsfilter.pdf, soffice.pdf | `cupsfilter -m application/pdf`, `soffice --convert-to pdf` |
| DOCX | textutil.docx, soffice.docx | `textutil -convert docx`, `soffice --convert-to docx` (soffice 본은 첫 엔트리가 `[Content_Types].xml`이 아니어서 `file(1)`은 octet-stream으로 본다) |
| DOC | textutil.doc, soffice.doc | `textutil -convert doc`, `soffice --convert-to "doc:MS Word 97"` |
| XLSX | soffice.xlsx | `soffice --convert-to "xlsx:Calc MS Excel 2007 XML"` (CSV 원본) |
| XLS | soffice.xls | `soffice --convert-to "xls:MS Excel 97"` |
| PPTX | soffice.pptx | `soffice --convert-to "pptx:Impress MS PowerPoint 2007 XML"` (flat ODP 원본) |
| PPT | soffice.ppt | `soffice --convert-to "ppt:MS PowerPoint 97"` (약 450 KB, LibreOffice가 마스터를 포함) |
| MP4 | sample.mp4, sample.m4v | `ffmpeg libx264+aac -f mp4` (ftyp `isom`) |
| MOV | sample.mov, sample.qt | `ffmpeg libx264+aac -f mov` (ftyp `qt  `) |
| M4A | sample.m4a | `ffmpeg aac -f ipod` (ftyp `M4A `) |
| WEBM | sample.webm | `ffmpeg libvpx+libopus -f webm` |
| MKV | sample.mkv | `ffmpeg libx264+flac -f matroska` |
| AVI | sample.avi | `ffmpeg mpeg4+pcm_s16le -f avi` |
| WAV | sample.wav | `ffmpeg pcm_s16le` |
| MP3 | id3v2.mp3, no-id3.mp3 | `ffmpeg libmp3lame` ID3v2.3+ID3v1 / ID3·Xing 없음 (첫 바이트가 프레임 싱크) |
| OGG | sample.ogg, sample.oga | `ffmpeg vorbis -f ogg` |
| FLAC | sample.flac | `ffmpeg flac` |
| AAC | sample.aac | `ffmpeg aac -f adts` |
| ZIP | sample.zip | `zip -X` |
| TAR | sample.tar | `bsdtar --format ustar` |
| GZ | sample.gz, sample.tgz | `gzip -n -9` (tgz는 sample.tar 압축) |
| 7Z | sample.7z | `7zz a -t7z` |

## 근접 오탐 (nearmiss/)

| 경로 | 기대 실제 | 기대 verdict | 생성 |
|---|---|---|---|
| epub/sample.epub | ZIP | unknown | zip, 무압축 `mimetype` 첫 엔트리 |
| jar/sample.jar | ZIP | unknown | zip + `META-INF/MANIFEST.MF` |
| odf/sample.odt | ZIP | unknown | `textutil -convert odt` |
| odf/sample.ods, sample.odp | ZIP | unknown | `soffice --convert-to ods/odp` |
| office-family/sample.docm, .xlsm, .pptm | DOCX/XLSX/PPTX | unknown | `soffice` VBA 필터 |
| family-heics/sample.heics | HEIC | unknown | `sips -s format heics` (major `msf1`, compat `mif1 heic`) |
| family-m4b/sample.m4b | M4A | unknown | `ffmpeg -f ipod` |
| family-mka/sample.mka | MKV | unknown | `ffmpeg flac -f matroska` |
| family-opus/sample.opus | OGG | unknown | `ffmpeg libopus -f ogg` |
| gz-family/sample.svgz | GZ | unknown | `gzip -n` of SVG |
| id3-aac/sample.aac | AAC | match | ID3v2.3 TIT2 태그 + ffmpeg ADTS (태거가 붙이는 형태) |
| audio-only-mp4/m4a-renamed.mp4 | M4A | match (V6a) | sample.m4a 이름만 변경 |
| audio-only-mp4/ffmpeg-audio.mp4 | M4A | match (V6a) | `ffmpeg aac -f mp4` (ftyp `isom`, `soun` 트랙만) |
| mpeg-ts/sample.ts | mpeg-ts | unknown | `ffmpeg libx264+aac -f mpegts` |
| mp3-big-art/sample.mp3 | MP3 | match | ID3v2.3 APIC에 약 4.8 MB 노이즈 PNG |
| text/*.txt, .csv, .json, .xml, .md, .svg | text | unknown | 직접 작성한 소형 텍스트 (UTF-8, 한글 UTF-8, UTF-16 BOM 포함) |
| text/starts-with-bm.txt | text | unknown | `BM`으로 시작하는 텍스트 (BMP 약한 매직 근접) |
| text/text-as.png | text | mismatch | 텍스트를 `.png`로 저장 (AC-E4, V7) |

생성 불가 항목: **mif1이 major brand인 HEIC**. sips/ImageIO는 major `heic`로만 쓰며 로컬 인코더(heif-enc 등)가 없다. 수동 바이트 편집은 합성 샘플이 되므로 만들지 않았다. 이 경로는 `ContainerTests`의 단위 테스트로 다루거나, 해당 파일을 수집해 `nearmiss/collected/`에 넣는다. DNG(선택 항목)도 sips 쓰기 미지원이라 생략했다.

## 수집 필요(사용자 작업)

아래 4종은 합성으로 대체하지 않는다. 수집 전까지 해당 포맷의 AC-E1은 **미충족**이다.

| 포맷 | 넣을 경로 | 방법 |
|---|---|---|
| HWP | `real/HWP/<이름>.hwp` | 한컴오피스 한글에서 새 문서에 lorem 문장 1–2줄만 입력하고 "한글 문서(*.hwp)"로 저장 |
| HWPX | `real/HWPX/<이름>.hwpx` | 같은 문서를 "HWPX 문서(*.hwpx)"로 저장 |
| RAR | `real/RAR/<이름>.rar` | 라이선스가 명확한 공개 샘플 1개, 또는 WinRAR/`rar a`로 lorem 텍스트를 압축. 가능하면 RAR5 |
| 암호화 DOCX | `nearmiss/collected/encrypted-docx/<이름>.docx` | Word(또는 LibreOffice "암호로 저장")에서 lorem 문서를 암호 설정해 저장. 기대 실제 `encrypted-ooxml`, verdict unknown |

공통 조건:
- 개인정보(이름, 연락처, 작성자 메타데이터, 회사 문서 내용)가 없는 파일만 넣는다. 저장 전에 문서 속성의 작성자 필드를 비운다.
- 파일은 작게(가능하면 200 KB 이하) 유지한다.
- 넣은 뒤 `scripts/make-fixtures.sh`를 다시 실행하면 `manifest.json`에 등록된다.
- 이 표 아래에 출처(직접 생성/URL, 생성 프로그램 버전)를 기록한다.

### 수집 기록

(아직 없음)
