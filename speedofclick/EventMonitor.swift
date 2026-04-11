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
                let keyLabel = EventMonitor.shared.keyLabel(from: event)
                // Forward to main queue because downstream observers are UI-bound.
                DispatchQueue.main.async {
                    EventMonitor.shared.recordKeystroke(key: keyLabel)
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

    private func recordKeystroke(key: String) {
        TypingDataManager.shared.addKeystroke(Date(), key: key)
    }

    private func keyLabel(from event: CGEvent) -> String {
        var actualLength: Int = 0
        var unicodeBuffer = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: unicodeBuffer.count, actualStringLength: &actualLength, unicodeString: &unicodeBuffer)

        if actualLength > 0 {
            let scalar = String(utf16CodeUnits: unicodeBuffer, count: actualLength)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()

            if !scalar.isEmpty,
               scalar.unicodeScalars.allSatisfy({
                   !CharacterSet.controlCharacters.contains($0) &&
                   !CharacterSet.whitespacesAndNewlines.contains($0)
               }) {
                return scalar
            }
        }

        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
        switch keyCode {
        case 36, 76:
            return "enter"
        case 48:
            return "tab"
        case 49:
            return "space"
        case 51:
            return "delete"
        case 53:
            return "esc"
        case 123:
            return "left"
        case 124:
            return "right"
        case 125:
            return "down"
        case 126:
            return "up"
        default:
            return "others"
        }
    }
}
