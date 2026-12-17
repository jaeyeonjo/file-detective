/// EBML header → DocType (`webm` / `matroska`).
enum EBMLInspector {
    static let maxElements = 64

    static func inspect(_ head: [UInt8]) -> Hit {
        let highlight = 0 ..< 4
        guard let docType = docType(head) else { return Hit(format: .unidentified, highlight: highlight) }
        let evidence: [Evidence] = [.ebmlDocType(docType)]
        switch docType {
        case "webm": return Hit(format: .webm, highlight: highlight, extra: evidence)
        case "matroska": return Hit(format: .mkv, highlight: highlight, extra: evidence)
        default: return Hit(format: .unidentified, highlight: highlight, extra: evidence)
        }
    }

    static func docType(_ h: [UInt8]) -> String? {
        guard let (headerSize, sizeLength) = vint(h, at: 4, stripMarker: true) else { return nil }
        var p = 4 + sizeLength
        let end = min(h.count, p + Int(clamping: headerSize))
        var seen = 0
        while p < end, seen < maxElements {
            seen += 1
            guard let (id, idLength) = vint(h, at: p, stripMarker: false),
                  let (size, sizeLen) = vint(h, at: p + idLength, stripMarker: true) else { return nil }
            let dataStart = p + idLength + sizeLen
            guard dataStart <= end, size <= UInt64(end - dataStart) else { return nil }
            let dataEnd = dataStart + Int(size)
            if id == 0x4282 {
                let bytes = h[dataStart ..< dataEnd].prefix { $0 != 0 }
                return String(decoding: bytes, as: UTF8.self)
            }
            p = dataEnd
        }
        return nil
    }

    /// EBML variable-length integer: (value, byte length). IDs keep their marker bit.
    static func vint(_ h: [UInt8], at offset: Int, stripMarker: Bool) -> (UInt64, Int)? {
        guard let first = h.u8(offset), first != 0 else { return nil }
        let length = first.leadingZeroBitCount + 1
        guard length <= 8, offset + length <= h.count else { return nil }
        var value = UInt64(stripMarker ? first & (0xFF >> length) : first)
        for k in 1 ..< length { value = value << 8 | UInt64(h[offset + k]) }
        return (value, length)
    }
}
