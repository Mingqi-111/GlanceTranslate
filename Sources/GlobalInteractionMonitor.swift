import Foundation
import AppKit
import Carbon

@MainActor
final class GlobalInteractionMonitor {
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    private var mouseDownPoint: CGPoint?
    private var mouseDownTime: TimeInterval = 0
    private var mouseDownIgnored: Bool = false

    // Callbacks wired by AppDelegate
    var isHUDVisible: () -> Bool = { false }
    var isPointInsideHUD: (CGPoint) -> Bool = { _ in false }
    var isMuted: () -> Bool = { false }
    var isAppExcluded: (String?) -> Bool = { _ in false }

    var onDismissHUD: () -> Void = {}
    var onSelectionGestureCompleted: (SelectionGestureContext) -> Void = { _ in }
    var onToggleMuteHotkey: () -> Void = {}

    private static weak var sharedHotKeyTarget: GlobalInteractionMonitor?

    func start() {
        stop()

        let mouseMask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown]

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseMask) { [weak self] event in
            let loc = NSEvent.mouseLocation
            let type = event.type
            let mods = event.modifierFlags
            let clicks = event.clickCount
            Task { @MainActor in
                self?.handleMouseEvent(type: type, screenPoint: loc, modifierFlags: mods, clickCount: clicks, isLocal: false)
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseMask) { [weak self] event in
            let loc = NSEvent.mouseLocation
            self?.handleMouseEvent(type: event.type, screenPoint: loc, modifierFlags: event.modifierFlags, clickCount: event.clickCount, isLocal: true)
            return event
        }

        // Esc key closes HUD when open
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) {
                Task { @MainActor in
                    if self?.isHUDVisible() == true {
                        self?.onDismissHUD()
                    }
                }
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape), self?.isHUDVisible() == true {
                self?.onDismissHUD()
            }
            return event
        }
    }

    func stop() {
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m); globalMouseMonitor = nil }
        if let m = localMouseMonitor { NSEvent.removeMonitor(m); localMouseMonitor = nil }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m); globalKeyMonitor = nil }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
        unregisterMuteHotKey()
    }

    func registerMuteHotKey(_ option: MuteShortcutOption) {
        unregisterMuteHotKey()

        Self.sharedHotKeyTarget = self

        var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, _, _ in
            Task { @MainActor in
                GlobalInteractionMonitor.sharedHotKeyTarget?.onToggleMuteHotkey()
            }
            return noErr
        }

        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventSpec, nil, &eventHandlerRef)

        let hotKeyID = EventHotKeyID(signature: OSType(0x474C5452), id: 1) // 'GLTR'
        RegisterEventHotKey(
            option.keyCode,
            option.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    func unregisterMuteHotKey() {
        if let hk = hotKeyRef {
            UnregisterEventHotKey(hk)
            hotKeyRef = nil
        }
        if let eh = eventHandlerRef {
            RemoveEventHandler(eh)
            eventHandlerRef = nil
        }
    }

    private func handleMouseEvent(type: NSEvent.EventType, screenPoint: CGPoint, modifierFlags: NSEvent.ModifierFlags, clickCount: Int, isLocal: Bool) {
        switch type {
        case .rightMouseDown, .otherMouseDown:
            // Clicking anywhere outside HUD immediately dismisses HUD
            if isHUDVisible() && !isPointInsideHUD(screenPoint) {
                onDismissHUD()
            }

        case .leftMouseDown:
            // Click outside HUD immediately dismisses HUD
            if isHUDVisible() && !isPointInsideHUD(screenPoint) {
                onDismissHUD()
            }

            // Do not track selection gestures starting inside HUD or inside our own app windows
            if isLocal || isPointInsideHUD(screenPoint) || isMuted() {
                mouseDownPoint = nil
                mouseDownIgnored = true
                return
            }

            // Skip if user is holding Cmd / Ctrl / Option (shortcuts, window moves, link clicks)
            let mods = modifierFlags.intersection([.command, .control, .option])
            if !mods.isEmpty {
                mouseDownPoint = nil
                mouseDownIgnored = true
                return
            }

            // Skip if click started on a scrollbar, button, tab, window titlebar, or splitter
            if SelectionExtractor.shared.shouldIgnorePoint(screenPoint) {
                DebugLog.write("mouseDown ignored due to UI control role at \(screenPoint)")
                mouseDownPoint = nil
                mouseDownIgnored = true
                return
            }

            mouseDownPoint = screenPoint
            mouseDownTime = ProcessInfo.processInfo.systemUptime
            mouseDownIgnored = false

        case .leftMouseUp:
            guard !isLocal, !isMuted(), !mouseDownIgnored, let downPoint = mouseDownPoint else {
                mouseDownPoint = nil
                mouseDownIgnored = false
                return
            }
            mouseDownPoint = nil
            mouseDownIgnored = false

            // Ignore if mouse released inside HUD
            if isPointInsideHUD(screenPoint) {
                return
            }

            // Ignore if frontmost app is ourselves or in user's exclusion list
            let frontApp = NSWorkspace.shared.frontmostApplication
            let bundleID = frontApp?.bundleIdentifier
            if bundleID == Bundle.main.bundleIdentifier || isAppExcluded(bundleID) {
                return
            }
            guard let pid = frontApp?.processIdentifier else { return }

            let mods = modifierFlags.intersection([.command, .control, .option])
            if !mods.isEmpty { return }

            let dx = abs(screenPoint.x - downPoint.x)
            let dy = abs(screenPoint.y - downPoint.y)
            let distance = hypot(dx, dy)
            let elapsed = ProcessInfo.processInfo.systemUptime - mouseDownTime
            let isShiftClick = modifierFlags.contains(.shift)

            // Valid selection gestures:
            // 1. Left-drag selection (>= 8pt, under 15s)
            // 2. Double-click (word) or triple-click (line/paragraph)
            // 3. Shift+click range extension
            let isValidGesture = (distance >= 8 && elapsed < 15.0)
                || clickCount >= 2
                || isShiftClick

            guard isValidGesture else { return }

            DebugLog.write("gesture detected app=\(bundleID ?? "nil") pid=\(pid) dist=\(Int(distance)) clicks=\(clickCount)")

            let ctx = SelectionGestureContext(
                mouseDownPoint: downPoint,
                mouseUpPoint: screenPoint,
                clickCount: clickCount,
                frontmostBundleID: bundleID,
                frontmostPID: pid
            )
            onSelectionGestureCompleted(ctx)

        default:
            break
        }
    }
}
