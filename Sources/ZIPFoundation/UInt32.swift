import ISO_21320

extension UInt32 {
    init(externalAttributes mode: ISO.`21320`.Mode) {
        self = UInt32(mode.rawValue) << 16
    }
}
