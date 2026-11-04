import CoreGraphics
import Darwin
import IOKit

/// 通过 IOAVService（Apple Silicon 上的 DCP 通道）对外接显示器做 DDC/CI 读写。
/// 逻辑移植自 waydabber/m1ddc：外接屏的 DCPAVServiceProxy（Location=External）→ IOAVServiceReadI2C/WriteI2C。
enum DDCDisplay {
    static let chipAddress: UInt32 = 0x37
    static let inputAddress: UInt32 = 0x51
    static let luminanceCode: UInt8 = 0x10

    private static let waitMicroseconds: useconds_t = 10_000
    private static let mcdpReadWaitMicroseconds: useconds_t = 50_000
    private static let writeIterations = 2

    @_silgen_name("IOAVServiceCreate")
    private static func ioavServiceCreate(_ allocator: CFAllocator?) -> CFTypeRef?

    @_silgen_name("IOAVServiceCreateWithService")
    private static func ioavServiceCreateWithService(_ allocator: CFAllocator?, _ service: io_service_t) -> CFTypeRef?

    @_silgen_name("IOAVServiceReadI2C")
    private static func ioavServiceReadI2C(_ service: CFTypeRef, _ chipAddress: UInt32, _ offset: UInt32,
                                           _ buffer: UnsafeMutableRawPointer?, _ size: UInt32) -> IOReturn

    @_silgen_name("IOAVServiceWriteI2C")
    private static func ioavServiceWriteI2C(_ service: CFTypeRef, _ chipAddress: UInt32, _ dataAddress: UInt32,
                                            _ data: UnsafeRawPointer?, _ size: UInt32) -> IOReturn

    private typealias CreateInfoDictionaryFn = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?
    private static let coreDisplayInfoDictionaryFn: CreateInfoDictionaryFn? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/CoreDisplay.framework/CoreDisplay", RTLD_NOW),
              let sym = dlsym(handle, "CoreDisplay_DisplayCreateInfoDictionary") else { return nil }
        return unsafeBitCast(sym, to: CreateInfoDictionaryFn.self)
    }()

    struct Luminance {
        var current: Int
        var maximum: Int
    }

    /// 拿到外接显示器对应的 IOAVService；调用方负责 CFRelease。内置屏和虚拟屏返回 nil。
    static func avService(for displayID: CGDirectDisplayID) -> CFTypeRef? {
        guard let info = coreDisplayInfoDictionaryFn?(displayID)?.takeRetainedValue() as? [CFString: Any],
              let location = info["IODisplayLocation" as CFString] as? String else { return nil }
        var adapter = IORegistryEntryCopyFromPath(kIOMainPortDefault, location as CFString)
        guard adapter != 0 else { return nil }
        defer { IOObjectRelease(adapter) }

        var adapterID: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(adapter, &adapterID) == KERN_SUCCESS else { return nil }

        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        guard root != 0, let iterator = ioRecursiveIterator(from: root) else { return nil }
        defer { IOObjectRelease(iterator) }

        var framebufferMatchesDisplay = false
        var service = io_service_t(0)
        repeat {
            service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }

            if IOObjectConformsTo(service, "IOMobileFramebuffer") != 0 {
                var framebufferID: UInt64 = 0
                framebufferMatchesDisplay =
                    IORegistryEntryGetRegistryEntryID(service, &framebufferID) == KERN_SUCCESS
                    && framebufferID == adapterID
                continue
            }
            guard framebufferMatchesDisplay, name(of: service) == "DCPAVServiceProxy" else { continue }

            guard let avService = ioavServiceCreateWithService(kCFAllocatorDefault, service) else { continue }
            guard isExternal(service) else { continue }
            return avService
        } while true
        return nil
    }

    /// 读 VCP 亮度（当前值 / 最大值），失败重试几次，屏幕刚唤醒时第一次读经常为空。
    static func readLuminance(_ service: CFTypeRef, attempts: Int = 3) -> Luminance? {
        for _ in 0..<attempts {
            if let value = read(service, code: luminanceCode) { return value }
        }
        return nil
    }

    /// 写 VCP 亮度值（0...maximum），写入后回读校验。
    @discardableResult
    static func writeLuminance(_ service: CFTypeRef, value: Int) -> Bool {
        var data = [UInt8](repeating: 0, count: 6)
        data[0] = 0x84
        data[1] = 0x03
        data[2] = luminanceCode
        data[3] = UInt8((value >> 8) & 0xFF)
        data[4] = UInt8(value & 0xFF)
        data[5] = 0x6E ^ UInt8(inputAddress) ^ data[0] ^ data[1] ^ data[2] ^ data[3] ^ data[4]
        for _ in 0..<writeIterations {
            usleep(waitMicroseconds)
            let result = data.withUnsafeBufferPointer { buffer in
                ioavServiceWriteI2C(service, chipAddress, inputAddress, buffer.baseAddress, UInt32(data.count))
            }
            if result == KERN_SUCCESS { return true }
        }
        return false
    }

    private static func read(_ service: CFTypeRef, code: UInt8) -> Luminance? {
        var data = [UInt8](repeating: 0, count: 12)
        data[0] = 0x82
        data[1] = 0x01
        data[2] = code
        data[3] = 0x6E ^ data[0] ^ data[1] ^ data[2]
        usleep(waitMicroseconds)
        let byteCount = UInt32(data.count)
        let result = data.withUnsafeMutableBufferPointer { buffer in
            ioavServiceReadI2C(service, chipAddress, inputAddress, buffer.baseAddress, byteCount)
        }
        guard result == KERN_SUCCESS else { return nil }
        let maximum = Int(data[6]) << 8 | Int(data[7])
        let current = Int(data[8]) << 8 | Int(data[9])
        guard maximum > 0, current >= 0, current <= maximum else { return nil }
        return Luminance(current: current, maximum: maximum)
    }

    private static func ioRecursiveIterator(from root: io_registry_entry_t) -> io_iterator_t? {
        var iterator = io_iterator_t(0)
        guard IORegistryEntryCreateIterator(root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS,
              iterator != 0 else { return nil }
        return iterator
    }

    private static func name(of service: io_service_t) -> String {
        var buffer = [CChar](repeating: 0, count: 128)
        guard IORegistryEntryGetName(service, &buffer) == KERN_SUCCESS else { return "" }
        return String(cString: buffer)
    }

    private static func isExternal(_ service: io_service_t) -> Bool {
        guard let location = IORegistryEntrySearchCFProperty(service, kIOServicePlane, "Location" as CFString, kCFAllocatorDefault, IOOptionBits(kIORegistryIterateRecursively)),
              let value = location as? String else { return false }
        return value == "External"
    }
}
