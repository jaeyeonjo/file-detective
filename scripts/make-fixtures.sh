#!/usr/bin/env bash
# make-fixtures.sh — file-detective 테스트 코퍼스 생성기
#
# 실제 인코더(sips, cwebp, ffmpeg, textutil, cupsfilter, zip, tar, gzip, 7zz,
# LibreOffice)로 합성 콘텐츠(테스트 패턴, 사인파, lorem 텍스트)만 사용해
# Packages/DetectiveKit/Tests/Fixtures/ 아래에 샘플을 만든다.
#
# 산출물
#   real/<FORMAT>/...        보증 포맷 실제 샘플 (정식 별칭 확장자)
#   nearmiss/<case>/...      근접 오탐 코퍼스 (계열 확장자, ID3+AAC, TS 등)
#   nearmiss/text/...        텍스트 분류 코퍼스 (AC-E4)
#   manifest.json            경로 → 기대 실제 포맷 + 표기 확장자 기준 기대 verdict
#
# 사용자 수집 파일은 지우지 않는다:
#   real/HWP/, real/HWPX/, real/RAR/, nearmiss/collected/
# 이 위치의 파일은 manifest.json에 자동으로 포함된다.
#
# 멱등: 매 실행마다 생성 대상 디렉터리를 비우고 다시 만든다. 두 번 실행해도 결과 집합은 같다.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FIX="$ROOT/Packages/DetectiveKit/Tests/Fixtures"
SOFFICE="${SOFFICE:-/Applications/LibreOffice.app/Contents/MacOS/soffice}"
export COPYFILE_DISABLE=1
export TZ=UTC
STAMP=202001010000 # 아카이브 입력 파일의 고정 mtime (재현성)

for tool in sips cwebp ffmpeg textutil cupsfilter zip tar gzip 7zz xxd; do
  command -v "$tool" >/dev/null || { echo "missing tool: $tool" >&2; exit 1; }
done
[[ -x "$SOFFICE" ]] || { echo "missing LibreOffice: $SOFFICE" >&2; exit 1; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/fd-fixtures.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# ---------------------------------------------------------------------------
# 정리: 생성 대상만 비운다 (수집 디렉터리 보존)
mkdir -p "$FIX/real" "$FIX/nearmiss"
for d in "$FIX"/real/*/; do
  [[ -d "$d" ]] || continue
  case "$(basename "$d")" in HWP|HWPX|RAR) ;; *) rm -rf "$d" ;; esac
done
for d in "$FIX"/nearmiss/*/; do
  [[ -d "$d" ]] || continue
  case "$(basename "$d")" in collected) ;; *) rm -rf "$d" ;; esac
done
rm -f "$FIX/manifest.json"

# ---------------------------------------------------------------------------
# manifest 기록
MANIFEST_ROWS="$WORK/manifest.rows"
: > "$MANIFEST_ROWS"
# put <src> <dest-rel> <format> <verdict> <note>
put() {
  local src="$1" rel="$2" fmt="$3" verdict="$4" note="$5"
  mkdir -p "$(dirname "$FIX/$rel")"
  cp "$src" "$FIX/$rel"
  printf '%s\t%s\t%s\t%s\n' "$rel" "$fmt" "$verdict" "$note" >> "$MANIFEST_ROWS"
}

FF=(ffmpeg -nostdin -hide_banner -loglevel error -y -threads 1)
BX=(-fflags +bitexact -flags:v +bitexact -flags:a +bitexact -map_metadata -1)

cd "$WORK"

# ---------------------------------------------------------------------------
# 공통 원재료 (합성)
"${FF[@]}" -f lavfi -i testsrc2=size=64x64:rate=1 -frames:v 1 base.png
"${FF[@]}" -f lavfi -i sine=frequency=440:sample_rate=22050:duration=1 -ac 1 tone.wav

cat > lorem.txt <<'EOF'
Lorem ipsum dolor sit amet, consectetur adipiscing elit.
Sed do eiusmod tempor incididunt ut labore et dolore magna aliqua.
Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris.
file-detective synthetic fixture. No personal data.
EOF
cat > lorem.html <<'EOF'
<html><head><meta charset="utf-8"><title>Fixture</title></head>
<body><h1>Fixture Document</h1>
<p>Lorem ipsum dolor sit amet, consectetur adipiscing elit.</p>
<p>Sed do eiusmod tempor incididunt ut labore et dolore magna aliqua.</p>
<p>file-detective synthetic fixture. No personal data.</p></body></html>
EOF
cat > data.csv <<'EOF'
id,item,qty,price
1,alpha,3,1.50
2,beta,5,2.25
3,gamma,7,0.75
EOF
cat > slides.fodp <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<office:document xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
 xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0"
 xmlns:presentation="urn:oasis:names:tc:opendocument:xmlns:presentation:1.0"
 xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
 xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0"
 office:version="1.3" office:mimetype="application/vnd.oasis.opendocument.presentation">
 <office:body><office:presentation>
  <draw:page draw:name="Slide1">
   <draw:frame svg:x="2cm" svg:y="2cm" svg:width="20cm" svg:height="3cm">
    <draw:text-box><text:p>Fixture Slide</text:p></draw:text-box>
   </draw:frame>
   <draw:frame svg:x="2cm" svg:y="6cm" svg:width="20cm" svg:height="6cm">
    <draw:text-box><text:p>Lorem ipsum dolor sit amet. Synthetic content only.</text:p></draw:text-box>
   </draw:frame>
  </draw:page>
 </office:presentation></office:body>
</office:document>
EOF
touch -t "$STAMP" lorem.txt lorem.html data.csv

# ---------------------------------------------------------------------------
# 이미지 (sips, cwebp)
sips_to() { sips -s format "$1" "$2" --out "$3" >/dev/null; }
sips_to png  base.png img.png;   put img.png  real/PNG/sample.png   PNG  match "sips -s format png"
sips_to jpeg base.png img.jpg;   put img.jpg  real/JPEG/sample.jpg  JPEG match "sips -s format jpeg"
                                 put img.jpg  real/JPEG/sample.jpeg JPEG match "alias copy of sample.jpg"
sips_to gif  base.png img.gif;   put img.gif  real/GIF/sample.gif   GIF  match "sips -s format gif"
sips_to tiff base.png img.tiff;  put img.tiff real/TIFF/sample.tiff TIFF match "sips -s format tiff"
                                 put img.tiff real/TIFF/sample.tif  TIFF match "alias copy of sample.tiff"
sips_to bmp  base.png img.bmp;   put img.bmp  real/BMP/sample.bmp   BMP  match "sips -s format bmp"
sips_to ico  base.png img.ico;   put img.ico  real/ICO/sample.ico   ICO  match "sips -s format ico (64x64)"
sips_to heic base.png img.heic;  put img.heic real/HEIC/sample.heic HEIC match "sips -s format heic (ftyp major heic)"
sips_to avif base.png img.avif;  put img.avif real/AVIF/sample.avif AVIF match "sips -s format avif (ftyp major avif)"
cwebp -quiet -q 80 base.png -o img.webp
put img.webp real/WEBP/sample.webp WEBP match "cwebp -q 80"
cwebp -quiet -lossless base.png -o img-ll.webp
put img-ll.webp real/WEBP/lossless.webp WEBP match "cwebp -lossless (VP8L)"
# 계열: HEIF 이미지 시퀀스 (ftyp major msf1, compat heic)
sips_to heics base.png img.heics; put img.heics nearmiss/family-heics/sample.heics HEIC unknown "sips -s format heics; family ext"

# ---------------------------------------------------------------------------
# PDF
cupsfilter -m application/pdf lorem.txt > doc.pdf 2>/dev/null
put doc.pdf real/PDF/cupsfilter.pdf PDF match "cupsfilter -m application/pdf lorem.txt"

# ---------------------------------------------------------------------------
# 오디오 (ffmpeg)
"${FF[@]}" -i tone.wav "${BX[@]}" -c:a pcm_s16le a.wav
put a.wav real/WAV/sample.wav WAV match "ffmpeg pcm_s16le"
"${FF[@]}" -i tone.wav "${BX[@]}" -c:a flac a.flac
put a.flac real/FLAC/sample.flac FLAC match "ffmpeg flac"
"${FF[@]}" -i tone.wav "${BX[@]}" -c:a vorbis -strict -2 -ac 2 a.ogg
put a.ogg real/OGG/sample.ogg OGG match "ffmpeg vorbis in ogg"
put a.ogg real/OGG/sample.oga OGG match "alias copy of sample.ogg"
"${FF[@]}" -i tone.wav "${BX[@]}" -c:a aac -b:a 64k -f adts a.aac
put a.aac real/AAC/sample.aac AAC match "ffmpeg aac -f adts (no ID3)"
"${FF[@]}" -i tone.wav "${BX[@]}" -c:a aac -b:a 64k -f ipod a.m4a
put a.m4a real/M4A/sample.m4a M4A match "ffmpeg aac -f ipod (ftyp M4A)"
"${FF[@]}" -i tone.wav "${BX[@]}" -c:a libmp3lame -b:a 64k -id3v2_version 3 -write_id3v1 1 \
  -metadata title="Synthetic Tone" -metadata artist="file-detective fixtures" a-id3.mp3
put a-id3.mp3 real/MP3/id3v2.mp3 MP3 match "ffmpeg libmp3lame, ID3v2.3 + ID3v1"
"${FF[@]}" -i tone.wav "${BX[@]}" -c:a libmp3lame -b:a 64k -id3v2_version 0 -write_id3v1 0 -write_xing 0 a-raw.mp3
put a-raw.mp3 real/MP3/no-id3.mp3 MP3 match "ffmpeg libmp3lame, no ID3, no Xing (bare frame sync)"

# ---------------------------------------------------------------------------
# 영상 (ffmpeg) — 64x64, 1초, 10fps
VSRC=(-f lavfi -i testsrc2=size=64x64:rate=10:duration=1 -f lavfi -i sine=frequency=440:sample_rate=22050:duration=1)
"${FF[@]}" "${VSRC[@]}" "${BX[@]}" -c:v libx264 -preset veryfast -pix_fmt yuv420p -c:a aac -b:a 48k -shortest -f mp4 v.mp4
put v.mp4 real/MP4/sample.mp4 MP4 match "ffmpeg libx264+aac -f mp4"
put v.mp4 real/MP4/sample.m4v MP4 match "alias copy of sample.mp4"
"${FF[@]}" "${VSRC[@]}" "${BX[@]}" -c:v libx264 -preset veryfast -pix_fmt yuv420p -c:a aac -b:a 48k -shortest -f mov v.mov
put v.mov real/MOV/sample.mov MOV match "ffmpeg libx264+aac -f mov (ftyp qt)"
put v.mov real/MOV/sample.qt  MOV match "alias copy of sample.mov"
"${FF[@]}" "${VSRC[@]}" "${BX[@]}" -c:v libvpx -b:v 100k -c:a libopus -b:a 32k -shortest -f webm v.webm
put v.webm real/WEBM/sample.webm WEBM match "ffmpeg libvpx+libopus -f webm"
"${FF[@]}" "${VSRC[@]}" "${BX[@]}" -c:v libx264 -preset veryfast -pix_fmt yuv420p -c:a flac -shortest -f matroska v.mkv
put v.mkv real/MKV/sample.mkv MKV match "ffmpeg libx264+flac -f matroska"
"${FF[@]}" "${VSRC[@]}" "${BX[@]}" -c:v mpeg4 -q:v 5 -c:a pcm_s16le -shortest -f avi v.avi
put v.avi real/AVI/sample.avi AVI match "ffmpeg mpeg4+pcm -f avi"

# ---------------------------------------------------------------------------
# 문서 (textutil, LibreOffice)
textutil -convert docx -output d.docx lorem.html >/dev/null
put d.docx real/DOCX/textutil.docx DOCX match "textutil -convert docx"
textutil -convert doc -output d.doc lorem.html >/dev/null
put d.doc real/DOC/textutil.doc DOC match "textutil -convert doc (Word 97 CFB)"

LOPROFILE="file://$WORK/lo-profile"
lo() { # lo <filter-spec> <input>  → 결과는 $WORK/lo-out/
  "$SOFFICE" -env:UserInstallation="$LOPROFILE" --headless --norestore \
    --convert-to "$1" --outdir "$WORK/lo-out" "$2" >/dev/null 2>&1
}
mkdir -p lo-out
lo 'xlsx:Calc MS Excel 2007 XML' data.csv
lo 'xls:MS Excel 97'              data.csv
lo 'ods'                          data.csv
lo 'pptx:Impress MS PowerPoint 2007 XML' slides.fodp
lo 'ppt:MS PowerPoint 97'                slides.fodp
lo 'odp'                                 slides.fodp
lo 'pdf:impress_pdf_Export'              slides.fodp
cp d.docx lo-in.docx
lo 'docm:MS Word 2007 XML VBA' lo-in.docx
lo 'xlsm:Calc MS Excel 2007 VBA XML' data.csv
lo 'pptm:Impress MS PowerPoint 2007 XML VBA' slides.fodp
mkdir -p lo-doc && cp lorem.html lo-doc/soffice.html
"$SOFFICE" -env:UserInstallation="$LOPROFILE" --headless --norestore \
  --convert-to 'docx:MS Word 2007 XML' --outdir "$WORK/lo-doc" lo-doc/soffice.html >/dev/null 2>&1
"$SOFFICE" -env:UserInstallation="$LOPROFILE" --headless --norestore \
  --convert-to 'doc:MS Word 97' --outdir "$WORK/lo-doc" lo-doc/soffice.html >/dev/null 2>&1

need() { [[ -s "$1" ]] || { echo "LibreOffice did not produce $1" >&2; exit 1; }; }
need lo-out/data.xlsx;   put lo-out/data.xlsx   real/XLSX/soffice.xlsx XLSX match "soffice --convert-to xlsx (csv)"
need lo-out/data.xls;    put lo-out/data.xls    real/XLS/soffice.xls   XLS  match "soffice --convert-to xls (csv)"
need lo-out/slides.pptx; put lo-out/slides.pptx real/PPTX/soffice.pptx PPTX match "soffice --convert-to pptx (fodp)"
need lo-out/slides.ppt;  put lo-out/slides.ppt  real/PPT/soffice.ppt   PPT  match "soffice --convert-to ppt (fodp)"
need lo-out/slides.pdf;  put lo-out/slides.pdf  real/PDF/soffice.pdf   PDF  match "soffice --convert-to pdf (fodp)"
need lo-doc/soffice.docx; put lo-doc/soffice.docx real/DOCX/soffice.docx DOCX match "soffice --convert-to docx (html)"
need lo-doc/soffice.doc;  put lo-doc/soffice.doc  real/DOC/soffice.doc   DOC  match "soffice --convert-to doc (html)"
need lo-out/data.ods;    put lo-out/data.ods    nearmiss/odf/sample.ods  ZIP unknown "soffice ods; ZIP family ext"
need lo-out/slides.odp;  put lo-out/slides.odp  nearmiss/odf/sample.odp  ZIP unknown "soffice odp; ZIP family ext"
need lo-out/lo-in.docm;  put lo-out/lo-in.docm  nearmiss/office-family/sample.docm DOCX unknown "soffice docm; DOCX family ext"
need lo-out/data.xlsm;   put lo-out/data.xlsm   nearmiss/office-family/sample.xlsm XLSX unknown "soffice xlsm; XLSX family ext"
need lo-out/slides.pptm; put lo-out/slides.pptm nearmiss/office-family/sample.pptm PPTX unknown "soffice pptm; PPTX family ext"
textutil -convert odt -output d.odt lorem.html >/dev/null
put d.odt nearmiss/odf/sample.odt ZIP unknown "textutil -convert odt; ZIP family ext"

# ---------------------------------------------------------------------------
# 압축
zip -X -q z.zip lorem.txt data.csv
put z.zip real/ZIP/sample.zip ZIP match "zip -X lorem.txt data.csv"
tar --format ustar --no-mac-metadata --uid 0 --gid 0 --uname root --gname wheel -cf t.tar lorem.txt data.csv
put t.tar real/TAR/sample.tar TAR match "bsdtar --format ustar"
gzip -n -9 -c lorem.txt > g.gz
put g.gz real/GZ/sample.gz GZ match "gzip -n -9"
gzip -n -9 -c t.tar > t.tgz
put t.tgz real/GZ/sample.tgz GZ match "gzip -n -9 of sample.tar"
7zz a -t7z -bso0 -bsp0 s.7z lorem.txt data.csv
put s.7z real/7Z/sample.7z 7Z match "7zz a -t7z"

# EPUB: mimetype(무압축)이 첫 엔트리
mkdir -p epub/META-INF epub/OEBPS
printf 'application/epub+zip' > epub/mimetype
cat > epub/META-INF/container.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>
EOF
cat > epub/OEBPS/content.opf <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="uid">urn:uuid:00000000-0000-4000-8000-000000000000</dc:identifier>
    <dc:title>Fixture</dc:title><dc:language>en</dc:language>
    <meta property="dcterms:modified">2020-01-01T00:00:00Z</meta>
  </metadata>
  <manifest><item id="c1" href="c1.xhtml" media-type="application/xhtml+xml" properties="nav"/></manifest>
  <spine><itemref idref="c1"/></spine>
</package>
EOF
cat > epub/OEBPS/c1.xhtml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Fixture</title></head>
<body><nav epub:type="toc"><ol><li><a href="c1.xhtml">Fixture</a></li></ol></nav><p>Lorem ipsum dolor sit amet.</p></body></html>
EOF
find epub -exec touch -t "$STAMP" {} +
(cd epub && zip -X -q -0 ../e.epub mimetype && zip -X -q -r ../e.epub META-INF OEBPS)
put e.epub nearmiss/epub/sample.epub ZIP unknown "zip: stored mimetype first + META-INF/container.xml"

# JAR 유사
mkdir -p jar/META-INF jar/com/example
printf 'Manifest-Version: 1.0\r\nCreated-By: file-detective fixtures\r\n\r\n' > jar/META-INF/MANIFEST.MF
printf '\xca\xfe\xba\xbe\x00\x00\x00\x34' > jar/com/example/Fixture.class
find jar -exec touch -t "$STAMP" {} +
(cd jar && zip -X -q -r ../j.jar META-INF com)
put j.jar nearmiss/jar/sample.jar ZIP unknown "zip with META-INF/MANIFEST.MF (jar-like)"

# svgz (GZ 계열)
cat > logo.svg <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
  <rect width="64" height="64" fill="#f4a261"/>
  <circle cx="32" cy="32" r="20" fill="#264653"/>
</svg>
EOF
gzip -n -9 -c logo.svg > logo.svgz
put logo.svgz nearmiss/gz-family/sample.svgz GZ unknown "gzip -n of svg; GZ family ext"

# ---------------------------------------------------------------------------
# 근접 오탐: 오디오/영상
# ID3v2.3 태그(TIT2 "Synthetic tone") + ADTS AAC
{ printf 'ID3\x03\x00\x00\x00\x00\x00\x19'; printf 'TIT2\x00\x00\x00\x0f\x00\x00\x00Synthetic tone'; cat a.aac; } > id3.aac
put id3.aac nearmiss/id3-aac/sample.aac AAC match "ID3v2.3 header prepended to ffmpeg ADTS (as written by some taggers)"

# 오디오 전용 MP4
put a.m4a nearmiss/audio-only-mp4/m4a-renamed.mp4 M4A match "sample.m4a renamed .mp4 (V6a)"
"${FF[@]}" -i tone.wav "${BX[@]}" -c:a aac -b:a 64k -f mp4 ao.mp4
put ao.mp4 nearmiss/audio-only-mp4/ffmpeg-audio.mp4 M4A match "ffmpeg aac -f mp4 (ftyp isom, soun only) (V6a)"
"${FF[@]}" -i tone.wav "${BX[@]}" -c:a aac -b:a 64k -f ipod ab.m4b
put ab.m4b nearmiss/family-m4b/sample.m4b M4A unknown "ffmpeg -f ipod named .m4b; M4A family ext"

# MPEG-TS
"${FF[@]}" "${VSRC[@]}" "${BX[@]}" -c:v libx264 -preset veryfast -pix_fmt yuv420p -c:a aac -b:a 48k -shortest -f mpegts v.ts
put v.ts nearmiss/mpeg-ts/sample.ts mpeg-ts unknown "ffmpeg libx264+aac -f mpegts"

# Matroska 오디오, Ogg Opus (계열)
"${FF[@]}" -i tone.wav "${BX[@]}" -c:a flac -f matroska a.mka
put a.mka nearmiss/family-mka/sample.mka MKV unknown "ffmpeg flac -f matroska named .mka; MKV family ext"
"${FF[@]}" -i tone.wav "${BX[@]}" -c:a libopus -b:a 32k -f ogg a.opus
put a.opus nearmiss/family-opus/sample.opus OGG unknown "ffmpeg libopus -f ogg named .opus; OGG family ext"

# 큰 앨범아트(~5 MB PNG) MP3
"${FF[@]}" -f lavfi -i "color=c=gray:s=1300x1300,noise=alls=100:allf=u" -frames:v 1 art.png
"${FF[@]}" -i a-id3.mp3 -i art.png -map 0:a -map 1:v -c copy "${BX[@]}" -id3v2_version 3 \
  -metadata:s:v title="Album cover" -metadata:s:v comment="Cover (front)" -disposition:v attached_pic big-art.mp3
put big-art.mp3 nearmiss/mp3-big-art/sample.mp3 MP3 match "ffmpeg: ID3v2.3 APIC ~5 MB noise PNG + mp3 frames"

# ---------------------------------------------------------------------------
# 텍스트 코퍼스 (AC-E4) — nearmiss/text/
TXT="$WORK/text"; mkdir -p "$TXT"
cp lorem.txt "$TXT/sample.txt"
cat > "$TXT/sample.csv" <<'EOF'
date,region,units,revenue
2020-01-01,north,12,340.50
2020-01-02,south,7,198.00
2020-01-03,east,19,512.75
EOF
cat > "$TXT/sample.json" <<'EOF'
{
  "name": "fixture",
  "version": "1.0.0",
  "items": [
    {"id": 1, "label": "alpha", "enabled": true},
    {"id": 2, "label": "beta", "enabled": false}
  ]
}
EOF
cat > "$TXT/sample.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<catalog>
  <book id="b1"><title>Fixture One</title><price>9.99</price></book>
  <book id="b2"><title>Fixture Two</title><price>14.50</price></book>
</catalog>
EOF
cat > "$TXT/sample.md" <<'EOF'
# Fixture

Synthetic markdown for **file-detective** tests.

- item one
- item two

```sh
echo "hello"
```
EOF
cp logo.svg "$TXT/sample.svg"
printf '한글 텍스트 샘플입니다. UTF-8 multibyte text fixture.\n' > "$TXT/utf8-korean.txt"
printf 'UTF-16 fixture text with BOM.\n' | iconv -f UTF-8 -t UTF-16 > "$TXT/utf16-bom.txt"
printf 'BMW parts list\nBM-100 bracket\nBM-200 hinge\n' > "$TXT/starts-with-bm.txt"
for f in sample.txt sample.csv sample.json sample.xml sample.md sample.svg utf8-korean.txt utf16-bom.txt; do
  put "$TXT/$f" "nearmiss/text/$f" text match "synthetic text (VT)"
done
put "$TXT/starts-with-bm.txt" nearmiss/text/starts-with-bm.txt text match "text starting with 'BM' (BMP weak-magic near-miss)"
put "$TXT/sample.txt" nearmiss/text/text-as.png text mismatch "plain text named .png (AC-E4 V7)"
put img.png nearmiss/text/png-as.md png mismatch "PNG named .md (VT)"

# ---------------------------------------------------------------------------
# 사용자 수집 파일 → manifest
add_collected() { # <dir-rel> <format> <verdict>
  local f
  [[ -d "$FIX/$1" ]] || return 0
  while IFS= read -r f; do
    printf '%s\t%s\t%s\t%s\n' "${f#"$FIX/"}" "$2" "$3" "user-collected (see real/README.md)" >> "$MANIFEST_ROWS"
  done < <(find "$FIX/$1" -type f ! -name '.*' ! -name 'README*' | LC_ALL=C sort)
}
add_collected real/HWP  HWP  match
add_collected real/HWPX HWPX match
add_collected real/RAR  RAR  match
add_collected nearmiss/collected/encrypted-docx encrypted-ooxml unknown

# ---------------------------------------------------------------------------
# manifest.json
{
  printf '{\n  "version": 1,\n  "root": "Packages/DetectiveKit/Tests/Fixtures",\n  "fixtures": [\n'
  n=0
  while IFS=$'\t' read -r rel fmt verdict note; do
    [[ $n -gt 0 ]] && printf ',\n'
    printf '    {"path": "%s", "format": "%s", "verdict": "%s", "note": "%s"}' "$rel" "$fmt" "$verdict" "$note"
    n=$((n + 1))
  done < "$MANIFEST_ROWS"
  printf '\n  ]\n}\n'
} > "$FIX/manifest.json"

# ---------------------------------------------------------------------------
# 검증 출력: 경로, file(1) MIME, 선두 16바이트
echo "== generated $(wc -l < "$MANIFEST_ROWS" | tr -d ' ') fixtures =="
while IFS=$'\t' read -r rel fmt _ _; do
  printf '%-48s %-16s %-48s %s\n' "$rel" "$fmt" "$(/usr/bin/file -b --mime-type "$FIX/$rel")" \
    "$(xxd -p -l 16 "$FIX/$rel")"
done < "$MANIFEST_ROWS"
echo "total size: $(du -sh "$FIX" | cut -f1)"
