import Foundation

/// 校园铃声：工作到点「下课铃」，休息结束「上课铃」。
///
/// 现场合成的 WAV，不依赖外部音频文件，也不读系统提示音：
/// - 下课铃：挂在走廊/树上的铁钟，敲三下「当——当——当——」；
/// - 上课铃：同一口铁钟，敲五下，比下课铃更长，一听就知道是同一套钟。
/// 生成的音频缓存在 `~/Library/Caches/CodexPetEnergy/`，之后直接复用。
enum SchoolBell {
    enum Kind: String, CaseIterable {
        case classOver
        case classStart

        var duration: Double {
            switch self {
            case .classOver: return 4.6
            case .classStart: return 6.4
            }
        }
    }

    static let sampleRate: Double = 44_100
    /// 音色调整后要改这个号，否则旧缓存会被继续播放。
    static let cacheVersion = 3

    static func data(for kind: Kind) -> Data {
        wav(from: render(kind))
    }

    /// 缓存文件路径；首次调用时生成，失败返回 nil，由调用方退回系统提示音。
    static func fileURL(for kind: Kind, directory: URL? = nil) -> URL? {
        let folder = directory ?? FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CodexPetEnergy", isDirectory: true)
        let url = folder.appendingPathComponent("bell-v\(cacheVersion)-\(kind.rawValue).wav")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data(for: kind).write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    // MARK: 合成

    private static func render(_ kind: Kind) -> [Float] {
        var samples = [Float](repeating: 0, count: Int(kind.duration * sampleRate))
        // 一下一下敲，间隔 0.84 秒，让前一下的余音落下去一点再敲。
        let strikes = kind == .classOver ? 3 : 5
        for index in 0..<strikes {
            addIronStrike(&samples,
                          at: 0.02 + Double(index) * 0.84,
                          base: 268,
                          gain: 0.9 - Double(index) * 0.03)
        }
        normalize(&samples, peak: 0.9)
        fadeOut(&samples, seconds: 0.25)
        return samples
    }

    /// 敲一下铁钟：几个非谐的金属分音按不同速度衰减，再加一记极短的锤击噪声。
    /// 低频那根（1×）留得久，是「当——」的余韵；高频那几根掉得快，是敲下去那一瞬的亮。
    private static func addIronStrike(_ samples: inout [Float], at start: Double, base: Double, gain: Double) {
        let offset = Int(start * sampleRate)
        guard offset < samples.count else { return }
        let length = min(Int(3.2 * sampleRate), samples.count - offset)
        guard length > 0 else { return }
        var noise = Noise(state: UInt64(bitPattern: Int64(offset)) &+ 7)
        for index in 0..<length {
            let time = Double(index) / sampleRate
            let attack = min(1, time / 0.0015)
            var value = 0.0
            value += 1.00 * sin(2 * .pi * base * time) * exp(-time / 1.5)
            value += 0.70 * sin(2 * .pi * base * 2.76 * time) * exp(-time / 0.9)
            value += 0.45 * sin(2 * .pi * base * 5.40 * time) * exp(-time / 0.5)
            value += 0.30 * sin(2 * .pi * base * 8.93 * time) * exp(-time / 0.3)
            value += 0.60 * noise.next() * exp(-time / 0.004)
            samples[offset + index] += Float(value * attack * gain * 0.30)
        }
    }

    private static func normalize(_ samples: inout [Float], peak: Float) {
        let maximum = samples.reduce(Float(0)) { max($0, abs($1)) }
        guard maximum > 0 else { return }
        let scale = peak / maximum
        for index in samples.indices { samples[index] *= scale }
    }

    /// 尾巴上留 0.25 秒淡出，避免波形被硬切出「咔」的一声。
    private static func fadeOut(_ samples: inout [Float], seconds: Double) {
        let length = min(samples.count, Int(seconds * sampleRate))
        guard length > 1 else { return }
        for index in 0..<length {
            let position = Double(length - index) / Double(length)
            samples[samples.count - length + index] *= Float(position)
        }
    }

    // MARK: WAV 封装

    private static func wav(from samples: [Float]) -> Data {
        var data = Data(capacity: 44 + samples.count * 2)
        let bytesPerSample = 2
        let dataSize = UInt32(samples.count * bytesPerSample)
        data.append(contentsOf: Array("RIFF".utf8))
        data.append(littleEndian: 36 + dataSize)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        data.append(littleEndian: UInt32(16))
        data.append(littleEndian: UInt16(1))                       // PCM
        data.append(littleEndian: UInt16(1))                       // 单声道
        data.append(littleEndian: UInt32(sampleRate))
        data.append(littleEndian: UInt32(sampleRate) * 2)          // 字节率
        data.append(littleEndian: UInt16(bytesPerSample))          // 块对齐
        data.append(littleEndian: UInt16(16))                      // 位深
        data.append(contentsOf: Array("data".utf8))
        data.append(littleEndian: dataSize)
        for sample in samples {
            let clamped = max(-1, min(1, sample))
            data.append(littleEndian: UInt16(bitPattern: Int16(clamped * 32_767)))
        }
        return data
    }
}

/// 极简线性同余噪声：只需要「听起来像锤子」的白噪声，不必用系统随机数。
private struct Noise {
    var state: UInt64

    mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(Int64(bitPattern: state >> 11)) / Double(1 << 53) * 2 - 1
    }
}

private extension Data {
    mutating func append(littleEndian value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
    }

    mutating func append(littleEndian value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
