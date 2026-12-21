import AVFoundation
import Speech
import SwiftUI

/// Manages Vietnamese voice search using Apple's Speech framework.
/// Prefers on-device recognition when supported, cleanly handles permissions,
/// and releases the microphone immediately when stopped or when Search View closes.
@MainActor
final class VoiceSearchController: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var errorMessage: String?

    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let speechRecognizer: SFSpeechRecognizer? =
        SFSpeechRecognizer(locale: Locale(identifier: "vi-VN")) ?? SFSpeechRecognizer(locale: .current)

    func toggle(onTranscript: @escaping (String) -> Void) {
        if isListening {
            stop()
        } else {
            start(onTranscript: onTranscript)
        }
    }

    func start(onTranscript: @escaping (String) -> Void) {
        errorMessage = nil
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            errorMessage = "Nhận diện giọng nói hiện không khả dụng trên thiết bị này."
            return
        }

        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            Task { @MainActor in
                guard let self else { return }
                guard authStatus == .authorized else {
                    self.errorMessage = "Chưa cấp quyền nhận diện giọng nói. Vui lòng bật trong Cài đặt."
                    return
                }
                AVAudioApplication.requestRecordPermission { [weak self] micGranted in
                    Task { @MainActor in
                        guard let self else { return }
                        guard micGranted else {
                            self.errorMessage = "Chưa cấp quyền micro. Vui lòng bật trong Cài đặt."
                            return
                        }
                        self.beginRecording(recognizer: recognizer, onTranscript: onTranscript)
                    }
                }
            }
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
        isListening = false
    }

    private func beginRecording(recognizer: SFSpeechRecognizer, onTranscript: @escaping (String) -> Void) {
        stop()

        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            errorMessage = "Không thể khởi động micro: \(error.localizedDescription)"
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        recognitionRequest = request

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            stop()
            errorMessage = "Không thể ghi âm: \(error.localizedDescription)"
            return
        }

        isListening = true
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    onTranscript(result.bestTranscription.formattedString)
                    if result.isFinal {
                        self.stop()
                    }
                }
                if let error, self.isListening {
                    let nsErr = error as NSError
                    // Ignore cancellation noise when user manually stops
                    if nsErr.code != 216 && nsErr.code != 1110 {
                        self.errorMessage = "Không nhận diện được giọng nói. Hãy thử lại."
                    }
                    self.stop()
                }
            }
        }
    }
}
