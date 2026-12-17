import Foundation
import IOKit

/// Apple GPU drivers expose cumulative nanoseconds per client. A process may
/// own several clients and lose one between reads, so difference before grouping.
struct GPUProcessUsage {
    struct Reading {
        let pid: pid_t
        let nanoseconds: UInt64
    }

    private var previous: [UInt64: Reading] = [:]

    mutating func update(_ current: [UInt64: Reading], elapsed: Double) -> [pid_t: Double] {
        defer { previous = current }
        guard elapsed > 0.001 else { return [:] }
        var result: [pid_t: Double] = [:]
        for (id, reading) in current {
            guard let old = previous[id], old.pid == reading.pid,
                  reading.nanoseconds > old.nanoseconds else { continue }
            result[reading.pid, default: 0] += Double(reading.nanoseconds - old.nanoseconds)
                / 10_000_000 / elapsed
        }
        return result
    }

    static func read() -> [UInt64: Reading] {
        var devices: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"),
                                           &devices) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(devices) }
        var result: [UInt64: Reading] = [:]
        while case let device = IOIteratorNext(devices), device != 0 {
            defer { IOObjectRelease(device) }
            var clients: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(device, kIOServicePlane, &clients) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(clients) }
            while case let client = IOIteratorNext(clients), client != 0 {
                defer { IOObjectRelease(client) }
                var properties: Unmanaged<CFMutableDictionary>?
                var id: UInt64 = 0
                guard IOObjectConformsTo(client, "AGXDeviceUserClient") != 0,
                      IORegistryEntryGetRegistryEntryID(client, &id) == KERN_SUCCESS,
                      IORegistryEntryCreateCFProperties(client, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let info = properties?.takeRetainedValue() as? [String: Any],
                      let creator = info["IOUserClientCreator"] as? String, creator.hasPrefix("pid "),
                      let pid = pid_t(creator.dropFirst(4).prefix(while: { $0.isNumber })),
                      let usage = info["AppUsage"] as? [[String: Any]] else { continue }
                let times = usage.compactMap { ($0["accumulatedGPUTime"] as? NSNumber)?.uint64Value }
                if !times.isEmpty {
                    result[id] = Reading(pid: pid, nanoseconds: times.reduce(0, &+))
                }
            }
        }
        return result
    }
}
