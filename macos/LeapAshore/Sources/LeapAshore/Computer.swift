import SwiftUI

struct ComputerPage: View {
    let model: WorkspaceModel
    var run: PreviewController { model.preview }
    private var candidate: ApplicationRecord? {
        if let item = model.selected, model.isSample(item) { return item }
        return model.sample
    }

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:23) {
                HStack {
                    Heading(title:"电脑操控",hint:"Computer Use Pro  ·  由这台 Mac 执行")
                    Tag(title:"隔离浏览器",color:.positive,symbol:"lock.shield")
                }
                if !model.isDemo {
                    Blank(icon:"lock.shield",title:"账号数据已隔离",detail:"当前版本只允许使用体验空间的虚构申请演练网申。\n请退出账号后再体验。")
                        .frame(height:265).outlined()
                } else if run.phase == .idle {
                    choose
                } else if let selected = run.selected {
                    summary(selected)
                    if run.phase == .awaiting { permission }
                    else if run.phase == .verified, let receipt = run.receipt { evidence(receipt) }
                    else if run.phase.busy { stages }
                    else { stopped }
                }
            }.padding(.horizontal,36).padding(.top,24).padding(.bottom,35)
                .frame(maxWidth:1080,alignment:.leading).frame(maxWidth:.infinity)
        }
    }

    private var choose: some View {
        VStack(alignment:.leading,spacing:18) {
            VStack(alignment:.leading,spacing:12) {
                HStack(spacing:10) {
                    Image(systemName:"doc.text.magnifyingglass").font(.system(size:18))
                    Subtitle(title:"预演网申")
                }
                Text("选择一份虚构申请。确认后，本机助手会选择院校、填写两页表单，并核对预览结果。")
                    .foregroundStyle(Color.softInk).fixedSize(horizontal:false,vertical:true)
                Rule().padding(.vertical,3)
                ForEach(model.records.filter { model.isSample($0) }) { item in
                    HStack(spacing:12) {
                        RouteIcon(color:model.color(for:item),size:37)
                        VStack(alignment:.leading,spacing:5) {
                            Text(item.school).font(.system(size:14,weight:.medium))
                            Text(item.name + " · " + (item.round ?? "轮次待定"))
                                .font(.system(size:12)).foregroundStyle(Color.softInk)
                        }
                        Spacer()
                        Text("\(item.done)/\(item.total) 项就绪")
                            .font(.system(size:12)).foregroundStyle(item.ready ? Color.positive : .softInk)
                        if item.ready && item.status.active {
                            Button("核对并开始") { model.delegate(item) }
                                .buttonStyle(NativeButton(kind:.primary,compact:true))
                                .disabled(!model.canPreview(item))
                        } else {
                            Button("查看申请") { model.open(item) }.buttonStyle(NativeButton(compact:true))
                        }
                    }.padding(.vertical,5)
                }
                if candidate == nil {
                    Text("只支持未改动的内置样例。可从左下角菜单恢复体验数据。").foregroundStyle(Color.caution)
                }
            }.padding(22).outlined()
            boundaries
        }
    }

    private func summary(_ selected: ApplicationRecord) -> some View {
        VStack(alignment:.leading,spacing:15) {
            HStack(spacing:13) {
                RouteIcon(color:model.color(for:selected),size:43)
                VStack(alignment:.leading,spacing:4) {
                    Text(selected.school).font(.system(size:17,weight:.semibold))
                    Text("\(selected.name) · \(selected.round ?? "")").foregroundStyle(Color.softInk)
                }
                Spacer()
                Tag(title:"虚构申请",symbol:"doc.text")
            }
            Rule()
            HStack(spacing:9) {
                if run.phase == .verified {
                    Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.positive)
                } else if run.phase.busy && run.phase != .awaiting {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName:run.phase == .awaiting ? "hand.raised" : "info.circle")
                }
                Text(run.phase.title).fontWeight(.medium)
                Spacer()
                if run.phase.busy && ![.awaiting,.stopping].contains(run.phase) {
                    Button("停止任务") { run.cancel() }
                        .buttonStyle(NativeButton(kind:.stop,compact:true)).keyboardShortcut(.cancelAction)
                        .controlID("stop-preview")
                }
                if !run.running && run.phase == .verified {
                    Button("返回列表") { run.clear() }.buttonStyle(NativeButton(compact:true))
                }
            }
        }.padding(20).outlined()
    }

    private var permission: some View {
        VStack(alignment:.leading,spacing:16) {
            Subtitle(title:"本次允许做什么")
            permissionRow("doc.on.doc","读取示例档案与申请资料","仅使用这份申请的 12 个字段，不读取其他记录或你的文件。")
            permissionRow("rectangle.on.rectangle","填写本机模拟网申","新建一个隔离浏览器，由本机千问模型在两个候选中选择目标。")
            permissionRow("hand.raised","核对后停在预览","不上传材料、不提交、不修改申请状态。随时可以停止。")
            Rule()
            HStack {
                if let deadline = run.deadline {
                    Text("确认剩余").foregroundStyle(Color.softInk)
                    Text(deadline,style:.timer).monospacedDigit().foregroundStyle(Color.softInk)
                        .frame(width:65,alignment:.leading)
                }
                Spacer()
                Button("取消") { run.cancel() }.buttonStyle(NativeButton())
                    .keyboardShortcut(.cancelAction).controlID("cancel-preview")
                Button("确认并填写") { model.approve() }
                    .buttonStyle(NativeButton(kind:.primary)).disabled(!run.canConfirm)
                    .controlID("approve-preview")
            }
        }.padding(22).outlined()
    }
    private func permissionRow(_ symbol: String, _ title: String, _ description: String) -> some View {
        HStack(alignment:.top,spacing:12) {
            Image(systemName:symbol).font(.system(size:16)).frame(width:23,height:21).foregroundStyle(Color.softInk)
            VStack(alignment:.leading,spacing:5) {
                Text(title).fontWeight(.medium)
                Text(description).font(.system(size:12.5)).foregroundStyle(Color.softInk).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    private var stages: some View {
        VStack(alignment:.leading,spacing:15) {
            Subtitle(title:"运行进度")
            ForEach([PreviewPhase.checking,.loading,.choosing,.filling,.reviewing], id:\.self) { phase in
                let done = run.history.contains(phase) && run.phase != phase
                HStack(spacing:10) {
                    Image(systemName:done ? "checkmark.circle.fill" : run.phase == phase ? "circle.inset.filled" : "circle")
                        .foregroundStyle(done ? Color.positive : run.phase == phase ? Color.ink : Color.muted.opacity(0.55))
                    Text(stageName(phase)).foregroundStyle(run.phase == phase ? Color.ink : .softInk)
                }
            }
            Rule()
            Text("画面仅来自本次模拟网页。你的鼠标和当前桌面不会被接管。")
                .font(.system(size:12)).foregroundStyle(Color.softInk)
        }.padding(22).outlined()
    }
    private func stageName(_ phase: PreviewPhase) -> String {
        switch phase {
        case .checking: return "复查确认单和申请版本"
        case .loading: return "启动 MiniSkydive 和本机模型"
        case .choosing: return "识别并选择获准院校"
        case .filling: return "填写申请意向、学业与经历"
        default: return "核对表单与页面，回传结果"
        }
    }
    private var stopped: some View {
        VStack(alignment:.leading,spacing:13) {
            Text(run.problem.nonempty ?? (run.phase == .declined ? "没有启动填写。" : "未取得完成回执。系统不会自动重试。"))
                .foregroundStyle(Color.softInk)
            Button("返回列表") { run.clear() }.buttonStyle(NativeButton()).disabled(run.running)
        }
    }
    private var boundaries: some View {
        VStack(alignment:.leading,spacing:9) {
            Label("仅在这台 Mac 上运行",systemImage:"desktopcomputer").fontWeight(.medium)
            Text("使用本机模型与虚构资料，不会连接院校，也不会读取桌面、键鼠或麦克风。运行时需要 Docker 提供临时数据库，结束后自动清理。")
                .font(.system(size:12.5)).lineSpacing(3).foregroundStyle(Color.softInk)
        }.padding(.horizontal,6)
    }
    private func evidence(_ receipt: PreviewReceipt) -> some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:22) {
                metric("核对字段","\(receipt.checked) / 12")
                metric("提交尝试","\(receipt.submitAttempts) 次")
                metric("执行模型调用","\(receipt.calls) 次")
                metric("执行器耗时",String(format:"%.2f 秒",Double(receipt.milliseconds)/1000))
            }.padding(.horizontal,3)
            HStack {
                Subtitle(title:"页面记录")
                Spacer()
                Text("点击图片放大").font(.system(size:12)).foregroundStyle(Color.softInk)
            }
            HStack(alignment:.top,spacing:16) {
                frame(receipt.before, "选择申请", index:0)
                frame(receipt.after, "核对申请", index:1)
            }
            Text("模型选择院校并复核页面，CUP 逐项填写和回读。结果已由 LeapAshore 原任务确认。")
                .font(.system(size:12.5)).foregroundStyle(Color.softInk).fixedSize(horizontal:false,vertical:true)
            DisclosureGroup("技术详情") {
                VStack(alignment:.leading,spacing:6) {
                    Text("任务编号  " + receipt.ticket)
                    Text("执行环境  MiniSkydive · SkyDiveRuntime")
                    Text("本机模型  \(receipt.model) · \(receipt.tokens) token")
                    Text("耗时为执行器内部计时。用量只包含本次两步图文推理。")
                }.font(.system(size:12)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(.top,7)
            }.foregroundStyle(Color.softInk)
        }
    }
    private func frame(_ image: NSImage, _ title: String, index: Int) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Button { model.panel = .image(index) } label: {
                Image(nsImage:image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius:10)).outlined(10)
            }.buttonStyle(.plain).accessibilityLabel("放大" + title)
            Text(title).font(.system(size:12)).foregroundStyle(Color.softInk)
        }.frame(maxWidth:.infinity)
    }
    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(label).font(.system(size:12)).foregroundStyle(Color.softInk)
            Text(value).font(.system(size:19,weight:.semibold)).monospacedDigit()
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
