import AppKit
import CUPBridge
import SwiftUI

struct ShortcutChoices: View {
    let c: Companion
    var body: some View {
        Menu("全局快捷键") { ShortcutOptions(c: c) }
    }
}

private struct ShortcutOptions: View {
    let c: Companion
    var body: some View {
        ForEach(BarShortcut.allCases, id: \.self) { key in
            Button { c.bind(key) } label: {
                if c.shortcut == key { Label(key.label, systemImage: "checkmark") }
                else { Text(key.label) }
            }
        }
    }
}

struct CompanionEntry: View {
    let m: Workspace
    let folded: Bool
    var body: some View {
        let c = m.companion
        HStack(spacing: 1) {
            Button {
                c.toggle(thread: m.route == .advisor ? m.advisor.thread : nil)
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: c.busy ? "waveform.circle.fill" :
                        (c.preview?.phase == .verified ? "checkmark.circle" : "cursorarrow.rays"))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(c.busy ? Color.attention : Color.ink)
                        .frame(width: 20)
                    if !folded {
                        Text(c.preview?.phase == .verified ? "本机操作 · 查看回执" : c.status)
                            .type(13, .medium).lineLimit(1)
                        Spacer(minLength: 0)
                        if !c.active && c.shortcut != .off { Text(c.shortcut.label).type(11, .regular, .dim) }
                    }
                }
                .padding(.horizontal, folded ? 3 : 9).frame(maxWidth: .infinity, minHeight: 34)
            }.buttonStyle(Tap(.row, selected: c.presented)).qa("cup-toggle")
                .help(c.presented ? "收起悬浮条，任务继续" : "唤起本机操作")
                .accessibilityLabel(c.presented ? "收起本机操作" : "唤起本机操作")
            if !folded && c.busy {
                Button { c.stop() } label: {
                    Image(systemName: "stop.circle").font(.system(size: 16)).frame(width: 25, height: 28)
                }.buttonStyle(Tap(.negative)).help("停止本机任务").accessibilityLabel("停止本机任务").qa("cup-rail-stop")
            }
        }.contextMenu {
            ShortcutChoices(c: c)
            if c.busy { Button("停止本机任务") { c.stop() } }
        }.padding(.vertical, 3)
    }
}

/// An entry in the original advisor thread, separate from messages sent to the online model.
struct CompanionNote: View {
    let c: Companion
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: c.preview?.phase == .verified ? "checkmark.circle" : "cursorarrow.rays")
            VStack(alignment: .leading, spacing: 3) {
                Text(c.status).type(13, .medium).lineLimit(2)
                Text(c.preview?.phase == .verified ? "示例 · 已核对 12 项 · 未提交" : "本机操作 · 虚构申请")
                    .type(12, .regular, .dim)
            }
            Spacer(minLength: 0)
            if c.busy { Button("停止") { c.stop() }.buttonStyle(Tap(.negative)) }
            Button(c.preview?.phase == .verified ? "查看回执" : "查看") { c.show() }
                .buttonStyle(Tap(.secondary, small: true)).qa("cup-return")
        }.padding(.horizontal, 15).padding(.vertical, 8)
        Rule()
    }
}

struct CompanionBar: View {
    @Bindable var c: Companion
    let width: CGFloat
    let maxHeight: CGFloat
    @FocusState private var editing: Bool
    @State private var measured: CGFloat = 148

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                title
                if !c.shortcutIssue.isEmpty { Text(c.shortcutIssue).type(12, .medium, .caution) }
                if c.available, let run = c.preview, let form = c.selected {
                    if c.interpreting { running }
                    else if run.phase == .idle {
                        if c.showingChecklist { checklist(form) }
                        else { request(form) }
                    } else {
                        Text(form.target + " · " + form.round).type(13, .medium)
                        switch run.phase {
                        case .awaiting: authorize(run)
                        case .verified:
                            if let receipt = run.receipt { receiptView(receipt) }
                        case .stopped, .blocked, .declined:
                            endState(run)
                        default: running
                        }
                    }
                } else {
                    Text("未找到本机执行环境，请检查 CUP 和 MiniSkydive 的安装位置。")
                        .type(13, .regular, .sub).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 14)
            .frame(width: width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                measured = ceil($0)
                c.resize(min(measured, maxHeight))
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: width, height: min(measured, maxHeight), alignment: .top)
        .background(Color.float).clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        .box(17, color: .border)
        .onAppear { editing = !c.active }
        .onExitCommand { c.hide() }
    }

    private var title: some View {
        HStack(spacing: 8) {
            VStack(spacing: 2) {
                ForEach(0..<3) { _ in
                    HStack(spacing: 2) {
                        Circle().frame(width: 2.5, height: 2.5)
                        Circle().frame(width: 2.5, height: 2.5)
                    }
                }
            }.foregroundStyle(Color.dim).frame(width: 17, height: 25)
                .overlay { BarGrip { area, x in c.snap(to: area, x: x) } }.help("拖到屏幕顶部的左侧、中间或右侧")
            if c.busy && c.preview?.phase != .awaiting && c.preview?.hold != .paused {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: c.preview?.phase == .verified ? "checkmark.circle.fill" : "cursorarrow.rays")
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Color.ink)
            }
            Text(c.status).type(13, .semibold).lineLimit(1).minimumScaleFactor(0.86)
            Spacer(minLength: 0)
            Text("演示").type(11, .medium, .sub).padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color.hover, in: Capsule())
            Menu {
                Section("全局快捷键") { ShortcutOptions(c: c) }
                Divider()
                Button("顶部居中") {
                    if let frame = c.panel?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
                        c.snap(to: frame, x: frame.midX)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "keyboard").font(.system(size: 12))
                    Text(c.shortcut == .off ? "设快捷键" : c.shortcut.label).type(12, .medium, .sub)
                }.frame(height: 24).contentShape(Rectangle())
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("设置全局快捷键和位置")
                .accessibilityLabel("本机操作设置")
            Button { c.hide() } label: { Icon("close", 15).frame(width: 22, height: 24).contentShape(Rectangle()) }
                .buttonStyle(.plain).help("收起悬浮条，不会停止任务").accessibilityLabel("收起悬浮条").qa("cup-hide")
        }
    }

    private func request(_ form: PracticeForm) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                TextField("", text: $c.request)
                    .textFieldStyle(.plain).type(15).focused($editing)
                    .overlay(alignment: .leading) {
                        if c.request.isEmpty {
                            Text("输入指令，例如「检查材料」").type(15, .regular, .dim)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }.accessibilityLabel("本机指令")
                    .onSubmit { c.propose() }.qa("cup-input")
                    .frame(minHeight: 27)
                if !c.request.isEmpty {
                    Button { c.clear(); editing = true } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 14))
                            .foregroundStyle(Color.dim).frame(width: 24, height: 24)
                    }.buttonStyle(.plain).help("清空指令").accessibilityLabel("清空指令").qa("cup-reset-input")
                }
            }
            if !c.note.isEmpty {
                Text(c.note).type(12, .medium, .caution).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 7) {
                Menu {
                    ForEach(c.samples) { sample in
                        Button { c.select(sample) } label: {
                            if form == sample { Label(sample.target, systemImage: "checkmark") }
                            else { Text(sample.target) }
                        }
                    }
                } label: {
                    Text(form.target).lineLimit(1)
                }.menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true)
                    .help("选择一份虚构申请")
                Spacer(minLength: 0)
                Button(c.request.trim.isEmpty ? (c.ready ? "核对预填范围" : "核对清单") : "发送") { c.propose() }
                    .buttonStyle(Tap(.primary, small: true)).qa("cup-prepare")
            }
            Text("仅操作虚构申请与隔离表单，不读取当前屏幕或账号资料。")
                .type(12, .regular, .dim).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func checklist(_ form: PracticeForm) -> some View {
        Text(form.target).type(13, .medium)
        ForEach(Array(form.items.enumerated()), id: \.offset) { i, item in
            Toggle(item, isOn: Binding(get: { c.checked.contains(i) }, set: { _ in c.check(i) }))
                .toggleStyle(.checkbox).qa("cup-item-\(i)")
        }
        HStack {
            Text("演示清单 · \(c.checked.count)/\(form.items.count)").type(12, .regular, .sub)
            Spacer()
            Button("返回") { c.clear() }.buttonStyle(Tap(.ghost, small: true))
            Button("核对预填范围") { c.request = ""; c.prepare() }.disabled(!c.ready).buttonStyle(Tap(.primary, small: true))
                .qa("cup-review")
        }
    }

    @ViewBuilder private func authorize(_ run: PracticeRun) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Rule()
            if !c.request.trim.isEmpty {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                    GridRow(alignment: .firstTextBaseline) {
                        Text("你的指令").type(12, .regular, .dim).fixedSize()
                        Text(c.request.trim).type(13, .regular, .ink).textSelection(.enabled)
                    }
                    GridRow(alignment: .firstTextBaseline) {
                        Text("本机建议").type(12, .regular, .dim).fixedSize()
                        Text("用示例的 12 个字段预填两页模拟网申。").type(13, .medium, .ink)
                    }
                }
                Rule()
            } else {
                Label("只用内置示例的 12 个字段，填写两页模拟网申。", systemImage: "doc.on.doc")
            }
            Label("核对后停在预览，不上传、不提交、不更新申请。", systemImage: "hand.raised")
            Label("不会读取你的桌面、文件或麦克风。", systemImage: "lock")
        }.type(13, .regular, .sub).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 8) {
            if let date = run.deadline {
                Text("确认剩余").type(12, .regular, .dim)
                Text(timerInterval: min(Date(), date)...date, countsDown: true)
                    .monospacedDigit().frame(width: 51, alignment: .leading)
            }
            Spacer()
            Button("取消") { c.stop() }.buttonStyle(Tap(.secondary, small: true)).qa("cup-cancel")
            Button("确认并预填") { c.approve() }.buttonStyle(Tap(.primary, small: true))
                .disabled(!run.canConfirm).qa("cup-approve")
        }
    }

    @ViewBuilder private var running: some View {
        HStack(spacing: 9) {
            Text(c.interpreting ? "仅在本机运行" : "MiniSkydive · 不提交").type(12, .regular, .sub)
            Spacer()
            if let run = c.preview, run.canHold {
                Button(run.hold == .paused ? "继续任务" : "暂停") { run.toggleHold() }
                    .buttonStyle(Tap(.secondary, small: true))
                    .disabled(run.hold == .requested || run.hold == .resuming).qa("cup-hold")
            }
            Button("停止") { c.stop() }.buttonStyle(Tap(.destructive, small: true))
                .disabled(c.preview?.phase == .stopping).qa("cup-stop")
        }
        if c.preview?.hold == .paused {
            Text("点「继续任务」才会恢复。最多暂停 60 秒，超时后自动结束。").type(12, .regular, .dim)
        }
    }

    @ViewBuilder private func endState(_ run: PracticeRun) -> some View {
        if !run.problem.isEmpty { Text(run.problem).type(13, .regular, .caution).fixedSize(horizontal: false, vertical: true) }
        if run.attempted {
            Text("已停止后续操作。已填写的部分尚未核验，不会自动重试。").type(13, .regular, .sub)
            let known = run.tokens + c.proposalTokens
            Text(known > 0 ? "已记录 \(known) token · 总用量未确认" : "模型总用量未确认").type(12, .regular, .dim)
        }
        HStack {
            Spacer()
            Button("返回") { c.clear() }.buttonStyle(Tap(.secondary, small: true)).disabled(run.running).qa("cup-back")
        }
    }

    @ViewBuilder private func receiptView(_ receipt: PreviewReceipt) -> some View {
        Text("核对 \(receipt.checked)/12 项　·　提交尝试 \(receipt.submitAttempts) 次　·　申请未修改").type(13, .medium)
        let usage = c.incompleteUsage ? "已记录" : "共"
        Text("MiniSkydive · \(usage) \(receipt.calls + c.proposalCalls) 次本机推理 · \(receipt.tokens + c.proposalTokens) token")
            .type(12, .regular, .sub)
        if c.incompleteUsage {
            Text("曾中断指令识别，用量可能不完整。").type(12, .regular, .dim)
        }
        if c.enlarged {
            Picker("画面", selection: $c.showBefore) {
                Text("选择学校").tag(true)
                Text("填写后").tag(false)
            }.pickerStyle(.segmented).labelsHidden()
            Image(nsImage: c.showBefore ? receipt.before : receipt.after)
                .resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 403).box(8)
            Text("任务 \(receipt.ticket)").type(11, .regular, .dim).textSelection(.enabled)
        }
        HStack {
            Button(c.enlarged ? "收起截图" : "查看核验截图") { c.enlarged.toggle() }
                .buttonStyle(Tap(.secondary, small: true)).qa("cup-evidence")
            Spacer()
            Text("执行 \(Double(receipt.milliseconds) / 1000, specifier: "%.1f") 秒").type(12, .regular, .dim)
            Button("完成") { c.clear() }.buttonStyle(Tap(.primary, small: true)).qa("cup-back")
        }
    }
}
