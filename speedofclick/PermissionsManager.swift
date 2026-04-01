import Foundation
import Cocoa
import ServiceManagement
import Combine
import ApplicationServices

/// Manages accessibility authorization and launch-at-login state.
class PermissionsManager: ObservableObject {
    @Published var isTrusted: Bool = false
    @Published var isAutoStartEnabled: Bool = false
    
    private var timer: Timer?

    init() {
        checkAccessibilityPermissions()
        checkAutoStartStatus()
        
        // Poll permission status until access is granted.
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.checkAccessibilityPermissions()
            
            // Stop polling once permission is granted.
            if self?.isTrusted == true {
                self?.timer?.invalidate()
                self?.timer = nil
            }
        }
    }

    func checkAccessibilityPermissions() {
        // Query current status without triggering a system prompt.
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String : false]
        let accessEnabled = AXIsProcessTrustedWithOptions(options)
        
        DispatchQueue.main.async {
            self.isTrusted = accessEnabled
        }
    }
    
    func requestAccessibilityPermissions() {
        // Ask the system to present the Accessibility authorization flow.
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String : true]
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Reads launch-at-login registration state from `SMAppService`.
    func checkAutoStartStatus() {
        let status = SMAppService.mainApp.status
        DispatchQueue.main.async {
            self.isAutoStartEnabled = (status == .enabled)
        }
    }

    func toggleAutoStart() {
        do {
            if isAutoStartEnabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
            checkAutoStartStatus()
        } catch {
            print("Failed to toggle auto start: \(error.localizedDescription)")
        }
    }
}

