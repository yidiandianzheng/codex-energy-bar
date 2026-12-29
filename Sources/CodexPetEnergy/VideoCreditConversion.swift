import Darwin
import Foundation

struct VideoCreditConversion: Codable, Equatable {
    var paidCNY: Double
    var receivedCredits: Double

    var isValid: Bool {
        paidCNY.isFinite && paidCNY > 0 && receivedCredits.isFinite && receivedCredits > 0
    }

    func yuan(for credits: Double?) -> Double? {
        guard isValid, let credits, credits.isFinite, credits >= 0 else { return nil }
        if credits == 0 { return 0 }
        // Scale separately so even very large or small but representable results survive.
        let amount = Double(sign: .plus, exponent: credits.exponent + paidCNY.exponent - receivedCredits.exponent,
                            significand: credits.significand * paidCNY.significand / receivedCredits.significand)
        return amount.isFinite && amount > 0 ? amount : nil
    }
}

enum VideoCreditConversionStore {
    static let didSave = Notification.Name("video-credit-conversions-saved")
    typealias Ratios = [String: VideoCreditConversion]

    private struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ description: String) { errorDescription = description }
    }

    private struct Archive: Codable {
        var version: Int
        var ratios: Ratios
    }

    private static func location() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            .appendingPathComponent("CodexPetEnergy/video-credit-conversions.json")
    }

    private static func validate(_ ratios: Ratios) throws {
        guard ratios.allSatisfy({ VideoPlatformKind(rawValue: $0.key) != nil && $0.value.isValid }) else {
            throw Problem("平台、实付人民币或到账积分无效。")
        }
    }

    static func load() throws -> Ratios { try load(from: location()) }

    static func load(from file: URL) throws -> Ratios {
        let handle: FileHandle
        do { handle = try FileHandle(forReadingFrom: file) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain &&
            [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) { return [:] }
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: 16_385) ?? Data()
        guard bytes.count <= 16_384 else { throw Problem("本机充值比例文件过大。") }
        let archive = try JSONDecoder().decode(Archive.self, from: bytes)
        guard archive.version == 1 else { throw Problem("本机充值比例文件版本不兼容。") }
        try validate(archive.ratios)
        return archive.ratios
    }

    static func save(_ ratios: Ratios) throws { try save(ratios, to: location()) }

    static func save(_ ratios: Ratios, replacing expected: Ratios) throws {
        try save(ratios, to: location(), replacing: expected)
        NotificationCenter.default.post(name: didSave, object: nil)
    }

    static func save(_ ratios: Ratios, to file: URL, replacing expected: Ratios? = nil) throws {
        try validate(ratios)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let lock = open(file.appendingPathExtension("lock").path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard lock >= 0 else { throw Problem("无法打开充值比例写入锁。") }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Problem("充值比例正在保存，请重新读取。") }
        let stored = try load(from: file)
        if let expected {
            guard stored == expected else { throw Problem("本机充值比例已更新，请重新读取后再保存。") }
        } else if stored.contains(where: { ratios[$0.key] != $0.value }) {
            throw Problem("修改已有充值比例前请重新读取。")
        }
        let archive = Archive(version: 1, ratios: ratios)
        try JSONEncoder().encode(archive).write(to: file, options: .atomic)
    }
}
