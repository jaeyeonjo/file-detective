/// Compound File Binary: header → DIFAT/FAT → directory sector chain → entries (≤ 1,024 named).
/// The format is decided from the root storage's direct children only.
/// Every sector index is bounds-checked and chains are cycle-guarded with a visited set.
enum CFBInspector {
    static let maxEntries = 1024
    static let maxDIFATSectors = 4096
    static let endOfChain: UInt32 = 0xFFFF_FFFE
    static let maxRegularSector: UInt32 = 0xFFFF_FFFA

    static func inspect(_ reader: BoundedReader, _ head: [UInt8]) throws -> Hit {
        let highlight = 0 ..< 8
        guard let entries = try directoryEntries(reader, head) else {
            return Hit(format: .cfbOther, highlight: highlight)
        }
        let names = entries.compactMap { $0 }.filter { $0.type != 5 }.map(\.name)
        // Only the root storage's direct children identify the document: an XLS with an
        // embedded Word object has `WordDocument` inside a sub-storage, which must not count.
        let set = rootChildNames(entries)
        let evidence: [Evidence] = [.cfbStreams(Array(names.prefix(30)))]
        let format: FormatID
        if set.contains("EncryptionInfo"), set.contains("EncryptedPackage") {
            format = .encryptedOOXML
        } else if set.contains("WordDocument") {
            format = .doc
        } else if set.contains("Workbook") || set.contains("Book") {
            format = .xls
        } else if set.contains("PowerPoint Document") {
            format = .ppt
        } else if set.contains("FileHeader"), set.contains("DocInfo"), set.contains("BodyText") {
            format = .hwp
        } else {
            format = .cfbOther
        }
        return Hit(format: format, highlight: highlight, extra: evidence)
    }

    static let noStream: UInt32 = 0xFFFF_FFFF

    struct DirectoryEntry {
        var name: String
        /// 1 storage, 2 stream, 5 root storage.
        var type: UInt8
        var left: UInt32
        var right: UInt32
        var child: UInt32
    }

    /// Names reachable from the root entry's child through left/right sibling links (red-black
    /// tree of the root storage). Child links of sub-storages are not followed. Cycle-guarded.
    static func rootChildNames(_ entries: [DirectoryEntry?]) -> Set<String> {
        guard let root = entries.first ?? nil else { return [] }
        var names = Set<String>()
        var visited = Set<UInt32>()
        var stack = [root.child]
        while let did = stack.popLast() {
            guard did != noStream, did != 0, Int(did) < entries.count, visited.insert(did).inserted,
                  let entry = entries[Int(did)] else { continue }
            names.insert(entry.name)
            stack.append(entry.left)
            stack.append(entry.right)
        }
        return names
    }

    /// Directory entries indexed by directory id (nil for unused/invalid slots),
    /// or nil when the header is invalid.
    static func directoryEntries(_ reader: BoundedReader, _ head: [UInt8]) throws -> [DirectoryEntry?]? {
        guard head.count >= 512, let shift = head.u16le(30), shift == 9 || shift == 12,
              let numFAT = head.u32le(44), let firstDir = head.u32le(48),
              let firstDIFAT = head.u32le(68), let numDIFAT = head.u32le(72) else { return nil }
        let sectorSize = 1 << Int(shift)
        let perSector = sectorSize / 4
        let sectorCount = reader.size > sectorSize ? (reader.size - 1) / sectorSize : 0

        func sectorOffset(_ sid: UInt32) -> Int? {
            guard sid <= maxRegularSector, Int(sid) < sectorCount else { return nil }
            return (Int(sid) + 1) * sectorSize
        }

        // FAT sector ids from the header DIFAT (109 entries) then the DIFAT chain, loaded lazily.
        var fatSectorIDs: [UInt32] = (0 ..< Int(min(numFAT, 109))).compactMap { head.u32le(76 + 4 * $0) }
        var nextDIFAT = firstDIFAT
        var difatVisited = Set<UInt32>()
        var difatRemaining = Int(min(numDIFAT, UInt32(maxDIFATSectors)))

        func fatSectorID(_ index: Int) throws -> UInt32? {
            while index >= fatSectorIDs.count, difatRemaining > 0, fatSectorIDs.count < Int(numFAT) {
                guard let off = sectorOffset(nextDIFAT), difatVisited.insert(nextDIFAT).inserted else { return nil }
                let sector = try reader.read(at: off, count: sectorSize)
                for k in 0 ..< perSector - 1 {
                    if let v = sector.u32le(4 * k) { fatSectorIDs.append(v) }
                }
                nextDIFAT = sector.u32le(4 * (perSector - 1)) ?? endOfChain
                difatRemaining -= 1
            }
            return index < fatSectorIDs.count ? fatSectorIDs[index] : nil
        }

        var fatCache: [UInt32: [UInt8]] = [:]
        func next(_ sid: UInt32) throws -> UInt32? {
            guard let fatSID = try fatSectorID(Int(sid) / perSector), let off = sectorOffset(fatSID) else { return nil }
            let fat: [UInt8]
            if let cached = fatCache[fatSID] {
                fat = cached
            } else {
                fat = try reader.read(at: off, count: sectorSize)
                fatCache[fatSID] = fat
            }
            return fat.u32le(4 * (Int(sid) % perSector))
        }

        var entries: [DirectoryEntry?] = []
        var named = 0
        var visited = Set<UInt32>()
        var sid = firstDir
        while sid != endOfChain {
            guard let off = sectorOffset(sid), visited.insert(sid).inserted else { break }
            let sector = try reader.read(at: off, count: sectorSize)
            for slot in 0 ..< sectorSize / 128 {
                let e = slot * 128
                guard let nameLength = sector.u16le(e + 64), let type = sector.u8(e + 66),
                      let left = sector.u32le(e + 68), let right = sector.u32le(e + 72), let child = sector.u32le(e + 76),
                      type == 1 || type == 2 || type == 5, nameLength >= 2, nameLength <= 64 else {
                    entries.append(nil)
                    continue
                }
                var units: [UInt16] = []
                for k in 0 ..< (Int(nameLength) - 2) / 2 {
                    if let u = sector.u16le(e + 2 * k) { units.append(u) }
                }
                entries.append(DirectoryEntry(
                    name: String(decoding: units, as: UTF16.self), type: type, left: left, right: right, child: child
                ))
                if type != 5 {
                    named += 1
                    if named > maxEntries { throw InspectionIncomplete() }
                }
            }
            guard let n = try next(sid) else { break }
            sid = n
        }
        return entries
    }
}
