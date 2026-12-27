import AVFoundation
import Foundation
import Speech

@MainActor
final class SpeechRecognizer: ObservableObject {
    @Published private(set) var transcript = ""
    @Published private(set) var isRecording = false
    @Published private(set) var authorizationStatus: SFSpeechRecognizerAuthorizationStatus = .notDetermined
    @Published var errorMessage: String?

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var recognizer = SFSpeechRecognizer(locale: .current)

    init() {
        authorizationStatus = SFSpeechRecognizer.authorizationStatus()
    }

    func toggle(locale: Locale = .current) async {
        if isRecording { stop() } else { await start(locale: locale) }
    }

    func start(locale: Locale = .current) async {
        guard !isRecording else { return }
        errorMessage = nil
        let speechStatus = await requestSpeechAuthorization()
        authorizationStatus = speechStatus
        guard speechStatus == .authorized else {
            errorMessage = "Speech recognition permission is required. Enable it in System Settings > Privacy & Security > Speech Recognition."
            return
        }
        let microphoneGranted = await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { continuation.resume(returning: $0) }
        }
        guard microphoneGranted else {
            errorMessage = "Microphone permission is required. Enable it in System Settings > Privacy & Security > Microphone."
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            errorMessage = "Speech recognition is currently unavailable for \(locale.identifier)."
            return
        }
        self.recognizer = recognizer

        do {
            stop()
            transcript = ""
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            recognitionRequest = request
            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1_024, format: format) { buffer, _ in
                request.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                        if result.isFinal { self.stop() }
                    }
                    if let error, self.isRecording {
                        self.errorMessage = error.localizedDescription
                        self.stop()
                    }
                }
            }
            isRecording = true
        } catch {
            errorMessage = "Could not start the microphone: \(error.localizedDescription)"
            stop()
        }
    }

    func stop() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
        isRecording = false
    }

    private func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }
}
