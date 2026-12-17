/// MPEG transport stream: 0x47 sync at 188-byte (TS) or 192-byte (M2TS) intervals, 5 packets.
/// Runs before the audio frame check so TS files are not mistaken for MP3.
enum MPEGTSInspector {
    static let packets = 5

    static func inspect(_ head: [UInt8]) -> Hit? {
        for (stride, start) in [(188, 0), (192, 4)] {
            if (0 ..< packets).allSatisfy({ head.u8(start + $0 * stride) == 0x47 }) {
                return Hit(format: .mpegTS, highlight: start ..< start + 1)
            }
        }
        return nil
    }
}
