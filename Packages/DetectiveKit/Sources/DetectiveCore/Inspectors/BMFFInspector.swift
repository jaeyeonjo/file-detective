/// ISO BMFF / QuickTime: `ftyp` brands, then `moov/trak/mdia/hdlr` handler types (depth ≤ 4).
/// QuickTime files without `ftyp` are recognized by a valid top-level atom chain.
enum BMFFInspector {
    static let maxTopLevelBoxes = 256
    static let maxChildren = 64

    static let heicBrands: Set<String> = ["heic", "heix", "heim", "heis", "hevc", "hevx", "hevm", "hevs"]
    static let avifBrands: Set<String> = ["avif", "avis"]
    static let heifGeneric: Set<String> = ["mif1", "msf1", "miaf", "mif2"]
    static let audioBrands: Set<String> = ["M4A ", "M4B ", "M4P "]
    static let videoBrands: Set<String> = ["M4V ", "M4VH", "M4VP"]
    static let mp4Brands: Set<String> = [
        "isom", "iso2", "iso3", "iso4", "iso5", "iso6", "iso7", "iso8", "iso9", "mp41", "mp42", "mp71",
        "avc1", "dash", "f4v ", "f4p ", "mmp4", "MSNV", "NDAS", "NDSC", "NDSH", "NDSM", "NDSP", "NDSS", "NDXC",
    ]
    static let quickTimeTopLevel: Set<String> = ["moov", "mdat", "wide", "free", "skip", "pnot"]

    struct Box {
        var type: String
        var start: Int
        var payload: Int
        var end: Int
    }

    static func inspect(_ reader: BoundedReader, _ head: [UInt8]) throws -> Hit? {
        if head.has("ftyp", at: 4) {
            return try inspectFtyp(reader, head)
        }
        guard let first = head.fourCC(4), quickTimeTopLevel.contains(first) else { return nil }
        let boxes = try topLevelBoxes(reader)
        guard boxes.validChain, boxes.list.contains(where: { $0.type == "moov" || $0.type == "mdat" }) else { return nil }
        let handlers = try handlerTypes(reader, boxes.list).handlers
        return Hit(
            format: .mov, highlight: 4 ..< 8,
            extra: [.bmffBrands(major: "", compatible: [], handler: preferredHandler(handlers))]
        )
    }

    static func inspectFtyp(_ reader: BoundedReader, _ head: [UInt8]) throws -> Hit {
        let highlight = 4 ..< 12
        let ftypSize = Int(head.u32be(0) ?? 0)
        guard let major = head.fourCC(8) else { return Hit(format: .bmffOther, highlight: highlight) }
        var compatible: [String] = []
        var p = 16
        while p + 4 <= min(ftypSize, head.count), compatible.count < 64 {
            if let b = head.fourCC(p) { compatible.append(b) }
            p += 4
        }
        let brands = Set(compatible)

        func hit(_ format: FormatID, handler: String? = nil) -> Hit {
            Hit(format: format, highlight: highlight, extra: [.bmffBrands(major: major, compatible: compatible, handler: handler)])
        }

        if avifBrands.contains(major) { return hit(.avif) }
        if heicBrands.contains(major) { return hit(.heic) }
        if heifGeneric.contains(major) {
            if !brands.isDisjoint(with: avifBrands) { return hit(.avif) }
            if !brands.isDisjoint(with: heicBrands) { return hit(.heic) }
            return hit(.bmffOther)
        }
        if major == "qt  " { return hit(.mov) }
        if audioBrands.contains(major) { return hit(.m4a) }

        let isVideoBrand = videoBrands.contains(major)
        // 3GPP majors (3gp4, 3gp5, …) with an ISO/MP4 compatible brand are MP4-family files
        // (common in Android recordings saved as .mp4); the moov/hdlr walk decides MP4 vs M4A.
        let isMP4 = isVideoBrand || mp4Brands.contains(major)
            || !brands.isDisjoint(with: ["isom", "mp41", "mp42"])
        guard isMP4 else { return hit(.bmffOther) }

        let boxes = try topLevelBoxes(reader)
        guard boxes.list.contains(where: { $0.type == "moov" }) else {
            // No movie header (e.g. truncated): only an explicit video brand is trusted.
            return hit(isVideoBrand ? .mp4 : .bmffOther)
        }
        let (handlers, intact) = try handlerTypes(reader, boxes.list)
        let handler = preferredHandler(handlers)
        if handlers.contains("vide") { return hit(.mp4, handler: handler) }
        // Without a video track, only an intact movie structure is trusted (audio only → M4A).
        guard intact else { return hit(isVideoBrand ? .mp4 : .bmffOther, handler: handler) }
        return hit(handlers.contains("soun") ? .m4a : .mp4, handler: handler)
    }

    static func preferredHandler(_ handlers: [String]) -> String? {
        handlers.contains("vide") ? "vide" : handlers.first
    }

    /// Walks top-level boxes. `validChain` is true when every header was sane and the walk reached EOF.
    static func topLevelBoxes(_ reader: BoundedReader) throws -> (list: [Box], validChain: Bool) {
        var list: [Box] = []
        var offset = 0
        while offset < reader.size, list.count < maxTopLevelBoxes {
            guard let box = try readBox(reader, at: offset, limit: reader.size) else { return (list, false) }
            list.append(box)
            offset = box.end
        }
        return (list, offset == reader.size)
    }

    /// Child boxes of `parent`; `complete` is false when a header was invalid before the parent's end.
    static func children(_ reader: BoundedReader, of parent: Box) throws -> (list: [Box], complete: Bool) {
        var list: [Box] = []
        var offset = parent.payload
        while offset < parent.end, list.count < maxChildren {
            guard let box = try readBox(reader, at: offset, limit: parent.end) else { return (list, false) }
            list.append(box)
            offset = box.end
        }
        return (list, offset == parent.end)
    }

    static let knownHandlers: Set<String> = [
        "vide", "soun", "hint", "meta", "text", "sbtl", "subt", "tmcd", "clcp", "sdsm", "odsm", "alis", "data", "mdir",
    ]

    /// `hdlr` handler types of every `moov/trak/mdia/hdlr` (depth 4). `intact` is true only when every
    /// box on the way parsed cleanly and each track has exactly one known handler, so damaged
    /// structure is never read as "audio only".
    static func handlerTypes(_ reader: BoundedReader, _ topLevel: [Box]) throws -> (handlers: [String], intact: Bool) {
        guard let moov = topLevel.first(where: { $0.type == "moov" }) else { return ([], false) }
        var handlers: [String] = []
        let moovChildren = try children(reader, of: moov)
        var intact = moovChildren.complete
        for trak in moovChildren.list where trak.type == "trak" {
            let trakChildren = try children(reader, of: trak)
            let mdias = trakChildren.list.filter { $0.type == "mdia" }
            intact = intact && trakChildren.complete && mdias.count == 1
            var found = 0
            for mdia in mdias {
                let mdiaChildren = try children(reader, of: mdia)
                intact = intact && mdiaChildren.complete
                for hdlr in mdiaChildren.list where hdlr.type == "hdlr" && hdlr.payload + 12 <= hdlr.end {
                    if let type = try reader.read(at: hdlr.payload + 8, count: 4).fourCC(0) {
                        handlers.append(type)
                        found += 1
                        intact = intact && knownHandlers.contains(type)
                    }
                }
            }
            intact = intact && found == 1
        }
        return (handlers, intact)
    }

    static func readBox(_ reader: BoundedReader, at offset: Int, limit: Int) throws -> Box? {
        let header = try reader.read(at: offset, count: 16)
        guard header.count >= 8, let size32 = header.u32be(0), let type = header.fourCC(4) else { return nil }
        var size = Int(size32)
        var headerLength = 8
        if size32 == 1 {
            guard let large = header.u64be(8), large <= UInt64(Int.max) else { return nil }
            size = Int(large)
            headerLength = 16
        } else if size32 == 0 {
            size = limit - offset
        }
        guard size >= headerLength, size <= limit - offset else { return nil }
        return Box(type: type, start: offset, payload: offset + headerLength, end: offset + size)
    }
}
