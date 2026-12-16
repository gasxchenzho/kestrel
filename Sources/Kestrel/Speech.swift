import AVFoundation
import Foundation
import Speech

enum SpeechError: Error, LocalizedError {
    case micDenied
    case localeUnsupported(String)
    case noFormat

    var errorDescription: String? {
        switch self {
        case .micDenied: return "The microphone is not allowed for Kestrel (System Settings > Privacy & Security > Microphone)."
        case .localeUnsupported(let id): return "On-device speech recognition does not support \(id) on this Mac."
        case .noFormat: return "No audio format works for speech recognition."
        }
    }
}

/// Microphone to text, on this Mac (Apple's SpeechAnalyzer). Reports words while they
/// are being spoken and a final sentence when the speaker pauses.
@MainActor
final class SpeechInput {
    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var analyzerTask: Task<Void, Never>?
    private(set) var isRunning = false

    var onPartial: (String) -> Void = { _ in }
    var onFinal: (String) -> Void = { _ in }
    var onStatus: (String) -> Void = { _ in }

    func start(localeID: String) async throws {
        guard !isRunning else { return }
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw SpeechError.micDenied }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeID)) else {
            throw SpeechError.localeUnsupported(localeID)
        }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                            reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        // The recognition model for a language is fetched by macOS the first time it is used.
        if await AssetInventory.status(forModules: [transcriber]) != .installed,
           let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            onStatus("Getting the speech model for \(locale.identifier) from Apple…")
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw SpeechError.noFormat
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (inputs, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        self.analyzer = analyzer
        self.continuation = continuation

        let input = engine.inputNode
        let micFormat = input.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: micFormat, to: format) else { throw SpeechError.noFormat }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: micFormat) { buffer, _ in
            let ratio = format.sampleRate / micFormat.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
            guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            var fed = false
            var error: NSError?
            converter.convert(to: converted, error: &error) { _, status in
                if fed {
                    status.pointee = .noDataNow
                    return nil
                }
                fed = true
                status.pointee = .haveData
                return buffer
            }
            if error == nil, converted.frameLength > 0 {
                continuation.yield(AnalyzerInput(buffer: converted))
            }
        }
        engine.prepare()
        try engine.start()
        isRunning = true

        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { continue }
                    if result.isFinal { self?.onFinal(text) } else { self?.onPartial(text) }
                }
            } catch {
                self?.onStatus("Speech recognition stopped: \(error.localizedDescription)")
            }
        }
        analyzerTask = Task { [weak self] in
            do {
                try await analyzer.start(inputSequence: inputs)
            } catch {
                self?.onStatus("Speech recognition could not start: \(error.localizedDescription)")
            }
        }
    }

    func stop() async {
        guard isRunning else { return }
        isRunning = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        continuation?.finish()
        continuation = nil
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        resultsTask?.cancel()
        analyzerTask?.cancel()
        analyzer = nil
    }
}

/// Reads replies aloud when that is switched on.
@MainActor
final class Speaker {
    private let synthesizer = AVSpeechSynthesizer()

    func say(_ text: String, localeID: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: localeID)
        utterance.rate = 0.52
        synthesizer.speak(utterance)
    }

    func stop() { synthesizer.stopSpeaking(at: .immediate) }
}
