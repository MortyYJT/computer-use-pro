import Foundation
import Observation

struct Message: Identifiable {
    let id = UUID()
    let user: Bool
    var text: String
    var citations: [AdvisorEvent.Citation] = []
    var previewID: String?
}

@MainActor @Observable final class Conversation {
    private var thread = UUID().uuidString.lowercased()
    private var turn = UUID()
    private var task: Task<Void, Never>?
    private(set) var messages: [Message] = []
    private(set) var pending: AdvisorEvent?
    private(set) var busy = false
    private var receiptTicket: String?

    func reset() {
        task?.cancel()
        task = nil
        turn = UUID()
        thread = UUID().uuidString.lowercased()
        messages.removeAll()
        pending = nil
        busy = false
        receiptTicket = nil
    }

    func stop(_ model: WorkspaceModel) {
        guard busy else { return }
        turn = UUID()
        task?.cancel()
        if !model.isDemo {
            let current = thread
            Task { await model.api.stop(current) }
        }
        busy = false
        messages.append(Message(user:false, text:"已停止接收本次回复。"))
    }

    func report(_ preview: PreviewController) {
        guard let receipt = preview.receipt, receiptTicket != receipt.ticket,
              preview.phase == .verified, let selected = preview.selected else { return }
        receiptTicket = receipt.ticket
        messages.append(Message(user:false, text:"\(selected.target) 的模拟表单已核对 \(receipt.checked) 项。停在预览，未提交。"))
    }

    func send(_ text: String, model: WorkspaceModel, answer: Bool? = nil) {
        guard !model.locked, answer != nil || text.nonempty != nil else { return }
        let replyTo = pending?.id
        if answer != nil && (replyTo == nil || model.isDemo) { return }
        if answer == nil && pending != nil { return }
        pending = nil
        messages.append(Message(user:true, text:answer.map { $0 ? "确认这项修改" : "拒绝这项修改" } ?? text))
        let index = messages.count
        messages.append(Message(user:false, text:""))
        let id = UUID()
        turn = id
        busy = true
        task = Task { [weak self] in
            guard let self else { return }
            defer { if self.turn == id { self.busy = false } }
            do {
                if model.isDemo {
                    guard let selected = model.selected, model.isSample(selected) else {
                        throw AppIssue("请先在上方选择一份内置虚构申请。")
                    }
                    let config = model.resources.install
                    let result = try await Task.detached {
                        try localProposal(text, install: config)
                    }.value
                    guard self.turn == id else { return }
                    let missing = selected.customMaterials.filter { !$0.done }.map(\.label)
                    switch result {
                    case "check", "prepare":
                        if !selected.status.active {
                            self.messages[index].text = "这份申请不在准备阶段，未启动任务。"
                        } else if !missing.isEmpty {
                            self.messages[index].text = "\(selected.school) 的自查清单还缺" + missing.joined(separator:"、") + "。请在材料清单里核对。"
                        } else if result == "check" {
                            self.messages[index].text = "\(selected.target) 的示例档案齐全，自查清单 \(selected.done)/\(selected.total) 已勾选。还需要向学校核对正式要求。"
                        } else {
                            self.messages[index].text = "可以为\(selected.school)准备本地模拟网申。你确认后才会开始填写，完成后停在预览页。"
                            self.messages[index].previewID = selected.id
                        }
                    default:
                        self.messages[index].text = "体验空间可以核对自查清单或准备模拟预览。此次未执行任何操作。"
                    }
                } else {
                    let approval = answer.flatMap { flag in replyTo.map { ($0, flag) } }
                    try await model.api.chat(thread:thread, text:text, approval:approval) { [weak self] event in
                        guard let self, self.turn == id else { return }
                        switch event.type {
                        case "token": self.messages[index].text += event.text ?? ""
                        case "citations": self.messages[index].citations = event.citations ?? []
                        case "confirm":
                            if let summary = event.summary, event.id?.nonempty != nil {
                                self.messages[index].text += "\n" + summary
                                self.pending = event
                            } else { self.messages[index].text += "无法核对修改编号，未执行。" }
                        case "error": self.messages[index].text += event.message ?? "顾问服务暂不可用。"
                        case "stopped": self.messages[index].text += "本轮已停止。"
                        default: break
                        }
                    }
                    if self.turn == id {
                        if self.messages[index].text.isEmpty { self.messages[index].text = "本轮没有可显示的回复。" }
                        await model.refresh()
                    }
                }
            } catch {
                guard self.turn == id else { return }
                self.messages[index].text += error.localizedDescription
            }
        }
    }
}

private func localProposal(_ text: String, install: Installation) throws -> String {
    struct Proposal: Decodable { let action: String }
    let root = URL(fileURLWithPath: install.root)
    let process = Process(), input = Pipe(), output = Pipe()
    process.executableURL = root.appendingPathComponent(".local/mlx-env/bin/python")
    process.currentDirectoryURL = root
    process.arguments = ["-IB", root.appendingPathComponent("scripts/route-study.py").path]
    process.environment = ["PATH": install.path, "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory(), "LANG":"en_US.UTF-8"]
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    DispatchQueue.global().asyncAfter(deadline: .now() + 40) { if process.isRunning { process.terminate() } }
    var data = try JSONEncoder().encode(text)
    data.append(10)
    try input.fileHandleForWriting.write(contentsOf: data)
    try input.fileHandleForWriting.close()
    let result = try output.fileHandleForReading.readToEnd() ?? Data()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw AppIssue("本机模型没有返回有效结果。") }
    return try JSONDecoder().decode(Proposal.self, from:result).action
}
