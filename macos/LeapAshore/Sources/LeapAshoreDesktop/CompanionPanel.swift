import AppKit
import Carbon.HIToolbox
import SwiftUI

enum BarPosition: String, CaseIterable {
    case left, center, right

    func frame(on area: NSRect, height: CGFloat) -> NSRect {
        let w = min(470, max(1, area.width - 24))
        let h = min(height, max(1, area.height - 24))
        let x = self == .center ? area.midX - w / 2 : self == .left ? area.minX + 12 : area.maxX - 12 - w
        return NSRect(x: x.rounded(), y: area.maxY - h - 12, width: w, height: h)
    }

    static func nearest(_ x: CGFloat, in area: NSRect) -> Self {
        if abs(x - area.midX) <= max(36, (area.width - 494) / 4) { return .center }
        return x < area.midX ? .left : .right
    }
}

enum BarShortcut: String, CaseIterable {
    case off, controlSpace, optionShiftSpace, commandShiftY

    var label: String {
        switch self {
        case .off: return "不使用全局快捷键"
        case .controlSpace: return "⌃ 空格"
        case .optionShiftSpace: return "⌥ ⇧ 空格"
        case .commandShiftY: return "⌘ ⇧ Y"
        }
    }

    var modifiers: UInt32 {
        switch self {
        case .off: return 0
        case .controlSpace: return UInt32(controlKey)
        case .optionShiftSpace: return UInt32(optionKey | shiftKey)
        case .commandShiftY: return UInt32(cmdKey | shiftKey)
        }
    }
}

/// Register just one explicit shortcut with the OS. No keyboard monitor or accessibility access.
final class BarHotKey {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let signature: OSType = 0x4c414350
    private var serial: UInt32 = 0
    var action: (@MainActor () -> Void)?

    @MainActor func bind(_ selection: BarShortcut) -> Bool {
        if selection == .off { invalidate(); return true }
        let code = selection == .commandShiftY ? kVK_ANSI_Y : kVK_Space
        return register(code: UInt32(code), modifiers: selection.modifiers)
    }

    @MainActor func register(code: UInt32, modifiers: UInt32) -> Bool {
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                let ref = Unmanaged<BarHotKey>.fromOpaque(context).takeUnretainedValue()
                var key = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size,
                    nil, &key) == noErr, key.signature == ref.signature, key.id == ref.serial else {
                    return OSStatus(eventNotHandledErr)
                }
                let id = key.id
                Task { @MainActor [weak ref] in
                    if let ref, ref.serial == id, ref.hotKey != nil { ref.action?() }
                }
                return noErr
            }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard result == noErr else { return false }
        }
        var next: EventHotKeyRef?
        let id = EventHotKeyID(signature: signature, id: serial &+ 1)
        let result = RegisterEventHotKey(code, modifiers, id,
                                         GetApplicationEventTarget(), 0, &next)
        guard result == noErr, let next else { return false }
        if let hotKey { UnregisterEventHotKey(hotKey) }
        serial = id.id
        hotKey = next
        return true
    }

    func invalidate() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }
    deinit { invalidate() }
}

@MainActor final class CompanionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isExcludedFromWindowsMenu = true
        title = "LeapAshore 本机操作"
    }

    override func cancelOperation(_ sender: Any?) { hideBar?() }
    var hideBar: (() -> Void)?
}

struct BarGrip: NSViewRepresentable {
    let onDrag: (NSRect, CGFloat) -> Void
    final class Grip: NSView {
        var dragged: ((NSRect, CGFloat) -> Void)?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            window.performDrag(with: event)
            if let area = window.screen?.visibleFrame { dragged?(area, window.frame.midX) }
        }
    }
    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ view: Grip, context: Context) { view.dragged = onDrag }
}
