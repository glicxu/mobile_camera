import AVFoundation
import UIKit

// Compile alongside SpeechShutterService.swift for an iOS simulator, then run
// with `xcrun simctl spawn booted /tmp/test-speech-shutter-lifecycle`.
private final class FakeSpeechRecognition: SpeechShutterRecognition {
    var isAvailable = true
    var permissions: [(Bool) -> Void] = []
    var callbacks: [(String, Bool, Bool) -> Void] = []
    var starts = 0
    var stops = 0
    var error: Error?

    func authorize(_ completion: @escaping (Bool) -> Void) { permissions.append(completion) }
    func start(_ result: @escaping (String, Bool, Bool) -> Void) throws {
        starts += 1
        if let error { throw error }
        callbacks.append(result)
    }
    func stop() { stops += 1 }
}

@main
struct TestSpeechShutterLifecycle {
    @MainActor
    static func main() async throws {
        let recognition = FakeSpeechRecognition()
        let notifications = NotificationCenter()
        var active = false
        var work: [DispatchWorkItem] = []
        let service = SpeechShutterService(recognition: recognition, notifications: notifications,
            isApplicationActive: { active }, schedule: { _, item in work.append(item) })
        var listening = false
        var shutters = 0
        service.onState = { listening = $0; _ = $1 }
        service.onShutter = { shutters += 1 }
        var replies: [Result<Bool, Error>] = []

        // A permission result arriving while inactive must not activate audio.
        service.setEnabled(true) { replies.append($0) }
        recognition.permissions.last!(true)
        await flush()
        precondition(recognition.starts == 0 && !listening)
        guard case .failure(let error) = replies.last!, case SpeechShutterError.paused = error else {
            fatalError("Inactive startup must report a recoverable pause")
        }
        active = true
        notifications.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        precondition(recognition.starts == 1 && listening)

        // Late recognition results cannot fire the shutter after leaving the foreground.
        let oldCallback = recognition.callbacks.last!
        active = false
        notifications.post(name: UIApplication.willResignActiveNotification, object: nil)
        oldCallback("cheese", false, false)
        await flush()
        precondition(!listening && shutters == 0 && work.isEmpty)
        active = true
        notifications.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        precondition(recognition.starts == 2 && listening)

        // Audio interruptions suspend recognition; only an allowed resume restarts it.
        notifications.post(name: AVAudioSession.interruptionNotification, object: nil,
            userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        precondition(!listening)
        notifications.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        precondition(recognition.starts == 2)
        notifications.post(name: AVAudioSession.interruptionNotification, object: nil,
            userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
                       AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue])
        precondition(recognition.starts == 3 && listening)

        // Final/error callbacks from one task must schedule just one replacement task.
        let callback = recognition.callbacks.last!
        callback("", true, false)
        callback("", true, true)
        await flush()
        precondition(work.count == 1 && !listening)
        work.removeFirst().perform()
        precondition(recognition.starts == 4 && listening)

        // Stopping with a replacement pending must cancel that replacement.
        recognition.callbacks.last!("", true, false)
        await flush()
        precondition(work.count == 1)
        service.stop()
        work.removeFirst().perform()
        precondition(recognition.starts == 4 && !listening)

        // Disabling during permissions settles the request once; late approval is ignored.
        let count = replies.count
        service.setEnabled(true) { replies.append($0) }
        let latePermission = recognition.permissions.last!
        service.stop()
        latePermission(true)
        await flush()
        precondition(replies.count == count + 1 && recognition.starts == 4)
        let cancelled = try replies.last!.get()
        precondition(cancelled == false)

        // Activation failures tear down cleanly and allow a fresh explicit retry.
        recognition.error = NSError(domain: NSOSStatusErrorDomain, code: 561015905)
        service.setEnabled(true) { replies.append($0) }
        recognition.permissions.last!(true)
        await flush()
        guard case .failure = replies.last! else { fatalError("Activation failure was not reported") }
        precondition(!listening && work.isEmpty)
        recognition.error = nil
        service.setEnabled(true) { replies.append($0) }
        recognition.permissions.last!(true)
        await flush()
        let retried = try replies.last!.get()
        precondition(retried && listening)

        // A shutter callback that opens review may stop the service synchronously.
        service.onShutter = { shutters += 1; service.stop() }
        recognition.callbacks.last!("cheese", false, false)
        await flush()
        precondition(shutters == 1 && !listening && work.count == 1)
        let starts = recognition.starts
        work.removeFirst().perform()
        precondition(recognition.starts == starts && !listening)
        service.onShutter = nil
        service.stop()
        print("PASS: inactive permission callbacks, foreground return, interruption resume, stale callbacks, restart cancellation, activation failure/retry and review handoff")
    }

    @MainActor
    private static func flush() async {
        try? await Task.sleep(nanoseconds: 20_000_000)
    }
}
