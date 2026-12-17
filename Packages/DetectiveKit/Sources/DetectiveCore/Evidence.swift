/// Supporting facts for a classification (plan §3.2).
/// Every result carries a leading `.bytes` item with the first 16 bytes of the file.
public enum Evidence: Codable, Sendable, Hashable {
    /// Raw bytes at `offset`; `highlight` is relative to `data` (the matched signature).
    case bytes(offset: Int, data: [UInt8], highlight: Range<Int>)
    /// ZIP central-directory entry names (capped).
    case zipEntries([String])
    /// CFB directory stream/storage names (capped).
    case cfbStreams([String])
    /// ISO BMFF `ftyp` brands plus the first `hdlr` handler type found under `moov`.
    case bmffBrands(major: String, compatible: [String], handler: String?)
    /// EBML header DocType.
    case ebmlDocType(String)
    /// Text encoding detected by the text classifier.
    case text(encoding: String)
}
