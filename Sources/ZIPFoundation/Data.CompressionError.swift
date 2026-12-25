import Byte
import CRC
import Foundation
import IETF_RFC_1951

extension Data {
    enum CompressionError: Swift.Error {
        case invalidStream
        case corruptedData
    }
}
