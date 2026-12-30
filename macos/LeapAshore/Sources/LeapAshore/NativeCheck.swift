import AppKit
import SwiftUI

/// In-process QA uses a new practice directory and the app's own view tree only.
/// No system events, screen capture, logged-in account or test-only approval path.
@MainActor enum NativeCheck {
    static func run() async throws {
        let config = try MacResources(folder: Bundle.main.resourceURL!)
        let storage = URL(fileURLWithPath:config.install.root).appendingPathComponent(".local/native/verify-" + UUID().uuidString)
        try FileManager.default.createDirectory(at:storage,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let model = WorkspaceModel(resources:config,directory:storage)
        let host = NSHostingView(rootView:Workbench(model:model))
        let window = NSWindow(contentRect:NSRect(x:-12000,y:0,width:1110,height:790),
                              styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView = host
        window.appearance = NSAppearance(named:.aqua)
        window.orderBack(nil)
        print("Evidence",storage.path)
        var checks = [String]()
        func check(_ condition: Bool,_ name: String) throws {
            guard condition else { throw AppIssue(name + " [" + model.preview.phase.rawValue + "] " + model.preview.problem) }
            checks.append(name)
        }
        func wait(_ name:String, timeout:Double = 18, until predicate: () -> Bool) async throws {
            let end = Date().addingTimeInterval(timeout)
            while !predicate() {
                if Date() >= end { throw AppIssue(name + " [" + model.preview.phase.rawValue + "] " + model.preview.problem) }
                try await Task.sleep(for:.milliseconds(50))
            }
        }
        let preview = model.preview
        func review() async throws {
            try await wait("no confirmation") { preview.phase == .awaiting || !preview.running }
            try check(preview.canConfirm && preview.receipt == nil,"approval-required-\(checks.count)")
        }
        func returnHome() async throws {
            try await press("nav-rectangle.grid.2x2")
            try check(model.page == .overview, "navigation-home-\(checks.count)")
        }
        defer { if preview.running { preview.cancel() } }
        func capture(_ name: String) async throws {
            try await Task.sleep(for:.milliseconds(260))
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            guard let pixels = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(host.bounds.width),
                         pixelsHigh:Int(host.bounds.height),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,
                         colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0) else { throw AppIssue("capture") }
            host.cacheDisplay(in:host.bounds,to:pixels)
            guard let data = pixels.representation(using:.png,properties:[:]) else { throw AppIssue("image") }
            try data.write(to:storage.appendingPathComponent(name + ".png"))
        }
        func find(_ id: String, in view: NSView) -> NSView? {
            if view.identifier?.rawValue == id { return view }
            for part in view.subviews {
                if let value = find(id, in:part) { return value }
            }
            return nil
        }
        func press(_ id: String) async throws {
            try await Task.sleep(for:.milliseconds(180))
            guard let view = find(id,in:host) else { throw AppIssue("missing control " + id) }
            let point = view.convert(NSPoint(x:view.bounds.midX,y:view.bounds.midY),to:nil)
            guard NSPointInRect(point, host.bounds) else { throw AppIssue("control offscreen " + id) }
            func event(_ type:NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with:type, location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                                   windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            }
            // Send to the test NSWindow only. No global cursor or device event.
            NSApp.postEvent(event(.leftMouseUp), atStart:true)
            window.sendEvent(event(.leftMouseDown))
            try await Task.sleep(for:.milliseconds(240))
        }

        try await capture("overview")
        try await press("nav-folder")
        try check(model.page == .applications, "applications-page")
        try await capture("applications")
        try await press("nav-checklist")
        try check(model.page == .checklist, "materials-page")
        try await capture("materials")
        try await press("material-shore-c-3")
        try check(model.selectedOrStored("shore")?.done == 4,"edit-material")
        let persisted = try model.disk.load()
        try check(persisted?.records.first(where: { $0.id == "shore" })?.done == 4,"reopen-local-workspace")
        try await press("material-shore-c-3")
        try await press("nav-building.columns")
        try await wait("catalogue") { !model.localCatalog.isEmpty || model.programsIssue != nil }
        try check(model.localCatalog.count > 100, "offline-library")
        try await capture("library")
        try await press("nav-person.crop.circle")
        try check(model.page == .profile,"profile-page")
        try await capture("profile")
        try await press("nav-cursorarrow.motionlines")
        try check(model.page == .computer,"computer-page")
        try await capture("computer")
        try await returnHome()
        try await press("overview-preview")
        try await review()
        try await capture("approval")
        try await press("cancel-preview")
        try await wait("cancel") { !preview.running }
        try check(preview.phase == .declined && !preview.history.contains(.loading), "cancel-before-execution")

        try await press("nav-bubble.left.and.bubble.right")
        try check(model.page == .advisor,"advisor-page")
        try await capture("advisor")
        try await press("suggestion-checklist")
        try await press("send-message")
        try await wait("check route",timeout:45) { !model.chat.busy }
        try await capture("read-only")
        try check(model.chat.messages.last?.text.contains("4/4") == true && !preview.running,"local-read-only")
        try await press("new-chat")
        try await press("suggestion-cursorarrow.motionlines")
        try await press("send-message")
        try await wait("preview route",timeout:45) { !model.chat.busy }
        try check(model.chat.messages.last?.previewID == "lake" && !preview.running,"model-proposes-no-execution")
        try await capture("proposal")
        try await press("chat-delegate")
        try await review()
        try await press("approve-preview")
        try await wait("worker started",timeout:35) { preview.phase == .loading || !preview.running }
        try check(preview.phase == .loading, "worker-started")
        try await press("stop-preview")
        try await wait("stop worker") { !preview.running }
        try check(preview.phase == .stopped && preview.receipt == nil, "stop-during-worker")
        try await capture("stopped")

        let previousTicket = preview.ticket
        try await press("nav-bubble.left.and.bubble.right")
        try await press("chat-delegate")
        try await review()
        try check(previousTicket != nil && previousTicket != preview.ticket, "new-ticket-after-stop")
        try await press("approve-preview")
        try await wait("verified receipt", timeout:80) { !preview.running }
        try check(preview.phase == .verified && preview.receipt?.ticket == preview.ticket, "matching-receipt")
        try check(preview.history == [.starting,.awaiting,.checking,.loading,.choosing,.filling,.reviewing,.verified],
                  "real-progress-events")
        try check(preview.receipt?.calls == 2,"two-vlm-calls")
        try check(preview.receipt?.checked == 12 && preview.receipt?.submitAttempts == 0,"all-fields-no-submission")
        try check(preview.receipt?.before.isValid == true && preview.receipt?.after.isValid == true,"both-browser-frames")
        try await capture("verified")
        try check(model.chat.messages.filter({ $0.text.contains("12") }).count == 1, "receipt-in-advisor-once")
        try await press("nav-bubble.left.and.bubble.right")
        try await capture("advisor-result")
        window.appearance = NSAppearance(named:.darkAqua)
        window.setContentSize(NSSize(width:958,height:644))
        try await returnHome()
        try await capture("compact-dark")
        let results: [String:Any] = ["passed":checks,"checks":checks.count,
            "catalogue":model.localCatalog.count, "schools":Set(model.localCatalog.compactMap(\.original)).count,
            "model":preview.receipt?.model ?? "", "checked":preview.receipt?.checked ?? 0,
            "submitAttempts":preview.receipt?.submitAttempts ?? -1,
            "source":"isolated SwiftUI window with practice data", "runtime":"SkyDiveRuntime",
            "calls":preview.receipt?.calls ?? 0,"elapsedMs":preview.receipt?.milliseconds ?? 0,
            "tokens":preview.receipt?.tokens ?? 0,"phases":preview.history.map(\.rawValue)]
        try JSONSerialization.data(withJSONObject:results,options:[.prettyPrinted,.sortedKeys])
            .write(to:storage.appendingPathComponent("checks.json"))
        print("Verified",checks.count,"native checks")
    }
}

private struct TestMarker: NSViewRepresentable {
    let key: String
    final class PassThrough: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> PassThrough {
        let marker = PassThrough()
        marker.identifier = NSUserInterfaceItemIdentifier(key)
        return marker
    }
    func updateNSView(_ view: PassThrough,context: Context) {
        view.identifier = NSUserInterfaceItemIdentifier(key)
    }
}

extension View {
    func controlID(_ id: String) -> some View {
        self.accessibilityIdentifier(id).background {
            if CommandLine.arguments.dropFirst().first == "--verify-native" {
                TestMarker(key:id).allowsHitTesting(false)
            }
        }
    }
}
