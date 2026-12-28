import Foundation
import Speech

enum TranscriptionError: LocalizedError {
    case notAllowed
    case unsupported(String)
    case unavailable
    case yorubaNotSupported

    var errorDescription: String? {
        switch self {
        case .notAllowed:
            return "TrueStory isn't allowed to use speech recognition. Turn it on in Settings › Apps › TrueStory."
        case .unsupported(let locale):
            return "Speech recognition for \(locale) isn't available on this iPad."
        case .unavailable:
            return "Speech recognition isn't available right now. Try again in a moment."
        case .yorubaNotSupported:
            return "Apple can't turn Yoruba speech into text yet. Type what you said instead."
        }
    }
}

/// Turns a recording into words with timestamps, using Apple's on-device speech recognition.
enum Transcriber {
    struct Transcript {
        var words: [TranscriptWord]
        var localeID: String
        var averageConfidence: Float
    }

    static func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    /// With `.auto`, it transcribes in both German and English and keeps the one it was more sure about.
    static func transcribe(url: URL, language: AppLanguage) async throws -> Transcript {
        guard await requestPermission() else { throw TranscriptionError.notAllowed }
        switch language {
        case .german, .english:
            return try await run(url: url, localeID: language.rawValue)
        case .yoruba:
            throw TranscriptionError.yorubaNotSupported
        case .auto:
            var results: [Transcript] = []
            var lastError: Error?
            for localeID in [AppLanguage.german.rawValue, AppLanguage.english.rawValue] {
                do {
                    results.append(try await run(url: url, localeID: localeID))
                } catch {
                    lastError = error
                }
            }
            guard let best = results.max(by: { score($0) < score($1) }) else {
                throw lastError ?? TranscriptionError.unavailable
            }
            return best
        }
    }

    private static func score(_ transcript: Transcript) -> Float {
        // Mostly confidence; word count only breaks ties.
        transcript.averageConfidence * 1000 + Float(min(transcript.words.count, 999)) / 1000
    }

    private final class TaskBox {
        var task: SFSpeechRecognitionTask?
        var finished = false
    }

    private static func run(url: URL, localeID: String) async throws -> Transcript {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeID)) else {
            throw TranscriptionError.unsupported(localeID)
        }
        guard recognizer.isAvailable else { throw TranscriptionError.unavailable }

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        request.taskHint = .dictation
        if recognizer.supportsOnDeviceRecognition {
            // Stays on the iPad: private and free.
            request.requiresOnDeviceRecognition = true
        }

        let box = TaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                box.task = recognizer.recognitionTask(with: request) { result, error in
                    guard !box.finished else { return }
                    if let error {
                        box.finished = true
                        let nsError = error as NSError
                        // 1110 = "no speech detected": an empty transcript, not a failure.
                        if nsError.code == 1110 {
                            continuation.resume(returning: Transcript(words: [], localeID: localeID, averageConfidence: 0))
                        } else {
                            continuation.resume(throwing: error)
                        }
                        return
                    }
                    guard let result, result.isFinal else { return }
                    box.finished = true
                    let words = result.bestTranscription.segments.map { segment in
                        TranscriptWord(text: segment.substring, start: segment.timestamp,
                                       duration: segment.duration, confidence: segment.confidence)
                    }
                    let average = words.isEmpty ? 0 : words.map(\.confidence).reduce(0, +) / Float(words.count)
                    continuation.resume(returning: Transcript(words: words, localeID: localeID, averageConfidence: average))
                }
            }
        } onCancel: {
            box.task?.cancel()
        }
    }
}
