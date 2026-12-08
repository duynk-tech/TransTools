import Foundation

/// Temperatures from the Mac's own sensors (Apple Silicon), read without admin rights.
///
/// macOS no longer puts the battery temperature in `ioreg` on newer Macs, but the sensors are
/// still published through the HID event system: "gas gauge battery" for the battery and
/// "PMU tdie…" for the chip dies. The functions are private, so they are looked up at runtime
/// and everything returns nil when they are missing (Intel Macs, future macOS).
enum TemperatureSensors {
    struct Reading: Equatable {
        var batteryC: Double?
        var chipC: Double?
    }

    private typealias CreateFn = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias SetMatchingFn = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias CopyServicesFn = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias CopyPropertyFn = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
    private typealias CopyEventFn = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias FloatValueFn = @convention(c) (AnyObject, Int32) -> Double

    private static let temperatureEvent: Int64 = 15

    /// Every sensor as (name, °C).
    static func readAll() -> [(name: String, celsius: Double)] {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW),
              let createPtr = dlsym(handle, "IOHIDEventSystemClientCreate"),
              let matchingPtr = dlsym(handle, "IOHIDEventSystemClientSetMatching"),
              let servicesPtr = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
              let propertyPtr = dlsym(handle, "IOHIDServiceClientCopyProperty"),
              let eventPtr = dlsym(handle, "IOHIDServiceClientCopyEvent"),
              let floatPtr = dlsym(handle, "IOHIDEventGetFloatValue") else { return [] }
        let create = unsafeBitCast(createPtr, to: CreateFn.self)
        let setMatching = unsafeBitCast(matchingPtr, to: SetMatchingFn.self)
        let copyServices = unsafeBitCast(servicesPtr, to: CopyServicesFn.self)
        let copyProperty = unsafeBitCast(propertyPtr, to: CopyPropertyFn.self)
        let copyEvent = unsafeBitCast(eventPtr, to: CopyEventFn.self)
        let floatValue = unsafeBitCast(floatPtr, to: FloatValueFn.self)

        guard let client = create(kCFAllocatorDefault)?.takeRetainedValue() else { return [] }
        // Apple vendor page, temperature sensor usage.
        _ = setMatching(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        guard let services = copyServices(client)?.takeRetainedValue() as? [AnyObject] else { return [] }
        return services.compactMap { service in
            guard let name = copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String,
                  let event = copyEvent(service, temperatureEvent, 0, 0)?.takeRetainedValue() else { return nil }
            return (name, floatValue(event, Int32(temperatureEvent << 16)))
        }
    }

    static func read() -> Reading { summarize(readAll()) }

    /// Battery: average of the battery gauge sensors. Chip: the hottest die.
    /// Out-of-range values (unused sensors report about -1 °C) are ignored.
    static func summarize(_ readings: [(name: String, celsius: Double)]) -> Reading {
        let plausible = readings.filter { (5...110).contains($0.celsius) }
        let battery = plausible.filter { $0.name.localizedCaseInsensitiveContains("battery") }.map(\.celsius)
        let dies = plausible.filter { $0.name.contains("tdie") }.map(\.celsius)
        func rounded(_ value: Double) -> Double { (value * 10).rounded() / 10 }
        return Reading(batteryC: battery.isEmpty ? nil : rounded(battery.reduce(0, +) / Double(battery.count)),
                       chipC: dies.max().map(rounded))
    }
}
