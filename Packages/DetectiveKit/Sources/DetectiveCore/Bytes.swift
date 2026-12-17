/// Bounds-checked integer and string readers. All return nil when out of range.
extension Array where Element == UInt8 {
    func u8(_ i: Int) -> UInt8? { i >= 0 && i < count ? self[i] : nil }

    func u16le(_ i: Int) -> UInt16? {
        guard i >= 0, i + 2 <= count else { return nil }
        return UInt16(self[i]) | UInt16(self[i + 1]) << 8
    }

    func u32le(_ i: Int) -> UInt32? {
        guard i >= 0, i + 4 <= count else { return nil }
        return (0 ..< 4).reduce(UInt32(0)) { $0 | UInt32(self[i + $1]) << (8 * UInt32($1)) }
    }

    func u64le(_ i: Int) -> UInt64? {
        guard i >= 0, i + 8 <= count else { return nil }
        return (0 ..< 8).reduce(UInt64(0)) { $0 | UInt64(self[i + $1]) << (8 * UInt64($1)) }
    }

    func u32be(_ i: Int) -> UInt32? {
        guard i >= 0, i + 4 <= count else { return nil }
        return (0 ..< 4).reduce(UInt32(0)) { $0 << 8 | UInt32(self[i + $1]) }
    }

    func u64be(_ i: Int) -> UInt64? {
        guard i >= 0, i + 8 <= count else { return nil }
        return (0 ..< 8).reduce(UInt64(0)) { $0 << 8 | UInt64(self[i + $1]) }
    }

    /// True when `pattern` occurs at `offset`.
    func has(_ pattern: [UInt8], at offset: Int = 0) -> Bool {
        guard offset >= 0, offset + pattern.count <= count else { return false }
        for (k, b) in pattern.enumerated() where self[offset + k] != b { return false }
        return true
    }

    func has(_ ascii: String, at offset: Int = 0) -> Bool { has(Array(ascii.utf8), at: offset) }

    /// ASCII/Latin-1 string of `length` bytes at `offset` (nil when out of range).
    func fourCC(_ offset: Int) -> String? {
        guard offset >= 0, offset + 4 <= count else { return nil }
        return String(decoding: self[offset ..< offset + 4].map { $0 < 0x20 || $0 > 0x7E ? UInt8(ascii: "?") : $0 }, as: UTF8.self)
    }

    /// First index of `pattern` within `range`, if any.
    func firstIndex(of pattern: [UInt8], in range: Range<Int>) -> Int? {
        guard !pattern.isEmpty else { return nil }
        let upper = Swift.min(range.upperBound, count - pattern.count + 1)
        var i = Swift.max(range.lowerBound, 0)
        while i < upper {
            if self[i] == pattern[0], has(pattern, at: i) { return i }
            i += 1
        }
        return nil
    }
}
