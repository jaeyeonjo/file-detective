/// RIFF form type: `AVI ` / `WAVE` / `WEBP`.
enum RIFFInspector {
    static func inspect(_ head: [UInt8]) -> Hit {
        let highlight = 0 ..< 12
        switch head.fourCC(8) {
        case "AVI ": return Hit(format: .avi, highlight: highlight)
        case "WAVE": return Hit(format: .wav, highlight: highlight)
        case "WEBP" where head.has("RIFF"): return Hit(format: .webp, highlight: highlight)
        default: return Hit(format: .unidentified, highlight: 0 ..< 4)
        }
    }
}
