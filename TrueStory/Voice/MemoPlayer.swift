import AVFoundation

/// Plays a recording and reports the current time, so the transcript can highlight along.
@MainActor
final class MemoPlayer: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0

    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var stopAt: TimeInterval?
    private var loadedURL: URL?

    func load(_ url: URL) {
        guard loadedURL != url else { return }
        stop()
        player = try? AVAudioPlayer(contentsOf: url)
        player?.prepareToPlay()
        loadedURL = url
        duration = player?.duration ?? 0
        currentTime = 0
    }

    /// Forgets the loaded file, for example before it's recorded over.
    func unload() {
        stop()
        player = nil
        loadedURL = nil
        duration = 0
    }

    func play() {
        guard let player else { return }
        try? AudioSessionSetup.activate()
        player.play()
        isPlaying = true
        startTimer()
    }

    func pause() {
        player?.pause()
        isPlaying = false
        stopAt = nil
        timer?.invalidate()
        timer = nil
    }

    func stop() {
        pause()
        player?.currentTime = 0
        currentTime = 0
    }

    func togglePlay() {
        isPlaying ? pause() : play()
    }

    func seek(to time: TimeInterval) {
        player?.currentTime = max(0, min(time, duration))
        currentTime = player?.currentTime ?? 0
    }

    /// Plays from a word onwards.
    func play(from time: TimeInterval) {
        stopAt = nil
        seek(to: time)
        play()
    }

    /// Plays only one stretch, for example a single word.
    func playSegment(from start: TimeInterval, to end: TimeInterval) {
        seek(to: max(0, start - 0.05))
        play()
        stopAt = end + 0.1
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard let player else { return }
        currentTime = player.currentTime
        if let stopAt, currentTime >= stopAt {
            pause()
        } else if !player.isPlaying && isPlaying {
            // Reached the end.
            isPlaying = false
            timer?.invalidate()
            timer = nil
        }
    }
}
