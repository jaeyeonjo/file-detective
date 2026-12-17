/// Text: UTF-8 / UTF-16 (with BOM) / ASCII that decodes cleanly and has < 1% control characters.
enum TextClassifier {
    static let maxControlRatio = 0.01

    /// Encoding name when `sample` is text, else nil.
    /// `truncated`: the sample is a prefix of a longer file, so a cut multi-byte sequence at the end is allowed.
    static func classify(_ sample: [UInt8], truncated: Bool) -> String? {
        guard !sample.isEmpty else { return nil }
        if sample.has([0xEF, 0xBB, 0xBF]) {
            return isUTF8(Array(sample.dropFirst(3)), truncated: truncated) ? "utf-8-bom" : nil
        }
        if sample.has([0xFF, 0xFE]) { return isUTF16(Array(sample.dropFirst(2)), littleEndian: true, truncated: truncated) ? "utf-16le" : nil }
        if sample.has([0xFE, 0xFF]) { return isUTF16(Array(sample.dropFirst(2)), littleEndian: false, truncated: truncated) ? "utf-16be" : nil }
        guard isUTF8(sample, truncated: truncated) else { return nil }
        return sample.allSatisfy { $0 < 0x80 } ? "ascii" : "utf-8"
    }

    static func isControl(_ u: UInt32) -> Bool {
        switch u {
        case 0x09, 0x0A, 0x0C, 0x0D: false
        case 0x00 ..< 0x20, 0x7F: true
        default: false
        }
    }

    static func controlRatioOK(_ controls: Int, of total: Int) -> Bool {
        total > 0 && Double(controls) / Double(total) < maxControlRatio
    }

    static func isUTF8(_ b: [UInt8], truncated: Bool) -> Bool {
        var i = 0
        var controls = 0
        var scalars = 0
        while i < b.count {
            let c = b[i]
            if c == 0 { return false }
            let length: Int
            var scalar: UInt32
            switch c {
            case 0x00 ..< 0x80: length = 1; scalar = UInt32(c)
            case 0xC2 ..< 0xE0: length = 2; scalar = UInt32(c & 0x1F)
            case 0xE0 ..< 0xF0: length = 3; scalar = UInt32(c & 0x0F)
            case 0xF0 ..< 0xF5: length = 4; scalar = UInt32(c & 0x07)
            default: return false
            }
            if i + length > b.count { return truncated && scalars > 0 && controlRatioOK(controls, of: scalars) }
            for k in 1 ..< length {
                let cont = b[i + k]
                guard cont & 0xC0 == 0x80 else { return false }
                scalar = scalar << 6 | UInt32(cont & 0x3F)
            }
            // Reject overlongs, surrogates and out-of-range scalars.
            if (length == 3 && scalar < 0x800) || (length == 4 && (scalar < 0x10000 || scalar > 0x10FFFF))
                || (0xD800 ... 0xDFFF).contains(scalar) { return false }
            if isControl(scalar) { controls += 1 }
            scalars += 1
            i += length
        }
        return controlRatioOK(controls, of: scalars)
    }

    static func isUTF16(_ b: [UInt8], littleEndian: Bool, truncated: Bool) -> Bool {
        var units: [UInt16] = []
        units.reserveCapacity(b.count / 2)
        var i = 0
        while i + 1 < b.count {
            units.append(littleEndian ? UInt16(b[i]) | UInt16(b[i + 1]) << 8 : UInt16(b[i]) << 8 | UInt16(b[i + 1]))
            i += 2
        }
        guard !units.isEmpty else { return false }
        var controls = 0
        var k = 0
        while k < units.count {
            let u = units[k]
            if u == 0 { return false }
            if (0xD800 ..< 0xDC00).contains(u) {
                if k + 1 == units.count { return truncated && controlRatioOK(controls, of: units.count) }
                guard (0xDC00 ..< 0xE000).contains(units[k + 1]) else { return false }
                k += 2
                continue
            }
            if (0xDC00 ..< 0xE000).contains(u) { return false }
            if isControl(UInt32(u)) { controls += 1 }
            k += 1
        }
        return controlRatioOK(controls, of: units.count)
    }
}
