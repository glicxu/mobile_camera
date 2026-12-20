import AVFoundation
import Speech
import UIKit

/// Kept separate from lifecycle control so permission and audio failures can be tested without a microphone.
protocol SpeechShutterRecognition: AnyObject {
    var isAvailable: Bool { get }
    func authorize(_ completion: @escaping (Bool) -> Void)
    func start(_ result: @escaping (String, Bool, Bool) -> Void) throws
    func stop()
}

enum SpeechShutterError: LocalizedError {
    case paused, microphoneUnavailable

    var errorDescription: String? {
        switch self {
        case .paused: return "Voice shutter is paused while the camera is inactive."
        case .microphoneUnavailable: return "Voice shutter cannot access the microphone."
        }
    }
}

/// Optional on-device recognition; never enables a remote speech fallback.
private final class OnDeviceSpeechShutterRecognition: SpeechShutterRecognition {
    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: .current)
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var tapInstalled = false
    private var sessionActive = false

    var isAvailable: Bool {
        recognizer?.supportsOnDeviceRecognition == true && recognizer?.isAvailable == true
    }

    func authorize(_ completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else { completion(false); return }
            AVCaptureDevice.requestAccess(for: .audio, completionHandler: completion)
        }
    }

    func start(_ result: @escaping (String, Bool, Bool) -> Void) throws {
        stop()
        guard let recognizer, isAvailable else { throw SpeechShutterError.microphoneUnavailable }
        do {
            let audio = AVAudioSession.sharedInstance()
            // Record-only sessions do not support duckOthers. Voice shutter has no playback.
            try audio.setCategory(.record, mode: .measurement, options: [])
            try audio.setActive(true)
            sessionActive = true
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                throw SpeechShutterError.microphoneUnavailable
            }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            self.request = request
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
            tapInstalled = true
            engine.prepare()
            try engine.start()
            task = recognizer.recognitionTask(with: request) { response, error in
                result(response?.bestTranscription.formattedString.lowercased() ?? "",
                       response?.isFinal == true, error != nil)
            }
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        engine.stop()
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        let oldRequest = request, oldTask = task
        request = nil; task = nil
        oldRequest?.endAudio(); oldTask?.cancel()
        if sessionActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            sessionActive = false
        }
    }
}

final class SpeechShutterService {
    private let recognition: SpeechShutterRecognition
    private let notifications: NotificationCenter
    private let isApplicationActive: () -> Bool
    private let schedule: (TimeInterval, DispatchWorkItem) -> Void
    private var observers: [NSObjectProtocol] = []
    private var enabled = false
    private var authorized = false
    private var interrupted = false
    private var token = UUID()
    private var listeningToken = UUID()
    private var restartWork: DispatchWorkItem?
    private var pendingCompletion: ((Result<Bool, Error>) -> Void)?
    private var lastCommand = Date.distantPast
    var customPhrase = ""
    var onShutter: (() -> Void)?
    var onState: ((Bool, String) -> Void)?

    init(recognition: SpeechShutterRecognition? = nil,
         notifications: NotificationCenter = .default,
         isApplicationActive: @escaping () -> Bool = { UIApplication.shared.applicationState == .active },
         schedule: @escaping (TimeInterval, DispatchWorkItem) -> Void = {
             DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1)
         }) {
        self.recognition = recognition ?? OnDeviceSpeechShutterRecognition()
        self.notifications = notifications
        self.isApplicationActive = isApplicationActive
        self.schedule = schedule
        observers.append(notifications.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.pauseListening()
        })
        observers.append(notifications.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.resumeListening()
        })
        observers.append(notifications.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] notification in
            guard let self,
                  let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began {
                self.interrupted = true
                self.pauseListening()
            } else {
                self.interrupted = false
                let options = (notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt) ?? 0
                if AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume) {
                    self.resumeListening()
                }
            }
        })
    }

    deinit {
        observers.forEach(notifications.removeObserver)
        restartWork?.cancel()
        recognition.stop()
    }

    func setEnabled(_ value: Bool, completion: @escaping (Result<Bool, Error>) -> Void) {
        stop()
        guard value, recognition.isAvailable else { completion(.success(false)); return }
        enabled = true
        pendingCompletion = completion
        let epoch = token
        recognition.authorize { [weak self] allowed in
            DispatchQueue.main.async {
                guard let self, self.token == epoch, self.enabled else { return }
                guard allowed else { self.stop(); return }
                self.authorized = true
                do {
                    try self.listen()
                    self.finish(.success(true))
                } catch SpeechShutterError.paused {
                    self.onState?(false, "Paused")
                    self.finish(.failure(SpeechShutterError.paused))
                } catch {
                    self.fail(error)
                }
            }
        }
    }

    func stop() {
        enabled = false; authorized = false; token = UUID()
        stopAudio()
        onState?(false, "Paused")
        finish(.success(false))
    }

    private func finish(_ result: Result<Bool, Error>) {
        let completion = pendingCompletion
        pendingCompletion = nil
        completion?(result)
    }

    private func stopAudio() {
        // Invalidate callbacks before cancelling the old task, which may report another error/final result.
        listeningToken = UUID()
        restartWork?.cancel(); restartWork = nil
        recognition.stop()
    }

    private func pauseListening() {
        stopAudio()
        if enabled { onState?(false, "Paused") }
    }

    private func resumeListening() {
        guard enabled, authorized, isApplicationActive(), !interrupted else { return }
        do { try listen() } catch { fail(error) }
    }

    private func fail(_ error: Error) {
        stopAudio()
        enabled = false
        onState?(false, "Voice shutter unavailable. Turn it on to try again.")
        finish(.failure(error))
    }

    private func listen() throws {
        guard enabled, authorized, isApplicationActive(), !interrupted else { throw SpeechShutterError.paused }
        guard recognition.isAvailable else { throw SpeechShutterError.microphoneUnavailable }
        stopAudio()
        let epoch = listeningToken
        try recognition.start { [weak self] transcript, final, failed in
            DispatchQueue.main.async {
                guard let self, self.enabled, self.listeningToken == epoch else { return }
                guard self.isApplicationActive(), !self.interrupted else { self.pauseListening(); return }
                let words = transcript.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
                let custom = self.customPhrase.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
                let normalized = " " + words.joined(separator: " ") + " "
                let command = words.contains("cheese") || transcript.range(of: #"\b(take|capture|snap) (a )?(photo|picture)\b"#, options: .regularExpression) != nil || (!custom.isEmpty && normalized.contains(" " + custom.joined(separator: " ") + " "))
                if command && Date().timeIntervalSince(self.lastCommand) > 3 {
                    self.lastCommand = Date()
                    // Schedule before notifying the app, so a synchronous pause from review can cancel it.
                    self.restart(after: 3)
                    self.onShutter?()
                } else if final || failed { self.restart(after: 1) }
            }
        }
        onState?(true, "Listening on device")
    }

    private func restart(after delay: Double) {
        stopAudio()
        let epoch = listeningToken
        onState?(false, "Waiting to listen")
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.enabled, self.listeningToken == epoch else { return }
            self.restartWork = nil
            self.resumeListening()
        }
        restartWork = work
        schedule(delay, work)
    }
}
