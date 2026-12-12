import Accelerate
import Foundation

// Each row describes the spectral shape of 32 ms of audio. No waveform is saved.
typealias PhraseTake = [[Float]]

struct PhraseVoice: Codable, Equatable, Sendable {
    static let takeCount = 6
    var examples: [PhraseTake]
    var threshold: Float
    var live = false

    init?(_ examples: [PhraseTake]) {
        guard examples.count == Self.takeCount, examples.allSatisfy(Self.valid) else { return nil }
        self.examples = examples
        let neighbors = examples.indices.map { i in
            examples.indices.filter { $0 != i }.map { Self.distance(examples[i], examples[$0]) }.sorted()[1]
        }
        threshold = min(0.22, max(0.07, neighbors.sorted()[4] * 1.1))
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let samples = try values.decode([PhraseTake].self, forKey: .examples)
        guard let validated = Self(samples) else {
            throw DecodingError.dataCorruptedError(forKey: .examples, in: values, debugDescription: "Expected six complete acoustic phrase templates.")
        }
        self = validated
        live = try values.decode(Bool.self, forKey: .live)
    }

    static func valid(_ take: PhraseTake) -> Bool {
        (5...94).contains(take.count) && take.allSatisfy { $0.count == 16 && $0.allSatisfy(\.isFinite) }
    }

    // Compare time-normalized spectral trajectories, preserving the order of sounds.
    static func distance(_ a: PhraseTake, _ b: PhraseTake, suffix: Int? = nil) -> Float {
        let length = suffix ?? a.count
        let start = a.count - length
        var cost: Float = 0
        for i in 0..<16 {
            let x = a[start + i * (length - 1) / 15]
            let y = b[i * (b.count - 1) / 15]
            var similarity: Float = 0
            vDSP_dotpr(x, 1, y, 1, &similarity, 16)
            cost += 1 - similarity
        }
        return cost / 16
    }

    func matches(_ history: PhraseTake) -> Bool {
        var votes = 0
        for sample in examples {
            for speed in [0.85, 1.0, 1.18] {
                let length = Int(Double(sample.count) * speed)
                guard length > 0, history.count >= length else { continue }
                if Self.distance(history, sample, suffix: length) <= threshold {
                    votes += 1
                    break
                }
            }
            if votes >= 2 { return true }
        }
        return false
    }
}

// Produce consistent 8 kHz analysis frames from each device's native rate.
final class PhraseFeatures {
    private var phase = 0.0
    private var sum: Float = 0
    private var count = 0
    private var frame: [Float] = []
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: 256, isHalfWindow: false)
    private let fft = try! vDSP.DiscreteFourierTransform(count: 256, direction: .forward, transformType: .complexComplex, ofType: Float.self)
    private let zeros = [Float](repeating: 0, count: 256)
    private let edges = [2, 4, 6, 8, 11, 14, 18, 22, 27, 33, 40, 48, 58, 70, 84, 102, 128]

    func process(_ samples: [Float], rate: Double, receive: ([Float], Float) -> Void) {
        for x in samples {
            sum += x
            count += 1
            phase += 8000
            guard phase >= rate else { continue }
            phase -= rate
            frame.append(sum / Float(count))
            sum = 0
            count = 0
            guard frame.count == 256 else { continue }
            let spectrum = fft.transform(real: vDSP.multiply(frame, window), imaginary: zeros)
            let power = vDSP.add(vDSP.square(spectrum.real), vDSP.square(spectrum.imaginary))
            var bands = zip(edges, edges.dropFirst()).map { lo, hi in
                log(max(0.00000001, power[lo..<hi].reduce(0, +) / Float(hi - lo)))
            }
            let mean = vDSP.sum(bands) / Float(bands.count)
            bands = bands.map { $0 - mean }
            let norm = max(0.0001, sqrt(vDSP.sumOfSquares(bands)))
            receive(bands.map { $0 / norm }, vDSP.rootMeanSquare(frame))
            frame.removeAll(keepingCapacity: true)
        }
    }
}

// Single producer, single consumer. Discard stale batches after an interrupted UI poll.
final class PhraseInput: @unchecked Sendable {
    private let lock = NSLock()
    private var enabled = false
    private var samples: [Float] = []
    private var rate = 0.0
    private var gap = false

    func offer(_ data: UnsafePointer<Float>, count: Int, rate: Double) {
        lock.withLock {
            guard enabled else { return }
            if (self.rate != 0 && self.rate != rate) || samples.count + count > Int(rate * 0.5) {
                samples.removeAll(keepingCapacity: true)
                gap = true
            }
            self.rate = rate
            samples.append(contentsOf: UnsafeBufferPointer(start: data, count: count))
        }
    }

    func drain(enabled: Bool) -> ([Float], Double, Bool) {
        lock.withLock {
            self.enabled = enabled
            defer { samples = []; gap = false }
            return (enabled ? samples : [], rate, gap)
        }
    }
}
