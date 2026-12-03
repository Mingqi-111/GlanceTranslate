import Foundation
import AppKit
import ApplicationServices
import Carbon

struct SelectionGestureContext {
    let mouseDownPoint: CGPoint
    let mouseUpPoint: CGPoint
    let clickCount: Int
    let frontmostBundleID: String?
    let frontmostPID: pid_t

    var dragDX: CGFloat { abs(mouseUpPoint.x - mouseDownPoint.x) }
    var dragDY: CGFloat { abs(mouseUpPoint.y - mouseDownPoint.y) }
    var dragDistance: CGFloat { hypot(dragDX, dragDY) }
}

@MainActor
final class SelectionExtractor {
    static let shared = SelectionExtractor()

    /// UI element roles that should never trigger clipboard fallback (scrollbars, window chrome, tabs, buttons, etc.)
    private static let ignoredMouseDownRoles: Set<String> = [
        "AXScrollBar",
        "AXValueIndicator",
        "AXButton",
        "AXCloseButton",
        "AXMinimizeButton",
        "AXZoomButton",
        "AXFullScreenButton",
        "AXToolbar",
        "AXTitleBar",
        "AXMenuBar",
        "AXMenuBarItem",
        "AXMenu",
        "AXMenuItem",
        "AXPopUpButton",
        "AXTab",
        "AXTabGroup",
        "AXSplitter",
        "AXSplitGroup",
        "AXGrowArea",
        "AXSlider",
        "AXCheckBox",
        "AXRadioButton",
        "AXDisclosureTriangle",
        "AXDockItem"
    ]

    /// Check macOS Accessibility permission status.
    static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Inspect the accessibility role under a given screen point (AppKit bottom-left coordinates)
    /// to avoid triggering on scrollbar drags, window resizes, or button clicks.
    func shouldIgnorePoint(_ appKitPoint: CGPoint) -> Bool {
        guard Self.isAccessibilityTrusted(prompt: false) else { return false }
        guard let cgPoint = appKitToCGPoint(appKitPoint) else { return false }

        let systemWide = AXUIElementCreateSystemWide()
        var elementRef: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(systemWide, Float(cgPoint.x), Float(cgPoint.y), &elementRef)
        guard err == .success, let element = elementRef else { return false }

        var roleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success,
           let role = roleRef as? String {
            if Self.ignoredMouseDownRoles.contains(role) {
                return true
            }
            // Also check subrole for window title/close/zoom widgets
            var subroleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef) == .success,
               let subrole = subroleRef as? String {
                if subrole == "AXCloseButton" || subrole == "AXMinimizeButton" || subrole == "AXFullScreenButton" || subrole == "AXZoomButton" || subrole == "AXSystemDialog" {
                    return true
                }
            }
        }
        return false
    }

    /// Extract currently selected text from any frontmost application (Safari, Chrome, VS Code, Electron, PDF, Notes, Terminal).
    /// Channel 1: Direct Accessibility API (zero side effects, < 10ms)
    /// Channel 2: Trace-free Clipboard fallback (backups & restores NSPasteboard cleanly)
    func extractSelectedText(context: SelectionGestureContext) async -> String? {
        guard Self.isAccessibilityTrusted(prompt: false) else {
            DebugLog.write("extractSelectedText aborted: AXIsProcessTrusted == false")
            return nil
        }

        // Enable manual accessibility for Chromium/Electron apps (Chrome, VS Code, Notion, Slack, etc.)
        // so AXSelectedText works directly whenever supported by the app.
        let appElement = AXUIElementCreateApplication(context.frontmostPID)
        AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)

        // Channel 1: Try AXUIElement directly
        if let axText = readSelectedTextViaAX(appElement: appElement),
           !axText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            DebugLog.write("extract via AX succeeded len=\(axText.count)")
            return axText
        }

        // Channel 2: Trace-free clipboard fallback (covers VS Code Monaco editor, PDF canvas, terminals, Electron webviews)
        if let clipText = await readSelectedTextViaClipboardFallback(context: context),
           !clipText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            DebugLog.write("extract via Clipboard fallback succeeded len=\(clipText.count)")
            return clipText
        }

        DebugLog.write("extract returned nil (both AX and Clipboard fallback empty)")
        return nil
    }

    private func readSelectedTextViaAX(appElement: AXUIElement) -> String? {
        var focusedRef: CFTypeRef?
        let focusErr = AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focusedRef)
        guard focusErr == .success, let focused = focusedRef else {
            // Fallback to system-wide focused element
            let systemWide = AXUIElementCreateSystemWide()
            var sysFocused: CFTypeRef?
            guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &sysFocused) == .success,
                  let elem = sysFocused else {
                return nil
            }
            return readSelectedTextFromElement(elem as! AXUIElement)
        }
        return readSelectedTextFromElement(focused as! AXUIElement)
    }

    private func readSelectedTextFromElement(_ element: AXUIElement) -> String? {
        var selectedTextRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selectedTextRef) == .success,
           let text = selectedTextRef as? String,
           !text.isEmpty {
            return text
        }

        // Some apps expose kAXValueAttribute + kAXSelectedTextRangeAttribute instead of kAXSelectedTextAttribute
        var rangeRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
           let rangeVal = rangeRef,
           CFGetTypeID(rangeVal) == AXValueGetTypeID() {
            var cfRange = CFRange(location: 0, length: 0)
            if AXValueGetValue(rangeVal as! AXValue, .cfRange, &cfRange), cfRange.length > 0 {
                var valueRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &valueRef) == .success,
                   let fullText = valueRef as? String {
                    let nsStr = fullText as NSString
                    if cfRange.location >= 0 && cfRange.location + cfRange.length <= nsStr.length {
                        let sub = nsStr.substring(with: NSRange(location: cfRange.location, length: cfRange.length))
                        if !sub.isEmpty { return sub }
                    }
                }
            }
        }
        return nil
    }

    private func readSelectedTextViaClipboardFallback(context: SelectionGestureContext) async -> String? {
        let pasteboard = NSPasteboard.general
        let snapshot = snapshotPasteboard(pasteboard)
        let initialChangeCount = pasteboard.changeCount

        // Send Cmd+C cleanly
        sendCommandC()

        // Poll until clipboard changes (typical Electron/VS Code response is 15-45ms)
        var captured: String? = nil
        for _ in 0..<11 {
            try? await Task.sleep(nanoseconds: 10_000_000) // 10ms
            if pasteboard.changeCount != initialChangeCount {
                captured = pasteboard.string(forType: .string)
                break
            }
        }

        // Restore user's original clipboard immediately so we leave zero trace
        if pasteboard.changeCount != initialChangeCount {
            restorePasteboard(pasteboard, from: snapshot)
        }

        guard let text = captured, !text.isEmpty else {
            return nil
        }

        // Guard against VS Code's `editor.emptySelectionClipboard` quirk:
        // Pressing Cmd+C with no selection in VS Code copies the full line WITH a trailing newline.
        if let bundle = context.frontmostBundleID,
           (bundle == "com.microsoft.VSCode" || bundle == "com.microsoft.VSCodeInsiders" || bundle == "com.todesktop.230313mzl4w4u92"),
           text.hasSuffix("\n"),
           context.dragDY < 12,
           context.clickCount < 3 {
            // Single-line drag or double-click in VS Code never appends a trailing newline unless empty-selection copied whole line
            let lineCount = text.split(separator: "\n", omittingEmptySubsequences: false).count
            if lineCount <= 2 {
                return nil
            }
        }

        return text
    }

    private func snapshotPasteboard(_ pasteboard: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        guard let items = pasteboard.pasteboardItems else { return [] }
        var result: [[NSPasteboard.PasteboardType: Data]] = []
        for item in items {
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                // Skip transient / file-promise types that cannot safely be serialized as raw bytes
                let raw = type.rawValue
                if raw.contains("promise") || raw.contains("Promise") { continue }
                if let data = item.data(forType: type) {
                    dict[type] = data
                }
            }
            if !dict.isEmpty {
                result.append(dict)
            }
        }
        return result
    }

    private func restorePasteboard(_ pasteboard: NSPasteboard, from snapshot: [[NSPasteboard.PasteboardType: Data]]) {
        pasteboard.clearContents()
        guard !snapshot.isEmpty else { return }
        var newItems: [NSPasteboardItem] = []
        for dict in snapshot {
            let item = NSPasteboardItem()
            for (type, data) in dict {
                item.setData(data, forType: type)
            }
            newItems.append(item)
        }
        pasteboard.writeObjects(newItems)
    }

    private func sendCommandC() {
        let source = CGEventSource(stateID: .hidSystemState)
        let keyCode = CGKeyCode(kVK_ANSI_C)

        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand

        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    private func appKitToCGPoint(_ point: CGPoint) -> CGPoint? {
        guard let primaryScreen = NSScreen.screens.first else { return nil }
        let primaryHeight = primaryScreen.frame.height
        return CGPoint(x: point.x, y: primaryHeight - point.y)
    }
}
