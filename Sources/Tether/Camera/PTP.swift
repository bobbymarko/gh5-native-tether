import Foundation

/// PTP response codes we care about.
enum PTPCode {
    static let ok: UInt16 = 0x2001
    static let operationNotSupported: UInt16 = 0x2005
    static let invalidObjectHandle: UInt16 = 0x2009
    static let deviceBusy: UInt16 = 0x2019
}

/// Standard PTP operations plus the Panasonic vendor operations documented by libgphoto2.
enum PTPOp {
    static let getObjectHandles: UInt16 = 0x1007
    static let getObjectInfo: UInt16 = 0x1008
    static let getObject: UInt16 = 0x1009
    static let getDevicePropValue: UInt16 = 0x1015
    static let getPartialObject: UInt16 = 0x101B

    static let panasonicListProperty: UInt16 = 0x9108      // property, 0, 0 → description and allowed values
    static let panasonicGetProperty: UInt16 = 0x9402       // property → current value
    static let panasonicSetProperty: UInt16 = 0x9403       // property; data: property, size, value
    static let panasonicInitiateCapture: UInt16 = 0x9404   // param 0x03000011
    static let panasonicRecControlAFAE: UInt16 = 0x9405    // param: one-shot AF, AE/AF lock, clear
    static let panasonicFocusDrive: UInt16 = 0x9416        // param 0x03010011; data: selector, 2, step
    static let panasonicLiveView: UInt16 = 0x9412          // 0x0d000010 start, 0x0d000011 stop
    static let panasonicGetLiveViewParams: UInt16 = 0x9414 // 0x0d800012 list, 0x0d800011 current
    static let panasonicSetLiveViewParams: UInt16 = 0x9415 // 0x0d800011
    static let panasonicLiveViewImage: UInt16 = 0x9706
}

enum PTPEventCode {
    static let objectAdded: UInt16 = 0x4002
    static let panasonicObjectAdded: UInt16 = 0xC108
    static let panasonicObjectAddedSDRAM: UInt16 = 0xC109
}

/// Little-endian reader over a byte buffer. Out-of-range reads return 0.
struct ByteReader {
    let bytes: [UInt8]
    init(_ data: Data) { bytes = [UInt8](data) }
    var count: Int { bytes.count }

    func u16(_ o: Int) -> UInt16 {
        guard o >= 0, o + 1 < bytes.count else { return 0 }
        return UInt16(bytes[o]) | UInt16(bytes[o + 1]) << 8
    }

    func u32(_ o: Int) -> UInt32 {
        guard o >= 0, o + 3 < bytes.count else { return 0 }
        return UInt32(bytes[o]) | UInt32(bytes[o + 1]) << 8 | UInt32(bytes[o + 2]) << 16 | UInt32(bytes[o + 3]) << 24
    }

    /// PTP string: one count byte (UTF-16 units including the terminator), then UTF-16LE.
    func ptpString(_ o: Int) -> String {
        guard o < bytes.count else { return "" }
        let n = Int(bytes[o])
        var units: [UInt16] = []
        for i in 0..<n {
            let v = u16(o + 1 + i * 2)
            if v == 0 { break }
            units.append(v)
        }
        return String(decoding: units, as: UTF16.self)
    }
}

struct ByteWriter {
    private(set) var bytes: [UInt8] = []
    mutating func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { bytes += $0 } }
    mutating func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { bytes += $0 } }
    var data: Data { Data(bytes) }
}

enum PTP {
    /// A PTP command container. ImageCaptureCore assigns the transaction id.
    static func command(_ op: UInt16, _ params: [UInt32] = []) -> Data {
        var w = ByteWriter()
        w.u32(UInt32(12 + 4 * params.count))
        w.u16(1)
        w.u16(op)
        w.u32(0)
        params.forEach { w.u32($0) }
        return w.data
    }

    /// The JPEG inside a Panasonic live view payload (it follows a small header).
    static func extractJPEG(_ data: Data) -> Data? {
        let marker = Data([0xFF, 0xD8, 0xFF])
        guard let r = data.range(of: marker) else { return nil }
        return data.subdata(in: r.lowerBound..<data.endIndex)
    }
}

struct PTPReply {
    let code: UInt16
    let params: [UInt32]
    let data: Data

    init(response: Data, data: Data) {
        let r = ByteReader(response)
        code = r.u16(6)
        let length = min(r.count, Int(r.u32(0)))
        let n = max(0, (length - 12) / 4)
        params = (0..<n).map { r.u32(12 + $0 * 4) }
        self.data = data
    }

    var ok: Bool { code == PTPCode.ok }
}

struct PTPEvent {
    let code: UInt16
    let params: [UInt32]

    init?(_ data: Data) {
        let r = ByteReader(data)
        guard r.count >= 12 else { return nil }
        code = r.u16(6)
        let length = min(r.count, Int(r.u32(0)))
        let n = max(0, (length - 12) / 4)
        params = (0..<n).map { r.u32(12 + $0 * 4) }
    }
}

/// The parts of a PTP ObjectInfo dataset we need.
struct PTPObjectInfo {
    let format: UInt16
    let size: UInt32
    let filename: String

    var isFolder: Bool { format == 0x3001 }

    init?(_ data: Data) {
        let r = ByteReader(data)
        guard r.count >= 53 else { return nil }
        format = r.u16(4)
        size = r.u32(8)
        filename = r.ptpString(52)
    }
}

/// A Panasonic live view size: the GH5 offers 640×480, 960×720 and 1280×960 at 30 Hz.
struct LiveViewFormat: Equatable {
    var height: UInt16
    var width: UInt16
    var x: UInt16
    var freq: UInt16

    var area: Int { Int(width) * Int(height) }

    static func parseList(_ data: Data) -> [LiveViewFormat] {
        let r = ByteReader(data)
        let count = Int(r.u16(8))
        let size = Int(r.u16(10))
        guard size >= 8 else { return [] }
        return (0..<count).compactMap { i in
            let o = 12 + i * size
            guard o + 8 <= r.count else { return nil }
            return LiveViewFormat(height: r.u16(o), width: r.u16(o + 2), x: r.u16(o + 4), freq: r.u16(o + 6))
        }
    }

    static func parseCurrent(_ data: Data) -> LiveViewFormat? {
        let r = ByteReader(data)
        guard r.count >= 16 else { return nil }
        return LiveViewFormat(height: r.u16(8), width: r.u16(10), x: r.u16(12), freq: r.u16(14))
    }

    var setPayload: Data {
        var w = ByteWriter()
        w.u32(0x0d80_0011)
        w.u32(8)
        w.u16(height); w.u16(width); w.u16(x); w.u16(freq)
        return w.data
    }
}
