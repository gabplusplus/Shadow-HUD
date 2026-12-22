// The real keyboard. This is the only file that opens a USB device.
import Foundation
import IOKit.hid

final class USBLink: Link {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0), device: IOHIDDevice, clock = ContinuousClock(), start: ContinuousClock.Instant
    init() throws {
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: 0x3151, kIOHIDProductIDKey: 0x4015,
            kIOHIDPrimaryUsagePageKey: 0xFFFF, kIOHIDPrimaryUsageKey: 2] as CFDictionary)
        let found = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        guard let d = found.first else { throw Failure("No Shadow-X keyboard found on USB.") }
        guard found.count == 1 else { throw Failure("More than one Shadow-X is connected. Leave only one plugged in.") }
        let e = IOHIDDeviceOpen(d, 0)
        guard e == kIOReturnSuccess else { throw Failure(String(format: "macOS did not open the keyboard (error %08x).", e)) }
        device = d; start = clock.now
    }
    deinit { IOHIDDeviceClose(device, 0) }
    private func lost(_ e: IOReturn) -> Failure { Failure(String(format: "The connection to the keyboard was lost (error %08x).", e), waiting: true) }
    func send(_ packet: [UInt8]) throws {
        precondition(packet.count == 64)
        let e = IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0, packet, 64); guard e == kIOReturnSuccess else { throw lost(e) }
    }
    func read() throws -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 64), n = 64
        let e = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0, &b, &n); guard e == kIOReturnSuccess, n == 64 else { throw lost(e) }
        return b
    }
    func sleep(_ ms: Int) { usleep(UInt32(ms) * 1000) }
    func slept() -> Int { Int((clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) &- clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000) }
    func now() -> Int { let c = (clock.now - start).components; return Int(c.seconds) * 1000 + Int(c.attoseconds / 1_000_000_000_000_000) }
}
func connect() throws -> Link { try USBLink() }
let lockName = "shadowx-screenfw.lock"
