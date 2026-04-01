import Foundation
import AppKit
import Darwin

/// Enforces single-instance execution across app copies and versions.
final class SingleInstanceGuard {
    static let shared = SingleInstanceGuard()

    private var lockFileDescriptor: Int32 = -1
    private let lockFilePath = (NSTemporaryDirectory() as NSString).appendingPathComponent("bm007.speedofclick.instance.lock")

    private init() {}

    func acquire() -> Bool {
        if lockFileDescriptor != -1 {
            return true
        }

        let descriptor = open(lockFilePath, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard descriptor != -1 else {
            return false
        }

        if flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
            close(descriptor)
            return false
        }

        lockFileDescriptor = descriptor
        return true
    }

    func activateExistingInstance() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)

        for app in running where app.processIdentifier != currentPID {
            app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            break
        }
    }

    /// Debug helper to close older instances so Xcode can launch the current build artifact.
    func terminateOtherInstances() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)

        for app in running where app.processIdentifier != currentPID {
            app.terminate()
        }
    }
}
