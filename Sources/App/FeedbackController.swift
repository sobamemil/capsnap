import AppKit
import Core
import Foundation
import QuartzCore

/// Plays the short synthesized switch tick and the aligned trackpad haptic.
@MainActor
final class FeedbackController {
    enum Kind: Equatable {
        case language
        case capsLockOn
        case capsLockOff
    }

    private static let sampleRate = 48_000
    private static let durationMs = 24.0
    private static let frequencyHz = 1_800.0
    private static let attackMs = 0.5
    private static let decayTauMs = 4.0
    private static let fadeOutMs = 2.0
    private static let peakDBFS = -24.0
    private static let minimumIntervalMs = 60.0

    private var tickSound: NSSound?
    private var lastFeedbackStartMs: Double = -.infinity

    init() {
        tickSound = NSSound(data: Self.makeTickWAV())
    }

    func play(mode: SwitchFeedbackMode, kind: Kind) {
        guard mode != .none else { return }

        let nowMs = CACurrentMediaTime() * 1_000.0
        guard nowMs - lastFeedbackStartMs >= Self.minimumIntervalMs else { return }
        lastFeedbackStartMs = nowMs

        if mode.playsSound {
            playTick()
        }
        if mode.triggersHaptic {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    private func playTick() {
        if tickSound == nil {
            tickSound = NSSound(data: Self.makeTickWAV())
        }
        guard let tickSound else { return }
        if tickSound.isPlaying {
            tickSound.stop()
        }
        tickSound.currentTime = 0
        _ = tickSound.play()
    }

    private static func makeTickWAV() -> Data {
        let sampleCount = Int((durationMs / 1_000.0 * Double(sampleRate)).rounded())
        let peak = pow(10.0, peakDBFS / 20.0)
        let fadeStartMs = durationMs - fadeOutMs

        var samples = [Int16](repeating: 0, count: sampleCount)
        for index in 0..<sampleCount {
            let timeMs = Double(index) / Double(sampleRate) * 1_000.0
            let envelope: Double
            if timeMs < attackMs {
                envelope = timeMs / attackMs
            } else {
                envelope = exp(-(timeMs - attackMs) / decayTauMs)
            }
            let fade: Double
            if timeMs > fadeStartMs {
                fade = max(0, (durationMs - timeMs) / fadeOutMs)
            } else {
                fade = 1
            }
            let phase = 2.0 * Double.pi * frequencyHz * timeMs / 1_000.0
            let value = sin(phase) * envelope * fade * peak
            samples[index] = Int16((value * 32_767.0).rounded())
        }

        let dataBytes = sampleCount * MemoryLayout<Int16>.size
        var data = Data(capacity: 44 + dataBytes)
        data.append(contentsOf: Array("RIFF".utf8))
        data.appendLE(UInt32(36 + dataBytes))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        data.appendLE(UInt32(16))
        data.appendLE(UInt16(1)) // PCM
        data.appendLE(UInt16(1)) // mono
        data.appendLE(UInt32(sampleRate))
        data.appendLE(UInt32(sampleRate * 2))
        data.appendLE(UInt16(2))
        data.appendLE(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        data.appendLE(UInt32(dataBytes))
        for sample in samples {
            data.appendLE(UInt16(bitPattern: sample))
        }
        return data
    }
}

private extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { bytes in
            append(contentsOf: bytes)
        }
    }
}
