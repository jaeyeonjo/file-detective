<p align="center">
  <img src="Design/icon/fox-detective.svg" width="128" height="128" alt="File Detective icon: a fox detective in a deerstalker hat holding a magnifying glass">
</p>

<h1 align="center">File Detective</h1>

<p align="center">A free, open-source macOS app that finds files whose extension does not match what is actually inside them.</p>

<p align="center"><a href="https://github.com/jaeyeonjo/file-detective/releases/download/v0.1.1/File-Detective-macOS.dmg"><b>Download for macOS</b></a> · macOS 14 or later · Apple Silicon and Intel · MIT license</p>

File Detective checks the bytes of a file, not its name. Drop files or folders on its window or on the fox in the menu bar, and it tells you, for each file, which format the extension claims and which format the content really is. A `.png` that is actually a GIF, a `.docx` that is really an Excel workbook, or a `.mp3` that is a renamed text file all show up in red before you attach them anywhere.

It was built for QA work: when you test a service that accepts uploads, it is easy to attach a file that only looks like the format you meant to test.

## Features

- **Three clear verdicts.**

  | Verdict | Shown as | Meaning |
  | --- | --- | --- |
  | Mismatch | red ✕ | The extension names one format, the content is another (or not a known format at all) |
  | Match | green ✓ | The extension and the content agree |
  | Unknown | gray ? | No extension, an extension outside the supported list, a derived format such as `.epub` or `.docm`, an encrypted document, or a file that could not be read |

- **34 formats verified by content.**
  - Images: PNG, JPEG, GIF, WebP, BMP, TIFF, ICO, HEIC, AVIF
  - Documents: PDF, DOCX, XLSX, PPTX, HWPX, DOC, XLS, PPT, HWP
  - Audio and video: MP4, MOV, M4A, WebM, MKV, AVI, WAV, MP3, OGG, FLAC, AAC
  - Archives: ZIP, 7Z, RAR, GZ, TAR
- **Text files checked too.** `.md`, `.txt`, `.csv`, `.json`, `.xml`, `.html`, `.yaml`, `.log`, `.svg` and other text extensions match when the content is UTF-8, UTF-16 or ASCII text, and show as a mismatch when the content is binary (for example a PNG renamed to `notes.md`). Text formats have no signature, so a `.md` file holding CSV is still a match. Text in a legacy encoding such as EUC-KR is confirmed by the system's `/usr/bin/file` and reported as unknown rather than a mismatch.
- **Looks inside containers.** Office files, HWPX and EPUB are all ZIP files, and DOC, XLS, PPT and HWP all share one older Microsoft container. File Detective reads the ZIP entries, the compound-file streams, the ISO BMFF brands and track handlers, and the Matroska DocType to tell them apart.
- **Shows its evidence.** Every result lists the first 16 bytes with the signature highlighted, plus the container detail it used, and a one-line explanation of why it decided what it did.
- **Avoids false alarms.** Derived formats (`.epub`, `.odt`, `.docm`, `.m4b`, `.dng` and others) are reported as unknown, not mismatch. When the engine is about to report a mismatch, it asks the system's `/usr/bin/file` for a second opinion and backs off if the two disagree.
- **Whole folders at once.** Folders are scanned recursively, up to 10,000 files per drop. Hidden files, symbolic links and the insides of app bundles are skipped.
- **Menu bar access.** The fox in the menu bar accepts drops and shows a red dot when the last scan found a mismatch. Click it for a summary of the latest results.
- **Local history.** The last 500 scans are kept on your Mac, so you can reopen an earlier result or search by file name.
- **Fast and light.** It reads at most 1 MiB of each file. A typical file takes a few milliseconds.
- **Offline.** No network access, no accounts, no tracking.

## Install

1. **[Download File Detective for macOS](https://github.com/jaeyeonjo/file-detective/releases/download/v0.1.1/File-Detective-macOS.dmg)** (DMG for Apple Silicon and Intel, macOS 14 or later). This is an early pre-release; release notes are on the [releases page](https://github.com/jaeyeonjo/file-detective/releases).
2. Open the DMG and drag **File Detective** into **Applications**.
3. Open File Detective from Applications. The first launch needs one extra step, described below.

### Opening the app the first time

The app is not signed with an Apple Developer ID or notarized, so macOS blocks it the first time with a message that it could not verify the app. To open it anyway:

1. Close the message.
2. Open **System Settings → Privacy & Security** and scroll down to the note about File Detective.
3. Click **Open Anyway**, confirm, and enter your password if asked.

macOS remembers the choice; later launches open normally. Alternatively, run this once in Terminal after copying the app:

```sh
xattr -dr com.apple.quarantine "/Applications/File Detective.app"
```

### Building from source

Building takes about a minute:

```sh
brew install xcodegen
git clone https://github.com/jaeyeonjo/file-detective.git
cd file-detective
xcodegen generate
xcodebuild -scheme FileDetective -configuration Release -derivedDataPath build build
codesign --force --deep -s - build/Build/Products/Release/FileDetective.app
```

Then move `build/Build/Products/Release/FileDetective.app` to **Applications** and open it.

Requirements: macOS 14 or later, Xcode with Swift 6, and [Homebrew](https://brew.sh) for XcodeGen. A copy you build yourself opens without the extra first-launch step.

## Using it

- **Main window.** Drop files or folders on the window, or click **파일 선택…** (⌘O). Mismatches are listed first. The chips at the top filter by verdict. Select a row to see the claimed and actual format, the reason, and the evidence bytes. ↑ and ↓ move through the list; Return reveals the file in Finder.
- **Menu bar.** Drop files or folders on the fox icon to scan them without opening the window. If anything is a mismatch, the icon gets a red dot. Click the icon to see the summary; opening it clears the dot.
- **Dock.** Dropping on the Dock icon also starts a scan, as does `open -a FileDetective <paths…>`.
- **History** (⌘Y). Past scans are grouped by date. Open one to see its results again, search by file name, or delete everything with **전체 삭제**.
- Closing the window keeps File Detective in the menu bar. Click the Dock icon to bring the window back, or press ⌘Q to quit.

The interface is in Korean.

### What is stored

History lives in `~/Library/Application Support/FileDetective/History`. Each entry keeps the file name, path, verdict and evidence: the first 16 bytes and the standard container names used to decide the format (`[Content_Types].xml`, `word/`, `WordDocument` and similar). File contents and the names of files inside archives are not stored. If you drop new files while a scan is running, the running scan stops and is not saved.

## FAQ

### Why not just trust the extension or the MIME type the browser reports?

Both are usually derived from the file name. A file renamed from `photo.gif` to `photo.png` keeps its GIF bytes, and most upload forms will still call it `image/png`. File Detective decides from the content.

### Why is my `.epub`, `.odt` or `.docm` file "unknown" instead of a match?

These formats are built on top of ZIP or Office containers and are not on the list of 34 formats File Detective vouches for. Reporting them as unknown is deliberate: it avoids flagging a valid file as a mismatch.

### Why is a WebM file named `.mkv` reported as unknown?

WebM is a subset of Matroska (MKV), so a WebM file is also a valid MKV file. Whether that counts as a mismatch depends on what you are testing, so it is left to you.

### Does it change or upload my files?

No. It only reads them, never writes to them, and makes no network connections.

### Why does it need to run outside the App Sandbox?

It reads whole folders you drop on it, recursively, and runs `/usr/bin/file` for a second opinion. Both need access that the sandbox does not grant. This also means it cannot be distributed through the Mac App Store.

## Command-line tool

`fdetect` uses the same engine as the app:

```sh
cd Packages/DetectiveKit
swift run fdetect <files or folders…> [--json] [--relative-to DIR] [--no-time]
```

| Option | What it does |
| --- | --- |
| `--json` | Print JSON instead of text |
| `--relative-to DIR` | Print paths relative to `DIR` |
| `--no-time` | Leave out timings so the output is stable between runs |

## Building and testing

```sh
cd Packages/DetectiveKit
swift test
```

The tests run against a corpus of real files made with real encoders (`sips`, `ffmpeg`, `cwebp`, LibreOffice, `textutil`, `7zz`). To regenerate it from the repository root:

```sh
scripts/make-fixtures.sh
```

Four formats cannot be produced with free tools on a Mac: HWP, HWPX, RAR and password-protected DOCX. Their real-sample tests are reported as unmet until a real file is added. See `Packages/DetectiveKit/Tests/Fixtures/real/README.md` for where to put them. Please contribute only files that contain no personal data.

Project layout:

| Path | Contents |
| --- | --- |
| `App/` | The macOS app (SwiftUI, with AppKit for the menu bar item, drop target and popover) |
| `Packages/DetectiveKit/` | Swift package without UI: `DetectiveCore` (detection engine), `ScanKit` (folder walking, scanning, history), `fdetect` (CLI) |
| `Design/icon/` | Icon sources (SVG) and the script that renders them into the asset catalog |
| `scripts/make-fixtures.sh` | Test corpus generator |
| `project.yml` | XcodeGen project definition (the `.xcodeproj` is not checked in) |

## Platform status

- **macOS:** developed and used here, on Apple Silicon.
- **Windows and Linux:** not supported.

## License

[MIT](LICENSE)
