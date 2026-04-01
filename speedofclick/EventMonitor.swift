import Cocoa
import Combine
import CoreGraphics
import ApplicationServices

/// Captures global key-down events and forwards timestamps to the data manager.
class EventMonitor: ObservableObject {
    // Event tap resources.
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    
    static let shared = EventMonitor()
    
    private init() {}
    
    func startMonitoring() {
        guard AXIsProcessTrusted() else {
            print("Cannot start EventMonitor: Process is not accessible/trusted")
            return
        }
        
        // Tap callback receives global keyboard events.
        let eventCallback: CGEventTapCallBack = { (proxy, type, event, refcon) -> Unmanaged<CGEvent>? in
            if type == .keyDown {
                // Forward to main queue because downstream observers are UI-bound.
                DispatchQueue.main.async {
                    EventMonitor.shared.recordKeystroke()
                }
            }
            // Always pass the original event through.
            return Unmanaged.passUnretained(event)
        }
        
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        
        let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: eventCallback, userInfo: nil)
        
        guard let validTap = tap else {
            print("Failed to hook into CGEvent.tapCreate! Make sure no sandboxing ignores this.")
            return
        }
        
        self.eventTap = validTap
        self.runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, validTap, 0)
        
        CFRunLoopAddSource(CFRunLoopGetCurrent(), self.runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: validTap, enable: true)
        
        print("Started globally monitoring macOS keystrokes...")
    }

    func stopMonitoring() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            self.eventTap = nil
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
            self.runLoopSource = nil
        }
        print("Stopped cleanly.")
    }

    private func recordKeystroke() {
        TypingDataManager.shared.addKeystroke(Date())
    }
}
