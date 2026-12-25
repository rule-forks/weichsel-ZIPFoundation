import ISO_21320_1

extension UInt32 {
    init(externalAttributes mode: ISO.`21320`.`1`.Mode) {
        self = UInt32(mode.rawValue) << 16
    }
}
