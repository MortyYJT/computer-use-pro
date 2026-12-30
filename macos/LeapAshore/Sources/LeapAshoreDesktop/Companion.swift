import AppKit
import CryptoKit
import CUPBridge
import Observation
import SwiftUI

struct PracticeForm: Decodable, Identifiable, Equatable {
    let id, school, name, round, status: String
    let items: [String]
    let done: Int
    var target: String { school + " · " + name }
}

private struct PracticeSet: Decodable { let applications: [PracticeForm] }
struct PracticeSelection: Equatable {
    let form: PracticeForm
    let checked: Set<Int>
}
typealias PracticeRun = PreviewRun<PracticeSelection, String>

/// No references to the account, profile, files, advisor draft, or API credentials.
@MainActor @Observable final class Companion {
    let samples: [PracticeForm]
    private(set) var preview: PracticeRun?
    private(set) var selected: PracticeForm?
    private(set) var checked = Set<Int>()
    private(set) var presented = false
    private(set) var shortcut = BarShortcut.off
    private(set) var shortcutIssue = ""
    private(set) var thread: String?
    private(set) var interpreting = false
    private(set) var showingChecklist = false
    private(set) var note = ""
    private(set) var proposalTokens = 0
    private(set) var proposalCalls = 0
    private(set) var incompleteUsage = false
    var request = ""
    var enlarged = false
    var showBefore = false
    private let prefs: UserDefaults
    private let testing: Bool
    private let file: URL
    private let install: Installation?
    private let hotkey = BarHotKey()
    private var proposal: Process?
    private var position: BarPosition
    private var height: CGFloat = 148
    private var screen: NSRect = .zero
    @ObservationIgnored private(set) var panel: CompanionPanel?

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    init(resources: URL, prefs: UserDefaults, testing: Bool) {
        self.prefs = prefs
        self.testing = testing
        position = BarPosition(rawValue: prefs.string(forKey: "cup.placement") ?? "") ?? .center
        file = resources.appendingPathComponent("Demo.json")
        let config = try? Data(contentsOf: resources.appendingPathComponent("Installation.json"))
        install = config.flatMap { try? JSONDecoder().decode(Installation.self, from: $0) }
        let data = (try? Data(contentsOf: file)) ?? Data()
        let available = (try? JSONDecoder().decode(PracticeSet.self, from: data))?.applications ?? []
        samples = available
        if let install, !available.isEmpty {
            let digest = Self.digest(data)
            preview = PracticeRun(install: install, digest: digest, controls: true) { choice, current in
                let form = choice.form
                guard current == digest, available.contains(form), !form.items.isEmpty,
                    ["applying", "considering"].contains(form.status),
                    choice.checked.isSubset(of: Set(form.items.indices)) else { return nil }
                return FormReference(id: form.id, target: form.target,
                    checked: choice.checked.sorted().map { "c-\($0)" }, ready: choice.checked.count == form.items.count)
            }
        }
        if let first = available.first { select(first) }
        hotkey.action = { [weak self] in self?.toggle() }
        if !testing, let key = BarShortcut(rawValue: prefs.string(forKey: "cup.shortcut") ?? "") {
            bind(key)
        }
    }

    var available: Bool { preview != nil && install.map { FileManager.default.isReadableFile(atPath: $0.launcher.path) } == true }
    var busy: Bool { interpreting || preview?.running == true }
    var active: Bool { busy || (preview?.phase ?? .idle) != .idle || showingChecklist || !note.isEmpty }
    var status: String {
        if interpreting { return "正在理解本机指令" }
        if let p = preview, p.phase != .idle {
            switch p.hold {
            case .requested: return "正在暂停，等待当前一步结束"
            case .paused: return "已暂停，等待你继续"
            case .resuming: return "正在复核现场"
            case .active: return p.phase.title
            }
        }
        if showingChecklist { return "核对示例材料" }
        if !note.isEmpty { return "本机操作 · 未执行" }
        return "本机操作"
    }
    var ready: Bool { selected.map { $0.items.count == checked.count } ?? false }
    var selection: PracticeSelection? { selected.map { PracticeSelection(form: $0, checked: checked) } }
    private var currentDigest: String {
        (try? Data(contentsOf: file)).map(Self.digest) ?? ""
    }

    func select(_ form: PracticeForm) {
        guard samples.contains(form), !busy else { return }
        load(form)
    }

    private func load(_ form: PracticeForm) {
        selected = form
        checked = Set(form.items.indices.prefix(max(0, form.done)))
    }

    func check(_ i: Int) {
        guard !busy, selected?.items.indices.contains(i) == true else { return }
        if !checked.insert(i).inserted { checked.remove(i) }
    }

    func bind(_ key: BarShortcut) {
        shortcutIssue = ""
        guard key != shortcut else { return }
        guard testing || hotkey.bind(key) else {
            shortcutIssue = "这个快捷键不可用，请选择其他组合。"
            if !presented { show() }
            return
        }
        shortcut = key
        prefs.set(key.rawValue, forKey: "cup.shortcut")
    }

    func toggle(thread origin: String? = nil) {
        if presented { hide(); return }
        show(thread: origin)
    }

    func show(thread origin: String? = nil) {
        if !active && request.isEmpty { thread = origin }
        if presented { return }
        let window = panel ?? CompanionPanel()
        panel = window
        window.hideBar = { [weak self] in self?.hide() }
        let monitor = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        screen = monitor?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 850)
        let w = position.frame(on: screen, height: height).width
        let view = NSHostingView(rootView: CompanionBar(c: self, width: w, maxHeight: screen.height - 24))
        view.sizingOptions = []
        window.contentView = view
        let theme = prefs.string(forKey: "appearance")
        window.appearance = theme == "dark" ? NSAppearance(named: .darkAqua) :
            theme == "light" ? NSAppearance(named: .aqua) : nil
        presented = true
        place()
        if testing { window.orderBack(nil) }
        else { window.makeKeyAndOrderFront(nil) }
    }

    func resize(_ size: CGFloat) {
        guard size.isFinite, size > 24, abs(size - height) > 0.5 else { return }
        height = ceil(size)
        place()
    }

    func snap(to area: NSRect, x: CGFloat) {
        screen = area
        position = .nearest(x, in: area)
        prefs.set(position.rawValue, forKey: "cup.placement")
        place()
    }

    private func place() {
        guard presented, let panel else { return }
        var rect = position.frame(on: screen, height: height)
        if testing { rect.origin.x = -14000 }
        panel.setFrame(rect, display: true)
    }

    func hide() {
        presented = false
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    func prepare() {
        guard !busy, preview?.phase == .idle, let selection else { return }
        note = ""
        guard ready else { showingChecklist = true; return }
        showingChecklist = false
        preview?.prepare(selection, profile: currentDigest, local: true)
    }

    func approve() {
        preview?.approve(current: selection, profile: currentDigest, local: true)
    }

    func stop() {
        if interpreting {
            if let proposal, proposal.isRunning { proposal.terminate() }
            proposal = nil
            interpreting = false
            incompleteUsage = true
            note = "已停止理解指令，未启动填写。"
        } else { preview?.cancel() }
    }

    func clear() {
        guard !busy else { return }
        preview?.clear()
        clearFields()
    }

    private func clearFields() {
        enlarged = false
        showBefore = false
        note = ""
        showingChecklist = false
        proposalTokens = 0
        proposalCalls = 0
        incompleteUsage = false
        request = ""
    }

    func endConversation(_ id: String) {
        if thread == id { reset() }
    }

    func reset() {
        hide()
        thread = nil
        if interpreting { stop() }
        preview?.discard()
        clearFields()
        if let first = samples.first { load(first) }
    }

    func shutdown() {
        hotkey.invalidate()
        stop()
        hide()
    }

    /// The optional local intent classifier proposes one closed operation. It cannot approve one.
    func propose() {
        guard !busy, preview?.phase == .idle, let install else { return }
        let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { prepare(); return }
        guard text.unicodeScalars.count <= 256 else { note = "请把指令缩短到 256 字以内。"; return }
        let root = URL(fileURLWithPath: install.root)
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = root.appendingPathComponent(".local/mlx-env/bin/python")
        process.arguments = ["-IB", root.appendingPathComponent("scripts/route-study.py").path]
        process.currentDirectoryURL = root
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.environment = ["PATH": install.path, "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory(),
                               "LANG":"en_US.UTF-8"]
        do {
            try process.run()
            try input.fileHandleForWriting.write(contentsOf: JSONEncoder().encode(text) + Data([10]))
            try input.fileHandleForWriting.close()
        } catch {
            if process.isRunning { process.terminate() }
            note = "本机模型暂不可用。可以直接选择示例，核对后预填。"
            return
        }
        note = ""
        interpreting = true
        proposal = process
        DispatchQueue.global().asyncAfter(deadline: .now() + 40) {
            if process.isRunning { process.terminate() }
        }
        let stream = output.fileHandleForReading
        Task { [weak self] in
            let result = await Task.detached {
                let data = try? stream.readToEnd()
                process.waitUntilExit()
                guard process.terminationStatus == 0, let data, data.count < 16384 else { return nil as Suggestion? }
                return try? JSONDecoder().decode(Suggestion.self, from: data)
            }.value
            guard let self, self.proposal === process else { return }
            self.interpreting = false
            self.proposal = nil
            guard let result, let call = result.calls.first, result.calls.count == 1,
                  (1...8192).contains(call.input), (0...16).contains(call.output) else {
                self.incompleteUsage = true
                self.note = "没有收到可核验的建议，未启动填写。"
                return
            }
            self.proposalCalls += 1
            self.proposalTokens += call.input + call.output
            switch result.action {
            case "check": self.showingChecklist = true
            case "prepare": self.prepare()
            default: self.note = "演示只支持检查材料或预填模拟网申。请修改指令。"
            }
        }
    }
}

private struct Suggestion: Decodable, Sendable {
    struct Call: Decodable, Sendable { let input, output: Int }
    let action: String
    let calls: [Call]
}
