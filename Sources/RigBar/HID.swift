import Foundation
import IOKit.hid

enum HIDError: Error, CustomStringConvertible {
    case notFound(String)
    case openFailed(String, IOReturn)
    case io(String, IOReturn)
    case timeout(String)
    case invalid(String)

    var description: String {
        switch self {
        case .notFound(let what): return "\(what) not found. Is it plugged in?"
        case .openFailed(let what, let r): return "Couldn't open \(what) (IOReturn 0x\(String(UInt32(bitPattern: r), radix: 16))). If macOS asked for Input Monitoring, allow it and retry."
        case .io(let what, let r): return "\(what) failed (IOReturn 0x\(String(UInt32(bitPattern: r), radix: 16)))"
        case .timeout(let what): return "Timed out waiting for \(what)"
        case .invalid(let what): return what
        }
    }
}

/// Thin wrapper over one IOHIDDevice (one USB HID interface).
/// Opens non-exclusively, so macOS keeps using the device normally.
final class HIDDevice {
    let device: IOHIDDevice
    let label: String
    private let inputBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1024)
    private var pending: [[UInt8]] = []
    private let runLoop: CFRunLoop = CFRunLoopGetCurrent()

    /// Finds the interface of a device that carries the given usage page/usage
    /// among its top-level collections (not only the primary one).
    init(vendor: Int, product: Int, usagePage: Int, usage: Int, label: String) throws {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [
            kIOHIDVendorIDKey: vendor,
            kIOHIDProductIDKey: product,
            kIOHIDDeviceUsagePageKey: usagePage,
            kIOHIDDeviceUsageKey: usage,
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>, let dev = devices.first else {
            throw HIDError.notFound(label)
        }
        device = dev
        self.label = label

        let r = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard r == kIOReturnSuccess else { throw HIDError.openFailed(label, r) }

        IOHIDDeviceScheduleWithRunLoop(device, runLoop, CFRunLoopMode.defaultMode.rawValue)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(device, inputBuffer, 1024, { ctx, _, _, _, _, report, length in
            guard let ctx else { return }
            let me = Unmanaged<HIDDevice>.fromOpaque(ctx).takeUnretainedValue()
            me.pending.append(Array(UnsafeBufferPointer(start: report, count: length)))
        }, ctx)
    }

    deinit {
        IOHIDDeviceUnscheduleFromRunLoop(device, runLoop, CFRunLoopMode.defaultMode.rawValue)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        inputBuffer.deallocate()
    }

    func intProperty(_ key: String) -> Int? {
        IOHIDDeviceGetProperty(device, key as CFString) as? Int
    }

    /// For devices with numbered reports, `data[0]` must be the report ID.
    /// For devices without report IDs, pass `reportID: 0` and no ID byte.
    func setReport(_ type: IOHIDReportType, reportID: Int, _ data: [UInt8]) throws {
        let r = data.withUnsafeBufferPointer {
            IOHIDDeviceSetReport(device, type, CFIndex(reportID), $0.baseAddress!, $0.count)
        }
        guard r == kIOReturnSuccess else { throw HIDError.io("\(label): set report 0x\(String(reportID, radix: 16))", r) }
    }

    func getFeature(reportID: Int, length: Int) throws -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: length)
        buf[0] = UInt8(reportID)
        var len = CFIndex(length)
        let r = buf.withUnsafeMutableBufferPointer {
            IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, CFIndex(reportID), $0.baseAddress!, &len)
        }
        guard r == kIOReturnSuccess else { throw HIDError.io("\(label): get feature 0x\(String(reportID, radix: 16))", r) }
        return Array(buf.prefix(len))
    }

    func clearInput() { pending.removeAll() }

    func readInput(timeout: TimeInterval) -> [UInt8]? {
        let deadline = Date().addingTimeInterval(timeout)
        while pending.isEmpty && Date() < deadline {
            CFRunLoopRunInMode(.defaultMode, 0.01, true)
        }
        return pending.isEmpty ? nil : pending.removeFirst()
    }
}

/// Lets Ctrl-C end a long-running loop cleanly instead of killing the process mid-write.
enum Interrupt {
    nonisolated(unsafe) static var requested = false
    nonisolated(unsafe) private static var source: DispatchSourceSignal?

    static func install() {
        signal(SIGINT, SIG_IGN)
        let s = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        s.setEventHandler { requested = true }
        s.resume()
        source = s
    }
}

func hex(_ bytes: some Sequence<UInt8>) -> String {
    bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
}
