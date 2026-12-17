import Foundation
import IOKit

/// Queue-confined SMC transport. Each collector owns its connection and buffers.
final class SMCClient {
    private var connection: io_connect_t = 0
    var isOpen: Bool { connection != 0 }
    private(set) var setupFailure: String?
    /// Request and reply buffers are held for the life of the collector so the sampling
    /// path allocates nothing.
    private var request: UnsafeMutableRawPointer?
    private var reply: UnsafeMutableRawPointer?

    init() {
        request = .allocate(byteCount: Layout.size, alignment: 16)
        reply = .allocate(byteCount: Layout.size, alignment: 16)

        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else {
            setupFailure = "no AppleSMC service on this machine"
            return
        }
        let opened = IOServiceOpen(service, mach_task_self_, 0, &connection)
        IOObjectRelease(service)
        guard opened == kIOReturnSuccess else {
            connection = 0
            setupFailure = String(format: "AppleSMC could not be opened (0x%08x)", opened)
            return
        }

    }

    deinit {
        if connection != 0 {
            IOServiceClose(connection)
            connection = 0
        }
        request?.deallocate()
        reply?.deallocate()
    }

    /// Byte offsets into the 80-byte `AppleSMC` request/reply struct. Expressed as raw
    /// offsets rather than a Swift struct because Swift makes no guarantee that its
    /// field layout matches the C one the kernel expects, and getting that wrong would
    /// silently read the wrong bytes instead of failing.
    private enum Layout {
        static let size = 80
        static let key = 0
        static let dataSize = 28
        static let dataType = 32
        static let result = 40
        static let command = 42
        static let index = 44
        static let payload = 48
        static let payloadCapacity = 32
    }

    private enum Command {
        static let read: UInt8 = 5
        static let keyByIndex: UInt8 = 8
        static let keyInfo: UInt8 = 9
    }

    static let decodableSizes: Set<UInt32> = [1, 2, 4]

    /// Issues one SMC transaction. Returns false when the kernel call fails or the SMC
    /// itself reports a non-zero result — an unknown key lands here, which is exactly
    /// how this degrades on hardware whose key set differs.
    @discardableResult
    private func transact(key: UInt32, command: UInt8,
                          dataSize: UInt32 = 0, dataType: UInt32 = 0, index: UInt32 = 0) -> Bool {
        guard let request, let reply, connection != 0 else { return false }

        memset(request, 0, Layout.size)
        request.storeBytes(of: key, toByteOffset: Layout.key, as: UInt32.self)
        request.storeBytes(of: dataSize, toByteOffset: Layout.dataSize, as: UInt32.self)
        request.storeBytes(of: dataType, toByteOffset: Layout.dataType, as: UInt32.self)
        request.storeBytes(of: command, toByteOffset: Layout.command, as: UInt8.self)
        request.storeBytes(of: index, toByteOffset: Layout.index, as: UInt32.self)

        var replySize = Layout.size
        let kr = IOConnectCallStructMethod(connection, 2, request, Layout.size, reply, &replySize)
        guard kr == kIOReturnSuccess, replySize == Layout.size else { return false }
        return reply.loadUnaligned(fromByteOffset: Layout.result, as: UInt8.self) == 0
    }

    func keyCount() -> UInt32? {
        guard let key = Self.fourCharCode("#KEY"), let info = keyInfo(for: key),
              transact(key: key, command: Command.read, dataSize: info.size, dataType: info.type),
              let reply, info.size == 4 else { return nil }
        // The directory size is one of the few big-endian payloads the SMC returns.
        return UInt32(bigEndian: reply.loadUnaligned(fromByteOffset: Layout.payload, as: UInt32.self))
    }

    func keyName(at index: UInt32) -> String? {
        guard transact(key: 0, command: Command.keyByIndex, index: index), let reply else { return nil }
        return Self.string(from: reply.loadUnaligned(fromByteOffset: Layout.key, as: UInt32.self))
    }

    func keyInfo(for key: UInt32) -> (size: UInt32, type: UInt32)? {
        guard transact(key: key, command: Command.keyInfo), let reply else { return nil }
        let size = reply.loadUnaligned(fromByteOffset: Layout.dataSize, as: UInt32.self)
        let type = reply.loadUnaligned(fromByteOffset: Layout.dataType, as: UInt32.self)
        guard size > 0, size <= UInt32(Layout.payloadCapacity) else { return nil }
        return (size, type)
    }

    func read(key: UInt32, dataSize: UInt32, dataType: UInt32) -> Double? {
        guard transact(key: key, command: Command.read, dataSize: dataSize, dataType: dataType),
              let reply else { return nil }
        let payload = reply.advanced(by: Layout.payload)

        switch Self.string(from: dataType) {
        case "flt ":
            guard dataSize == 4 else { return nil }
            let value = Double(Float(bitPattern: UInt32(littleEndian:
                payload.loadUnaligned(as: UInt32.self))))
            return value.isFinite ? value : nil
        case "ui8 ", "ui8":
            guard dataSize == 1 else { return nil }
            return Double(payload.loadUnaligned(as: UInt8.self))
        case "ui16":
            guard dataSize == 2 else { return nil }
            return Double(UInt16(bigEndian: payload.loadUnaligned(as: UInt16.self)))
        case "sp78":
            // Intel-era signed 8.8 fixed point, kept so legacy CPU/GPU keys decode.
            guard dataSize == 2 else { return nil }
            return Double(Int16(bigEndian: payload.loadUnaligned(as: Int16.self))) / 256.0
        default:
            return nil
        }
    }

    static func fourCharCode(_ name: String) -> UInt32? {
        let bytes = Array(name.utf8)
        guard bytes.count == 4 else { return nil }
        return bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }

    private static func string(from code: UInt32) -> String {
        let bytes = [UInt8(truncatingIfNeeded: code >> 24), UInt8(truncatingIfNeeded: code >> 16),
                     UInt8(truncatingIfNeeded: code >> 8), UInt8(truncatingIfNeeded: code)]
        guard bytes.allSatisfy({ $0 >= 0x20 && $0 < 0x7f }) else { return "" }
        return String(decoding: bytes, as: UTF8.self)
    }
}
