@testable import DetectiveCore
import XCTest

/// Magic numbers and audio/TS detection on synthetic bytes.
final class SignatureTests: XCTestCase {
    let pad = [UInt8](repeating: 0, count: 64)

    func format(_ bytes: [UInt8]) -> FormatID? { classify(bytes).format }

    func testStrongMagic() {
        XCTAssertEqual(format([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + pad), .png)
        XCTAssertEqual(format(ascii("GIF87a") + pad), .gif)
        XCTAssertEqual(format(ascii("GIF89a") + pad), .gif)
        XCTAssertEqual(format([0xFF, 0xD8, 0xFF, 0xE0] + pad), .jpeg)
        XCTAssertEqual(format(ascii("%PDF-1.7\n") + pad), .pdf)
        XCTAssertEqual(format([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C, 0x00, 0x04] + pad), .sevenZip)
        XCTAssertEqual(format([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00] + pad), .rar)
        XCTAssertEqual(format([0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00] + pad), .rar)
        XCTAssertEqual(format(ascii("OggS") + pad), .ogg)
        XCTAssertEqual(format(ascii("fLaC") + pad), .flac)
        XCTAssertEqual(format([0x49, 0x49, 0x2A, 0x00] + pad), .tiff)
        XCTAssertEqual(format([0x4D, 0x4D, 0x00, 0x2A] + pad), .tiff)
        XCTAssertEqual(format([0x49, 0x49, 0x2B, 0x00] + pad), .tiff)
        XCTAssertEqual(format([0x1F, 0x8B, 0x08, 0x00] + pad), .gz)
    }

    func testPDFHeaderWithinFirstKiB() {
        let junk = [UInt8](repeating: 0x01, count: 600)
        let r = classify(junk + ascii("%PDF-1.4\n") + pad)
        XCTAssertEqual(r.format, .pdf)
        XCTAssertNotEqual(format([UInt8](repeating: 0x01, count: 1100) + ascii("%PDF-1.4\n") + pad), .pdf)
    }

    func testRIFF() {
        XCTAssertEqual(format(ascii("RIFF") + le32(100) + ascii("WAVE") + pad), .wav)
        XCTAssertEqual(format(ascii("RIFF") + le32(100) + ascii("AVI ") + pad), .avi)
        XCTAssertEqual(format(ascii("RIFF") + le32(100) + ascii("WEBP") + pad), .webp)
        XCTAssertEqual(format(ascii("RF64") + le32(100) + ascii("WAVE") + pad), .wav)
        XCTAssertEqual(format(ascii("RIFF") + le32(100) + ascii("CDXA") + pad), .unidentified)
    }

    func testEBML() {
        func ebml(_ docType: String) -> [UInt8] {
            let doc = [0x42, 0x82, 0x80 | UInt8(docType.utf8.count)] + ascii(docType)
            let version: [UInt8] = [0x42, 0x86, 0x81, 0x01]
            let body = version + doc
            return [0x1A, 0x45, 0xDF, 0xA3, 0x80 | UInt8(body.count)] + body + pad
        }
        XCTAssertEqual(format(ebml("webm")), .webm)
        XCTAssertEqual(format(ebml("matroska")), .mkv)
        XCTAssertEqual(format(ebml("other")), .unidentified)
        XCTAssertEqual(format([0x1A, 0x45, 0xDF, 0xA3, 0x00] + pad), .unidentified)
    }

    func testMPEGTSBeforeAudio() {
        var ts = [UInt8](repeating: 0xFF, count: 188 * 6)
        for k in 0 ..< 6 { ts[k * 188] = 0x47 }
        XCTAssertEqual(format(ts), .mpegTS)
        var m2ts = [UInt8](repeating: 0xFF, count: 192 * 6)
        for k in 0 ..< 6 { m2ts[4 + k * 192] = 0x47 }
        XCTAssertEqual(format(m2ts), .mpegTS)
        // Only four packets: not TS.
        var short = [UInt8](repeating: 0x01, count: 188 * 4)
        for k in 0 ..< 4 { short[k * 188] = 0x47 }
        XCTAssertNotEqual(format(short), .mpegTS)
    }

    func testMP3Frames() {
        XCTAssertEqual(format(mp3Frames(5)), .mp3)
        XCTAssertEqual(format(id3Tag(payload: 300) + mp3Frames(5)), .mp3)
        // Leading junk within the sync search window.
        XCTAssertEqual(format([0x00, 0x01, 0x02] + mp3Frames(5)), .mp3)
        // A single frame header is not enough.
        XCTAssertEqual(format([0xFF, 0xFB, 0x90, 0x00] + [UInt8](repeating: 0x00, count: 100)), .unidentified)
    }

    func testADTSvsMP3ByLayerBits() {
        XCTAssertEqual(format(adtsFrames(5)), .aac)
        XCTAssertEqual(format(id3Tag(payload: 100) + adtsFrames(5)), .aac)
    }

    func testLargeID3IsSkippedBySeeking() {
        let bytes = id3Tag(payload: 3_000_000) + mp3Frames(5)
        let reader = BoundedReader(bytes: bytes)
        XCTAssertEqual(Classifier.classify(reader).format, .mp3)
        XCTAssertLessThanOrEqual(reader.bytesRead, BoundedReader.defaultBudget)
    }

    func testID3ThenFLAC() {
        XCTAssertEqual(format(id3Tag(payload: 50) + ascii("fLaC") + pad), .flac)
    }

    func testWeakMagicBMP() {
        var bmp = ascii("BM") + le32(70) + le32(0) + le32(54) + le32(40) + le32(1) + le32(1) + le16(1) + le16(24)
        bmp += [UInt8](repeating: 0, count: 70 - bmp.count)
        XCTAssertEqual(format(bmp), .bmp)
        // Bad DIB header size.
        var bad = bmp
        bad[14] = 41
        XCTAssertEqual(format(bad), .unidentified)
        // Text starting with "BM" stays text.
        XCTAssertEqual(format(ascii("BM is a common prefix in text files.\n")), .text)
    }

    func testWeakMagicICO() {
        let png = [UInt8](repeating: 0xAB, count: 40)
        let ico: [UInt8] = [0, 0, 1, 0] + le16(1) + [16, 16, 0, 0] + le16(1) + le16(32) + le32(40) + le32(22) + png
        XCTAssertEqual(format(ico), .ico)
        var badOffset = ico
        badOffset[18] = 200 // offset beyond EOF
        XCTAssertEqual(format(badOffset), .unidentified)
        let cursor: [UInt8] = [0, 0, 2, 0] + Array(ico.dropFirst(4))
        XCTAssertEqual(format(cursor), .unidentified)
    }

    func testWeakMagicTAR() {
        XCTAssertEqual(format(tarHeader(name: "hello.txt")), .tar)
        XCTAssertEqual(format(tarHeader(name: "hello.txt", corruptChecksum: true)), .unidentified)
    }

    func testDRMPrefixes() {
        XCTAssertEqual(format(ascii("<DRMONE>") + pad), .drmWrapped)
        XCTAssertEqual(format(ascii("SCDSA002") + pad), .drmWrapped)
    }

    func testUnidentifiedAndEmpty() {
        XCTAssertEqual(format([0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07] + pad), .unidentified)
        let empty = classify([])
        XCTAssertNil(empty.format)
        XCTAssertEqual(empty.failure, .empty)
    }

    func testDeclaredExtensionNormalization() {
        XCTAssertEqual(Detector.declaredExtension(of: URL(fileURLWithPath: "/a/B.PNG")), "png")
        XCTAssertEqual(Detector.declaredExtension(of: URL(fileURLWithPath: "/a/archive.tar.gz")), "gz")
        XCTAssertNil(Detector.declaredExtension(of: URL(fileURLWithPath: "/a/Makefile")))
        XCTAssertNil(Detector.declaredExtension(of: URL(fileURLWithPath: "/a/.bashrc")))
    }
}
