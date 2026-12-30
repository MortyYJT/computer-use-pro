import AppKit
import Observation

package struct Installation: Codable {
    package init(root: String, api: String, path: String) {
        self.root = root; self.api = api; self.path = path
    }
    package let root: String
    package let api: String
    package let path: String
    package var launcher: URL { URL(fileURLWithPath: root).appendingPathComponent("scripts/check-leapashore.py") }
}

package enum PreviewPhase: String {
    case idle, starting, awaiting, checking, loading, choosing, filling, reviewing
    case stopping, declined, stopped, verified, blocked
    package var busy: Bool {
        switch self {
        case .idle, .declined, .stopped, .verified, .blocked: return false
        default: return true
        }
    }
    package var title: String {
        switch self {
        case .idle: return "选择一份申请"
        case .starting: return "正在核对申请资料"
        case .awaiting: return "等待你的确认"
        case .checking: return "正在复查授权和资料版本"
        case .loading: return "正在加载本机图文模型"
        case .choosing: return "正在识别目标院校"
        case .filling: return "正在填写两页申请表"
        case .reviewing: return "正在核验预览和填写内容"
        case .stopping: return "正在停止本机任务"
        case .declined: return "已取消，未启动填写"
        case .stopped: return "已停止，结果未确认"
        case .verified: return "已核验，停在预览页"
        case .blocked: return "本次任务未完成"
        }
    }
}

package struct WorkerEvent: Decodable {
    package let event: String
    package var reason: String?
    package var ticket: String?
    package var target: String?
    package var fields: Int?
    package var checked: Int?
    package var submitAttempts: Int?
    package var verified: Bool?
    package var frames: [Data]?
    package var calls: Int?
    package var tokens: Int?
    package var elapsedMs: Int?
    package var model: String?
    package var runtime: String?

    package init(event: String, ticket: String, target: String, checked: Int, submitAttempts: Int,
                 verified: Bool, frames: [Data], calls: Int, tokens: Int, elapsedMs: Int,
                 model: String, runtime: String) {
        self.event = event; self.ticket = ticket; self.target = target; self.checked = checked
        self.submitAttempts = submitAttempts; self.verified = verified; self.frames = frames
        self.calls = calls; self.tokens = tokens; self.elapsedMs = elapsedMs
        self.model = model; self.runtime = runtime
    }
}

package struct PreviewReceipt {
    package let ticket: String
    package let before: NSImage
    package let after: NSImage
    package let checked: Int
    package let submitAttempts: Int
    package let calls: Int
    package let tokens: Int
    package let milliseconds: Int
    package let model: String

    package init?(message: WorkerEvent, ticket: String, target: String) {
        guard message.event == "verified", message.ticket == ticket, message.target == target,
              let checked = message.checked, checked == 12, let attempts = message.submitAttempts, attempts == 0,
              message.verified == true,
              message.runtime == "SkyDiveRuntime", let frames = message.frames, frames.count == 2,
              frames[0] != frames[1], let before = NSImage(data: frames[0]), let after = NSImage(data: frames[1]),
              let calls = message.calls, calls == 2, let time = message.elapsedMs, time > 0,
              let tokens = message.tokens, tokens > 0, let model = message.model, !model.isEmpty else { return nil }
        self.ticket = ticket
        self.before = before
        self.after = after
        self.checked = checked
        self.submitAttempts = attempts
        self.calls = calls
        self.tokens = tokens
        self.milliseconds = time
        self.model = model
    }
}

/// Only identifiers and the fixture digest may cross the process boundary.
package struct FormReference: Equatable {
    let id: String
    let target: String
    let checked: [String]
    let ready: Bool

    package init(id: String, target: String, checked: [String], ready: Bool) {
        self.id = id; self.target = target; self.checked = checked; self.ready = ready
    }
}

package enum Hold: Equatable { case active, requested, paused, resuming }

@MainActor @Observable package final class PreviewRun<Record: Equatable, ProfileData> {
    package private(set) var phase: PreviewPhase = .idle
    package private(set) var selected: Record?
    package private(set) var receipt: PreviewReceipt?
    package private(set) var problem = ""
    package private(set) var ticket: String?
    package private(set) var history: [PreviewPhase] = []
    package private(set) var deadline: Date?
    package private(set) var running = false
    private var child: Process?
    private var input: FileHandle?
    private var attempt = UUID()
    private var approved = false
    private var discarding = false
    private let config: Installation
    private let digest: String
    private let controls: Bool
    private let resolve: (Record, ProfileData) -> FormReference?
    private var scope: FormReference?
    private var rechecked = false
    package private(set) var hold = Hold.active
    package private(set) var tokens = 0
    package private(set) var calls = 0
    package private(set) var attempted = false

    package init(install: Installation, digest: String, controls: Bool = false,
                 resolve: @escaping (Record, ProfileData) -> FormReference?) {
        self.config = install
        self.digest = digest
        self.controls = controls
        self.resolve = resolve
    }

    package var canHold: Bool {
        controls && approved && running && phase.busy && phase != .stopping && receipt == nil
    }

    package func toggleHold() {
        guard canHold, let ticket else { return }
        switch hold {
        case .active:
            hold = .requested
            send(["ticket": ticket, "control": "pause"])
        case .paused:
            hold = .resuming
            send(["ticket": ticket, "control": "resume"])
        default: break
        }
    }

    package var canConfirm: Bool {
        phase == .awaiting && !approved && deadline.map { $0 > Date() } == true
    }

    package func prepare(_ record: Record, profile: ProfileData, local: Bool) {
        guard !running else { return }
        clear()
        selected = record
        guard local, let form = resolve(record, profile) else {
            return fail("本次只开放内置虚构申请，个人申请不会交给执行器。")
        }
        guard form.ready else { return fail("请先核对清单和申请状态。") }
        scope = form
        guard FileManager.default.isReadableFile(atPath: config.launcher.path) else {
            return fail("找不到已安装的 CUP 工作区，请检查是否移动过项目目录。")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-IB", config.launcher.path, "--mac"]
        process.currentDirectoryURL = URL(fileURLWithPath: config.root)
        process.environment = ["PATH": config.path, "HOME": NSHomeDirectory(), "LANG":"en_US.UTF-8",
                               "TMPDIR": NSTemporaryDirectory(), "LEAPASHORE_API": config.api]
        let requests = Pipe(), events = Pipe()
        process.standardInput = requests
        process.standardOutput = events
        process.standardError = FileHandle.nullDevice
        let run = UUID()
        attempt = run
        advance(.starting)
        do {
            try process.run()
            child = process
            input = requests.fileHandleForWriting
            running = true
        } catch {
            return fail("无法启动本机执行环境，请检查安装位置。")
        }
        var request: [String: Any] = ["application": form.id, "checked": form.checked, "fixture": digest]
        if controls { request["protocol"] = 2 }
        send(request)
        let stream = events.fileHandleForReading
        // A final receipt contains two small JPEGs. Read the pipe while the process
        // runs so the child cannot deadlock on a full pipe.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var bytes = Data()
            while true {
                let chunk = stream.availableData
                if chunk.isEmpty { break }
                bytes.append(chunk)
                if bytes.count > 1_048_576 { break }
                while let end = bytes.firstIndex(of: 10) {
                    let line = Data(bytes[..<end])
                    bytes.removeSubrange(...end)
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.attempt == run else { return }
                        self.receive(line)
                    }
                }
            }
            if !bytes.isEmpty {
                // A truncated last frame or oversized message invalidates even an earlier receipt.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.attempt == run, self.phase != .stopping else { return }
                    self.fail("响应不完整，无法核验结果。")
                }
            }
            try? stream.close()
            process.waitUntilExit()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.attempt == run else { return }
                self.finish(exit: process.terminationStatus)
            }
        }
    }

    package func approve(current: Record?, profile: ProfileData, local: Bool) {
        guard phase == .awaiting, !approved else { return }
        guard canConfirm, let ticket, let current, current == selected, local,
              let scope, resolve(current, profile) == scope else {
            return fail("确认已过期或资料有变动，请重新核对。")
        }
        attempted = true
        approved = true
        deadline = nil
        advance(.checking)
        send(["ticket": ticket, "approve": true])
    }

    package func cancel() {
        guard running, phase.busy, phase != .stopping else { return }
        if phase == .awaiting, let ticket {
            send(["ticket":ticket, "approve":false])
        }
        hold = .active
        advance(.stopping)
        closeInput()
    }

    /// Detach immediately on an account or conversation change, even while the worker exits.
    package func discard() {
        guard running else { clear(); return }
        discarding = true
        cancel()
        receipt = nil
        deadline = nil
        scope = nil
        selected = nil
        ticket = nil
        problem = ""
        attempted = false
        tokens = 0
        calls = 0
    }

    package func clear() {
        guard !running else { return }
        phase = .idle
        discarding = false
        scope = nil
        rechecked = false
        attempted = false
        tokens = 0
        calls = 0
        hold = .active
        selected = nil
        approved = false
        receipt = nil
        ticket = nil
        deadline = nil
        history.removeAll()
        problem = ""
    }

    private func advance(_ next: PreviewPhase) {
        phase = next
        history.append(next)
    }
    private func closeInput() {
        try? input?.close()
        input = nil
    }
    private func send(_ message: [String: Any]) {
        guard let input else { return fail("任务通道已关闭。") }
        do {
            var bytes = try JSONSerialization.data(withJSONObject: message)
            bytes.append(10)
            try input.write(contentsOf: bytes)
        } catch {
            fail("无法发送确认，已停止。")
        }
    }
    private func fail(_ reason: String) {
        receipt = nil
        deadline = nil
        problem = reason
        hold = .active
        advance(.blocked)
        closeInput()
    }
    private func receive(_ data: Data) {
        guard running, phase != .stopping, phase != .blocked else { return }
        guard let event = try? JSONDecoder().decode(WorkerEvent.self, from: data),
              let selected = scope else { return fail("收到无法核验的响应。") }
        if controls && approved {
            switch event.event {
            case "stopped" where event.ticket == ticket:
                return fail(hold == .paused ? "暂停已超时或任务已中断，结果未确认。" : "任务已中断，结果未确认。")
            case "paused" where hold == .requested:
                hold = .paused
                return
            case "resumed" where hold == .resuming:
                hold = .active
                return
            case "usage":
                guard let count = event.calls, let total = event.tokens, count == calls + 1,
                      count <= 2, total > tokens,
                      (count == 1 && phase == .choosing) || (count == 2 && phase == .reviewing)
                else { return fail("模型用量与任务不匹配，结果待核对。") }
                calls = count
                tokens = total
                return
            default: break
            }
        }
        guard hold != .paused && hold != .resuming else { return fail("暂停期间收到异常进度，结果待核对。") }
        switch (phase, event.event) {
        case (.starting, "awaiting"):
            guard let key = event.ticket, UUID(uuidString: key) != nil, event.target == selected.target,
                  event.fields == 12 else { return fail("申请目标不一致，已阻止操作。") }
            ticket = key
            deadline = Date().addingTimeInterval(89)
            advance(.awaiting)
        case (.checking, "checking") where event.ticket == ticket && approved && !rechecked: rechecked = true
        case (.checking, "loading") where approved && rechecked: advance(.loading)
        case (.loading, "choosing"): advance(.choosing)
        case (.choosing, "filling"): advance(.filling)
        case (.filling, "reviewing"): advance(.reviewing)
        case (.reviewing, "verified") where approved:
            guard let ticket, receipt == nil, let verified = PreviewReceipt(message: event, ticket: ticket, target: selected.target)
            else { return fail("回执与当前任务不匹配，请核对。") }
            guard hold == .active, !controls || (verified.calls == calls && verified.tokens == tokens)
            else { return fail("用量或暂停状态与回执不符，结果待核对。") }
            receipt = verified
        case (_, "expired"): fail("确认已过期，未启动填写。请重新发起。")
        case (_, "blocked"):
            switch event.reason {
            case "checklist-incomplete": fail("材料清单尚未完成。")
            case "selection-changed", "fixture-changed": fail("申请资料有变化，请重新核对。")
            default: fail("无法验证目标或结果。已停止，不会自动重试。")
            }
        default: fail("任务状态不一致，已停止。")
        }
    }
    private func finish(exit: Int32) {
        closeInput()
        child = nil
        hold = .active
        running = false
        deadline = nil
        if discarding {
            clear()
        } else if phase == .stopping {
            receipt = nil
            advance(approved ? .stopped : .declined)
        } else if phase == .blocked {
            return
        } else if approved && phase == .reviewing && receipt != nil && exit == 0 {
            advance(.verified)
        } else if !approved && phase == .starting {
            fail("无法连接本机演示环境。请检查 Docker、LeapAshore 后端及 CUP 目录。")
        } else {
            fail("连接中断或没有可核验的回执，未确认执行结果。")
        }
    }
}
