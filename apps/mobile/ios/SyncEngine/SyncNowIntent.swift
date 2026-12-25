import AppIntents
import UIKit

/// Stage 1 probe: measures how long iOS lets a Shortcuts automation run the app in the background.
/// It must not touch `SyncEngineManager`, so it cannot start a sync or change the pairing.
@available(iOS 16.0, *)
struct SyncNowIntent: AppIntent {
    static let title: LocalizedStringResource = "Sync Now"
    static let openAppWhenRun = false

    private static let maxTicks = 180

    @MainActor
    func perform() async throws -> some IntentResult {
        let runId = String(UUID().uuidString.prefix(8))
        let app = UIApplication.shared
        NetworkPathObserver.shared.start()

        var taskId = UIBackgroundTaskIdentifier.invalid
        func endBackgroundTask() {
            guard taskId != .invalid else { return }
            app.endBackgroundTask(taskId)
            taskId = .invalid
        }
        taskId = app.beginBackgroundTask(withName: "SyncNow") {
            SyncNowProbeLog.append("run=\(runId) background task expired")
            endBackgroundTask()
        }
        defer { endBackgroundTask() }

        do {
            for tick in 1...Self.maxTicks {
                let wifi = NetworkPathObserver.shared.snapshot()["usesWiFi"] as? Bool ?? false
                SyncNowProbeLog.append(
                    "run=\(runId) tick=\(tick) protectedData=\(app.isProtectedDataAvailable) wifi=\(wifi) appState=\(app.applicationState.rawValue)"
                )
                try await Task.sleep(nanoseconds: 1_000_000_000)
            }
        } catch {
            SyncNowProbeLog.append("run=\(runId) cancelled")
            throw error
        }
        SyncNowProbeLog.append("run=\(runId) finished")
        return .result()
    }
}

/// Writes each line straight to a file, because `syncDiagnosticsLog` is in memory and is lost when
/// iOS ends the app. The file is in Documents, so it shows up in the Files app.
private enum SyncNowProbeLog {
    static func append(_ message: String) {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("sync-now-probe.log")
        if !FileManager.default.fileExists(atPath: url.path) {
            // No protection, so it is writable while the phone is locked. It holds nothing personal.
            FileManager.default.createFile(
                atPath: url.path,
                contents: nil,
                attributes: [.protectionKey: FileProtectionType.none]
            )
        }
        do {
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("\(Log.timestamp()) \(message)\n".utf8))
        } catch {
            slog("[SyncNowProbe] log write failed: %@ (%@)", error.localizedDescription, message)
        }
    }
}
