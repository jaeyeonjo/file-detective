/// ZIP: EOCD (last 65,557 bytes) → optional Zip64 → central directory names (≤ 4,096 entries).
/// DOCX/XLSX/PPTX by `[Content_Types].xml` + root prefix; HWPX by stored `mimetype` entry.
enum ZipInspector {
    static let maxEntries = 4096
    static let eocdSearch = 22 + 65535
    static let evidenceNames = 20

    struct Entry {
        var name: String
        var method: UInt16
        var compressedSize: UInt64
        var localHeaderOffset: UInt64
    }

    static func inspect(_ reader: BoundedReader, _ head: [UInt8]) throws -> Hit {
        let highlight = 0 ..< 4
        guard let entries = try centralDirectory(reader) else {
            // Local header present but no readable central directory: truncated or damaged.
            return Hit(format: .zipOther, highlight: highlight)
        }
        let names = entries.map(\.name)
        let evidence: [Evidence] = [.zipEntries(Array(names.prefix(evidenceNames)))]

        if let mimetype = entries.first(where: { $0.name == "mimetype" }),
           try storedContent(reader, mimetype, limit: 64) == Array("application/hwp+zip".utf8) {
            return Hit(format: .hwpx, highlight: highlight, extra: evidence)
        }
        if names.contains("[Content_Types].xml") {
            // Root directory of every entry that lives inside a directory ("word/document.xml" → "word").
            let roots = Set(names.filter { $0.contains("/") }.compactMap { $0.split(separator: "/").first.map(String.init) })
            if roots.contains("word") { return Hit(format: .docx, highlight: highlight, extra: evidence) }
            if roots.contains("xl") { return Hit(format: .xlsx, highlight: highlight, extra: evidence) }
            if roots.contains("ppt") { return Hit(format: .pptx, highlight: highlight, extra: evidence) }
            return Hit(format: .zipOther, highlight: highlight, extra: evidence)
        }
        return Hit(format: .zip, highlight: highlight, extra: evidence)
    }

    /// Returns nil when the archive structure is not readable (no EOCD, offsets out of range).
    /// Throws `InspectionIncomplete` when the entry cap or read budget would be exceeded.
    static func centralDirectory(_ reader: BoundedReader) throws -> [Entry]? {
        let tailLength = min(reader.size, eocdSearch)
        let tailStart = reader.size - tailLength
        let tail = try reader.read(at: tailStart, count: tailLength)
        let eocdSig: [UInt8] = [0x50, 0x4B, 0x05, 0x06]

        var eocd: Int?
        var i = tail.count - 22
        while i >= 0 {
            if tail[i] == 0x50, tail.has(eocdSig, at: i) { eocd = i; break }
            i -= 1
        }
        guard let e = eocd, let total16 = tail.u16le(e + 10), let size32 = tail.u32le(e + 12),
              let offset32 = tail.u32le(e + 16) else { return nil }

        var total = UInt64(total16)
        var cdSize = UInt64(size32)
        var cdOffset = UInt64(offset32)

        if total16 == 0xFFFF || size32 == 0xFFFF_FFFF || offset32 == 0xFFFF_FFFF {
            // Zip64 end of central directory locator sits right before the EOCD.
            let locatorAt = tailStart + e - 20
            let locator = try reader.read(at: locatorAt, count: 20)
            guard locator.has([0x50, 0x4B, 0x06, 0x07]), let z64At = locator.u64le(8),
                  z64At < UInt64(reader.size) else { return nil }
            let z64 = try reader.read(at: Int(z64At), count: 56)
            guard z64.has([0x50, 0x4B, 0x06, 0x06]), let t = z64.u64le(32), let s = z64.u64le(40),
                  let o = z64.u64le(48) else { return nil }
            total = t
            cdSize = s
            cdOffset = o
        }

        if total > UInt64(maxEntries) { throw InspectionIncomplete() }
        guard cdOffset <= UInt64(reader.size), cdSize <= UInt64(reader.size) - cdOffset else { return nil }
        if cdSize > UInt64(reader.remainingBudget) { throw InspectionIncomplete() }

        let cd = try reader.read(at: Int(cdOffset), count: Int(cdSize))
        var entries: [Entry] = []
        var p = 0
        while p + 46 <= cd.count, entries.count < Int(total) {
            guard cd.has([0x50, 0x4B, 0x01, 0x02], at: p), let method = cd.u16le(p + 10),
                  let compressed = cd.u32le(p + 20), let nameLength = cd.u16le(p + 28),
                  let extraLength = cd.u16le(p + 30), let commentLength = cd.u16le(p + 32),
                  let localOffset = cd.u32le(p + 42) else { break }
            let nameStart = p + 46
            let nameEnd = nameStart + Int(nameLength)
            guard nameEnd <= cd.count else { break }
            let name = String(decoding: cd[nameStart ..< nameEnd], as: UTF8.self)
            entries.append(Entry(
                name: name, method: method, compressedSize: UInt64(compressed), localHeaderOffset: UInt64(localOffset)
            ))
            p = nameEnd + Int(extraLength) + Int(commentLength)
        }
        if entries.count > maxEntries { throw InspectionIncomplete() }
        return entries.isEmpty && total > 0 ? nil : entries
    }

    /// Content of a stored (uncompressed) entry, up to `limit` bytes; nil when compressed or unreadable.
    static func storedContent(_ reader: BoundedReader, _ entry: Entry, limit: Int) throws -> [UInt8]? {
        guard entry.method == 0, entry.localHeaderOffset < UInt64(reader.size) else { return nil }
        let at = Int(entry.localHeaderOffset)
        let header = try reader.read(at: at, count: 30)
        guard header.has([0x50, 0x4B, 0x03, 0x04]), let n = header.u16le(26), let x = header.u16le(28) else { return nil }
        let length = Int(min(entry.compressedSize, UInt64(limit)))
        return try reader.read(at: at + 30 + Int(n) + Int(x), count: length)
    }
}
