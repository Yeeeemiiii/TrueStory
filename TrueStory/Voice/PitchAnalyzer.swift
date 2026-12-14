import AVFoundation

/// The melody of a recording: how high or low the voice is over time.
/// Yoruba is a tone language, so this line shows the high, mid and low tones.
struct PitchTrack {
    /// One value per 10 ms. In semitones above (+) or below (−) the speaker's usual pitch;
    /// nil where there is no voice (silence, or sounds like s and f).
    var semitones: [Double?]
    var frameDuration: Double

    var hasVoice: Bool { semitones.contains { $0 != nil } }
}

/// The two melodies side by side, stretched to the same length.
struct ToneComparison {
    var reference: [Double?]
    var attempt: [Double?]
    /// 0...1, how closely the shapes match. A rough guide, not a grade.
    var match: Double?
}

enum PitchError: LocalizedError {
    case unreadable

    var errorDescription: String? { "TrueStory couldn't read that recording." }
}

enum PitchAnalyzer {
    /// Reads a recording and measures its pitch every 10 ms, on the iPad.
    static func track(of url: URL) async throws -> PitchTrack {
        try await Task.detached(priority: .userInitiated) {
            let (samples, sampleRate) = try PitchAnalyzer.readMono(url)
            return PitchAnalyzer.analyze(samples, sampleRate: sampleRate)
        }.value
    }

    /// Lines both melodies up (allowing for speaking faster or slower) and scores how alike they are.
    static func compare(reference: PitchTrack, attempt: PitchTrack, points: Int = 120) -> ToneComparison {
        let ref = resample(trimmed(reference.semitones), to: points)
        let att = resample(trimmed(attempt.semitones), to: points)
        let refFilled = interpolate(ref)
        let attFilled = interpolate(att)
        var match: Double?
        if let a = refFilled, let b = attFilled {
            let distance = dtwMeanDistance(a, b, band: max(6, points / 6))
            // About 4 semitones off on average counts as "not alike".
            match = max(0, min(1, 1 - distance / 4))
        }
        return ToneComparison(reference: ref, attempt: att, match: match)
    }

    // MARK: Reading audio

    private static func readMono(_ url: URL) throws -> ([Float], Double) {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            throw PitchError.unreadable
        }
        try file.read(into: buffer)
        guard let channel = buffer.floatChannelData?[0] else { throw PitchError.unreadable }
        let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        return (samples, format.sampleRate)
    }

    // MARK: Pitch detection (YIN)

    private static func analyze(_ input: [Float], sampleRate inputRate: Double) -> PitchTrack {
        // Work at about 11 kHz: plenty for a voice, and fast.
        let factor = max(1, Int(inputRate / 11_025))
        let rate = inputRate / Double(factor)
        var x = [Float](repeating: 0, count: input.count / factor)
        for i in 0..<x.count {
            var sum: Float = 0
            for j in 0..<factor { sum += input[i * factor + j] }
            x[i] = sum / Float(factor)
        }

        let window = Int(rate * 0.04)              // 40 ms
        let hop = max(1, Int(rate * 0.01))         // 10 ms
        let minLag = Int(rate / 500)               // up to 500 Hz
        let maxLag = Int(rate / 65)                // down to 65 Hz
        guard x.count > window + maxLag + 1 else { return PitchTrack(semitones: [], frameDuration: 0.01) }

        let starts = Array(stride(from: 0, to: x.count - window - maxLag - 1, by: hop))
        var energies = [Float](repeating: 0, count: starts.count)
        for (n, start) in starts.enumerated() {
            var e: Float = 0
            for j in start..<(start + window) { e += x[j] * x[j] }
            energies[n] = (e / Float(window)).squareRoot()
        }
        let loudest = energies.max() ?? 0
        let gate = max(loudest * 0.1, 0.003)

        var hertz = [Double?](repeating: nil, count: starts.count)
        var diff = [Float](repeating: 0, count: maxLag + 1)
        x.withUnsafeBufferPointer { xs in
            for (n, start) in starts.enumerated() where energies[n] >= gate {
                // Difference function.
                for lag in 1...maxLag {
                    var sum: Float = 0
                    for j in start..<(start + window) {
                        let d = xs[j] - xs[j + lag]
                        sum += d * d
                    }
                    diff[lag] = sum
                }
                // Cumulative mean normalized difference.
                var running: Float = 0
                var best: Int?
                for lag in 1...maxLag {
                    running += diff[lag]
                    diff[lag] = running > 0 ? diff[lag] * Float(lag) / running : 1
                }
                var lag = minLag
                while lag <= maxLag {
                    if diff[lag] < 0.15 {
                        while lag + 1 <= maxLag && diff[lag + 1] < diff[lag] { lag += 1 }
                        best = lag
                        break
                    }
                    lag += 1
                }
                guard let tau = best else { continue }
                // Parabolic interpolation for a smoother line.
                var refined = Double(tau)
                if tau > 1 && tau < maxLag {
                    let a = Double(diff[tau - 1]), b = Double(diff[tau]), c = Double(diff[tau + 1])
                    let denominator = a - 2 * b + c
                    if abs(denominator) > 1e-9 { refined += 0.5 * (a - c) / denominator }
                }
                hertz[n] = rate / refined
            }
        }

        // Smooth small glitches, then express as semitones around the speaker's usual pitch.
        let smoothed = medianFilter(hertz, radius: 2)
        let voiced = smoothed.compactMap { $0 }.sorted()
        guard !voiced.isEmpty else { return PitchTrack(semitones: smoothed.map { _ in nil }, frameDuration: Double(hop) / rate) }
        let median = voiced[voiced.count / 2]
        let semitones = smoothed.map { value -> Double? in
            guard let value else { return nil }
            let st = 12 * log2(value / median)
            return abs(st) > 14 ? nil : st // ignore octave errors
        }
        return PitchTrack(semitones: semitones, frameDuration: Double(hop) / rate)
    }

    private static func medianFilter(_ values: [Double?], radius: Int) -> [Double?] {
        values.indices.map { i in
            guard values[i] != nil else { return nil }
            let lower = max(0, i - radius), upper = min(values.count - 1, i + radius)
            let window = values[lower...upper].compactMap { $0 }.sorted()
            return window[window.count / 2]
        }
    }

    // MARK: Comparing

    /// Drops silence at the start and end.
    private static func trimmed(_ values: [Double?]) -> [Double?] {
        guard let first = values.firstIndex(where: { $0 != nil }),
              let last = values.lastIndex(where: { $0 != nil }) else { return [] }
        return Array(values[first...last])
    }

    private static func resample(_ values: [Double?], to count: Int) -> [Double?] {
        guard !values.isEmpty else { return [] }
        return (0..<count).map { i in
            let position = Double(i) / Double(max(count - 1, 1)) * Double(values.count - 1)
            return values[Int(position.rounded())]
        }
    }

    /// Fills gaps (unvoiced sounds) with straight lines; nil if there's too little voice.
    private static func interpolate(_ values: [Double?]) -> [Double]? {
        let known = values.enumerated().compactMap { index, value in value.map { (index, $0) } }
        guard known.count >= 5 else { return nil }
        var result = [Double](repeating: 0, count: values.count)
        var k = 0
        for i in values.indices {
            while k + 1 < known.count && known[k + 1].0 <= i { k += 1 }
            let (i0, v0) = known[k]
            if i <= i0 || k + 1 >= known.count {
                result[i] = i < known[0].0 ? known[0].1 : v0
            } else {
                let (i1, v1) = known[k + 1]
                result[i] = v0 + (v1 - v0) * Double(i - i0) / Double(i1 - i0)
            }
        }
        return result
    }

    /// Dynamic time warping: the average distance once both lines are lined up in time.
    private static func dtwMeanDistance(_ a: [Double], _ b: [Double], band: Int) -> Double {
        let n = a.count, m = b.count
        let infinity = Double.greatestFiniteMagnitude
        var cost = [[Double]](repeating: [Double](repeating: infinity, count: m + 1), count: n + 1)
        var steps = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        cost[0][0] = 0
        for i in 1...n {
            let center = Int(Double(i) * Double(m) / Double(n))
            let lower = max(1, center - band), upper = min(m, center + band)
            guard lower <= upper else { continue }
            for j in lower...upper {
                let d = abs(a[i - 1] - b[j - 1])
                var best = cost[i - 1][j - 1], bestSteps = steps[i - 1][j - 1]
                if cost[i - 1][j] < best { best = cost[i - 1][j]; bestSteps = steps[i - 1][j] }
                if cost[i][j - 1] < best { best = cost[i][j - 1]; bestSteps = steps[i][j - 1] }
                if best < infinity {
                    cost[i][j] = best + d
                    steps[i][j] = bestSteps + 1
                }
            }
        }
        guard cost[n][m] < infinity, steps[n][m] > 0 else { return 99 }
        return cost[n][m] / Double(steps[n][m])
    }
}
