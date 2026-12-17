/// ID3v2 skip (syncsafe size, seek) → FLAC, or 3 consecutive MPEG audio / ADTS frames.
/// The layer bits separate MP3 (layer I–III) from ADTS AAC (layer 00, 12-bit sync).
enum MPEGAudioInspector {
    static let maxID3Tags = 4
    static let syncSearch = 4096
    static let requiredFrames = 3
    static let maxFrameLength = 8192

    enum Kind: Equatable { case mpeg(version: UInt8, layer: UInt8, rateIndex: UInt8), adts }

    static func inspect(_ reader: BoundedReader, _ head: [UInt8]) throws -> Hit? {
        var start = 0
        var tags = 0
        while tags < maxID3Tags {
            let header = try reader.read(at: start, count: 10)
            guard let size = id3Size(header) else { break }
            start += size
            tags += 1
        }
        let highlight = tags > 0 ? 0 ..< 3 : 0 ..< 0
        guard start < reader.size else { return nil }

        let window = try reader.read(at: start, count: syncSearch + requiredFrames * maxFrameLength)
        if tags > 0, window.has("fLaC") { return Hit(format: .flac, highlight: highlight) }

        let atEOF = start + window.count == reader.size
        for p in 0 ..< min(syncSearch, window.count) where window[p] == 0xFF {
            if let kind = frameRun(window, at: p, atEOF: atEOF) {
                let format: FormatID = kind == .adts ? .aac : .mp3
                let frameHighlight = tags == 0 && p < 16 ? p ..< p + 2 : highlight
                return Hit(format: format, highlight: frameHighlight)
            }
        }
        return nil
    }

    /// Total length of an ID3v2 tag starting at offset 0 of `h`, or nil.
    static func id3Size(_ h: [UInt8]) -> Int? {
        guard h.has("ID3"), h.count >= 10, h[3] < 0xFF, h[4] < 0xFF else { return nil }
        guard (6 ..< 10).allSatisfy({ h[$0] < 0x80 }) else { return nil }
        let size = (6 ..< 10).reduce(0) { $0 << 7 | Int(h[$1]) }
        let footer = h[5] & 0x10 != 0 ? 10 : 0
        return 10 + size + footer
    }

    /// Kind of frame run when `requiredFrames` consistent frames start at `p`
    /// (or fewer, when the stream ends exactly at a frame boundary at EOF).
    static func frameRun(_ w: [UInt8], at p: Int, atEOF: Bool) -> Kind? {
        guard let (kind, firstLength) = frame(w, at: p) else { return nil }
        var offset = p + firstLength
        var count = 1
        while count < requiredFrames {
            if offset == w.count, atEOF, count >= 2 { return kind }
            guard let (k, length) = frame(w, at: offset), k == kind else { return nil }
            offset += length
            count += 1
        }
        return kind
    }

    static let v1Bitrates: [[Int]] = [
        [0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448], // layer I
        [0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384], // layer II
        [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320], // layer III
    ]
    static let v2Bitrates: [[Int]] = [
        [0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256],
        [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],
        [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],
    ]
    static let sampleRates: [UInt8: [Int]] = [3: [44100, 48000, 32000], 2: [22050, 24000, 16000], 0: [11025, 12000, 8000]]

    /// Frame kind and length at `p`, or nil when the header is invalid.
    static func frame(_ w: [UInt8], at p: Int) -> (Kind, Int)? {
        guard p + 7 <= w.count, w[p] == 0xFF, w[p + 1] & 0xE0 == 0xE0 else { return nil }
        let b1 = w[p + 1], b2 = w[p + 2]
        let layerBits = (b1 >> 1) & 0x3

        if layerBits == 0 {
            // ADTS: 12-bit sync, layer 00.
            guard b1 & 0xF6 == 0xF0, (b2 >> 2) & 0xF < 13 else { return nil }
            let length = Int(w[p + 3] & 0x3) << 11 | Int(w[p + 4]) << 3 | Int(w[p + 5] >> 5)
            let minimum = b1 & 0x1 == 0 ? 9 : 7
            guard length >= minimum else { return nil }
            return (.adts, length)
        }

        let version = (b1 >> 3) & 0x3
        guard version != 1 else { return nil }
        let bitrateIndex = Int(b2 >> 4), rateIndex = (b2 >> 2) & 0x3
        guard bitrateIndex != 0, bitrateIndex != 15, rateIndex != 3, let rates = sampleRates[version] else { return nil }
        let layer = 4 - Int(layerBits) // 1, 2 or 3
        let bitrate = (version == 3 ? v1Bitrates : v2Bitrates)[layer - 1][bitrateIndex] * 1000
        let rate = rates[Int(rateIndex)]
        let padding = Int((b2 >> 1) & 0x1)
        let length: Int
        switch layer {
        case 1: length = (12 * bitrate / rate + padding) * 4
        case 3 where version != 3: length = 72 * bitrate / rate + padding
        default: length = 144 * bitrate / rate + padding
        }
        guard length >= 4 else { return nil }
        return (.mpeg(version: version, layer: UInt8(layer), rateIndex: rateIndex), length)
    }
}
