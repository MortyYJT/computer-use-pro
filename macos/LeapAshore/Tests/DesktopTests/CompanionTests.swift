import AppKit
import Carbon.HIToolbox
import XCTest
@testable import LeapAshoreDesktop

final class CompanionTests: XCTestCase {
    func testTopEdgeAnchorWorksOnDisplaysWithNegativeOrigins() {
        let screen = NSRect(x: -1440, y: 60, width: 1440, height: 872)
        for position in BarPosition.allCases {
            let rect = position.frame(on: screen, height: 210)
            XCTAssertTrue(screen.contains(rect))
            XCTAssertEqual(rect.maxY, screen.maxY - 12)
            XCTAssertEqual(BarPosition.nearest(rect.midX, in: screen), position)
        }
        XCTAssertEqual(BarPosition.center.frame(on: screen, height: 80).midX, screen.midX)
        let small = NSRect(x: 0, y: 0, width: 400, height: 290)
        XCTAssertTrue(small.contains(BarPosition.right.frame(on: small, height: 640)))
    }

    @MainActor func testNoImplicitShortcutOrPersonalDataWhenUnavailable() async throws {
        let prefsName = "ux." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: prefsName))
        defer { defaults.removePersistentDomain(forName: prefsName) }
        let c = Companion(resources: FileManager.default.temporaryDirectory, prefs: defaults, testing: true)
        XCTAssertEqual(c.shortcut, .off)
        XCTAssertNil(c.preview)
        XCTAssertFalse(c.presented)
        XCTAssertFalse(c.available)
        XCTAssertFalse(c.busy)
        c.reset()
        XCTAssertFalse(c.presented)
    }

    /// Send a Carbon event only to this test process. No key press, keyboard monitor or saved preference.
    @MainActor func testApplicationHotKeyHandler() async throws {
        _ = NSApplication.shared
        let key = BarHotKey()
        defer { key.invalidate() }
        var count = 0
        key.action = { count += 1 }
        guard key.register(code: UInt32(kVK_F19), modifiers: UInt32(controlKey | cmdKey | optionKey | shiftKey))
        else { throw XCTSkip("Reserved test combination unavailable") }
        func deliver(_ serial: UInt32) throws -> OSStatus {
            var event: EventRef?
            XCTAssertEqual(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed),
                                       GetCurrentEventTime(), 0, &event), noErr)
            let e = try XCTUnwrap(event)
            defer { ReleaseEvent(e) }
            var id = EventHotKeyID(signature: 0x4c414350, id: serial)
            XCTAssertEqual(SetEventParameter(e, EventParamName(kEventParamDirectObject),
                                              EventParamType(typeEventHotKeyID),
                                              MemoryLayout<EventHotKeyID>.size, &id), noErr)
            return SendEventToEventTarget(e, GetApplicationEventTarget())
        }
        _ = try deliver(9)
        await Task.yield()
        XCTAssertEqual(count, 0)
        XCTAssertEqual(try deliver(1), noErr)
        await Task.yield()
        XCTAssertEqual(count, 1)
        key.invalidate()
        _ = try deliver(1)
        await Task.yield()
        XCTAssertEqual(count, 1)
    }
}
