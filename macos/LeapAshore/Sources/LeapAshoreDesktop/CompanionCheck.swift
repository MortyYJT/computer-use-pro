import AppKit
import CUPBridge
import SwiftUI

extension WindowCheck {
    /// Only runs in our offscreen QA windows, with a disposable database and the bundled synthetic records.
    static func checkCompanion(_ m: Workspace, press: (String) async throws -> Void,
                               capture: (String) async throws -> Void, check: (Bool, String) throws -> Void) async throws {
        let c = m.companion
        guard let run = c.preview else { throw Problem("CUP not packaged") }
        defer { c.shutdown() }
        func wait(_ step: String, until predicate: () -> Bool) async throws {
            let end = Date().addingTimeInterval(110)
            while !predicate() && Date() < end { try await Task.sleep(for: .milliseconds(70)) }
            try check(predicate(), "\(step) · \(c.status) \(run.problem)")
        }
        let thread = m.advisor.thread
        m.advisor.composer = "这段草稿不应带入本机操作"
        try check(c.shortcut == .off && !c.presented && !run.running, "no automatic launch or shortcut")
        try await press("cup-toggle")
        try check(c.presented && c.thread == thread && c.request.isEmpty, "sidebar starts with an empty local request")
        try await capture("cup-panel-start")
        c.bind(.controlSpace)
        try check(m.prefs.string(forKey: "cup.shortcut") == "controlSpace", "opt-in persists in isolated preferences")
        c.panel?.appearance = NSAppearance(named: .aqua)
        try await capture("cup-panel-shortcut")
        c.bind(.off)
        let screen = NSRect(x: -1400, y: 74, width: 1400, height: 800)
        c.snap(to: screen, x: screen.maxX - 140)
        try check(m.prefs.string(forKey: "cup.placement") == "right", "remember top-right placement")
        c.snap(to: screen, x: screen.midX)
        try await press("cup-hide")
        try check(!c.presented && !run.running, "hide without launching")
        c.toggle()
        try check(c.thread == nil && c.request.isEmpty, "direct entry isolated from conversation")
        try await capture("cup-panel-direct")
        if let partial = c.samples.first(where: { $0.done < $0.items.count }) {
            c.select(partial)
            try await press("cup-prepare")
            try check(c.showingChecklist && !run.running && !c.ready, "incomplete selection stays local")
            try await capture("cup-panel-items")
            for i in partial.items.indices where !c.checked.contains(i) { try await press("cup-item-\(i)") }
            try check(c.ready, "check individual sample materials")
            c.clear()
            c.select(c.samples[0])
        }
        c.hide()
        try await press("cup-toggle")
        try await press("cup-prepare")
        try await wait("prepare ticket") { run.phase == .awaiting || !run.running }
        try check(run.canConfirm && !run.attempted && run.calls == 0, "approval gate before worker")
        try await capture("cup-panel-permission")
        try await press("cup-cancel")
        try await wait("wait for cancellation") { !run.running }
        try check(run.phase == .declined && !run.history.contains(.loading), "decline creates no worker")
        try await press("cup-back")
        try await press("cup-prepare")
        try await wait("second ticket") { run.canConfirm || !run.running }
        let stoppedTicket = run.ticket
        try await press("cup-approve")
        run.toggleHold()
        try await wait("pause acknowledged") { run.hold == .paused || !run.running }
        try check(run.hold == .paused && run.running, "paused at an execution boundary")
        try await capture("cup-panel-paused")
        try await press("cup-hide")
        try check(!c.presented && run.running && run.hold == .paused, "hide does not resume")
        try await capture("cup-notice")
        try await press("cup-rail-stop")
        try await wait("stopped from rail") { !run.running }
        try check(run.phase == .stopped && run.receipt == nil, "stop never reports success")
        try await press("cup-return")
        try await capture("cup-panel-stopped")
        try await press("cup-back")
        c.request = "请帮我填这份表，填好停在预览，不要提交。"
        try await press("cup-prepare")
        try await wait("typed instruction") { run.canConfirm || !c.busy }
        try check(run.canConfirm && c.proposalCalls == 1 && c.proposalTokens > 0, "model proposal still needs approval")
        try await capture("cup-panel-proposal")
        try check(stoppedTicket != nil && run.ticket != stoppedTicket, "new approval has its own ticket")
        try await press("cup-approve")
        c.approve()
        try await press("cup-hold")
        try await wait("hold after approval") { run.hold == .paused || !run.running }
        try check(run.hold == .paused, "held until explicit resume")
        try await press("cup-hold")
        try await wait("verified result") { !run.running }
        guard let receipt = run.receipt else { throw Problem("missing receipt \(run.problem)") }
        try check(run.phase == .verified && receipt.ticket == run.ticket, "receipt belongs to this task")
        try check(receipt.checked == 12 && receipt.submitAttempts == 0, "12 fields and no submission")
        try check(receipt.calls == 2 && run.tokens == receipt.tokens && run.tokens > 0, "two accounted visual inferences")
        try check(run.history.filter { $0 == .loading }.count == 1, "double approval launches once")
        try await capture("cup-panel-success")
        try await press("cup-evidence")
        try await capture("cup-panel-evidence")
        c.showBefore = true
        try await capture("cup-panel-original")
        c.panel?.appearance = NSAppearance(named: .darkAqua)
        c.showBefore = false
        try await capture("cup-panel-dark")
        try await press("cup-hide")
        try await capture("cup-chat")
        try check(m.advisor.composer == "这段草稿不应带入本机操作" && m.advisor.turns.isEmpty &&
                  c.thread == thread && m.advisor.thread == thread, "same thread with no extra model message")
        try await press("cup-return")
        try check(c.presented && run.receipt?.ticket == receipt.ticket, "reopened from original conversation")
        print("CUP receipt", receipt.checked, "checked", receipt.submitAttempts, "submitted",
              receipt.tokens, "visual tokens +", c.proposalTokens, "proposal tokens")
        m.advisor.startFresh(m)
        try check(!c.presented && run.phase == .idle && c.thread == nil, "new conversation clears local card")
        c.toggle()
        c.request = String(repeating: "读", count: 257)
        try await press("cup-prepare")
        try check(!c.note.isEmpty && !c.busy && c.proposalCalls == 0, "oversize request rejected as a whole")
        try await press("cup-reset-input")
        try check(c.note.isEmpty && c.request.isEmpty && !c.busy, "clear only the local input")
        c.request = "帮我把桌面文件整理好"
        try await press("cup-prepare")
        try await wait("out of scope instruction") { !c.interpreting }
        try check(!c.note.isEmpty && !c.showingChecklist && run.phase == .idle && run.ticket == nil,
                  "unsupported request never creates an approval")
        try await capture("cup-panel-unsupported")
        try await press("cup-reset-input")
        c.request = "检查材料"
        try await press("cup-prepare")
        try await wait("read-only instruction") { !c.interpreting }
        try check(c.proposalCalls == 1 && c.showingChecklist && run.phase == .idle, "read only never starts a form")
        try await press("cup-review")
        try await wait("account change during approval") { run.canConfirm || !run.running }
        try check(run.canConfirm && run.ticket != nil, "new approval before switching")
        m.clearPrivate()
        try check(c.request.isEmpty && !c.presented && c.thread == nil && run.ticket == nil &&
                  run.selected == nil && run.receipt == nil, "account switch immediately detaches pending approval")
        c.approve()
        try await wait("approval retired") { !c.busy }
        try check(run.phase == .idle && run.ticket == nil && !run.attempted, "cannot approve the previous account's task")
    }
}
