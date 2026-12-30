import SwiftUI

struct AdvisorPage: View {
    @Bindable var model: WorkspaceModel
    @State private var input = ""
    private var chat: Conversation { model.chat }
    private var limit: Int { model.isDemo ? 256 : 2000 }
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Subtitle(title:"申请顾问")
                if model.isDemo {
                    Picker("当前申请",selection:$model.selectedID) {
                        ForEach(model.records.filter {model.isSample($0)}) { item in
                            Text(item.school).tag(item.id)
                        }
                    }.labelsHidden().frame(maxWidth:185).disabled(model.locked)
                }
                Spacer()
                Button("新对话") { chat.reset(); input = "" }.buttonStyle(NativeButton(compact:true))
                    .disabled(model.locked || chat.pending != nil).controlID("new-chat")
            }.padding(.vertical,17)
            Rule()
            ScrollViewReader { position in
                ScrollView {
                    if chat.messages.isEmpty {
                        welcome.padding(.top,55)
                    } else {
                        VStack(alignment:.leading,spacing:20) {
                            ForEach(chat.messages) { message in
                                bubble(message)
                            }
                            if let pending = chat.pending, let _ = pending.id {
                                HStack {
                                    Button("拒绝") { chat.send("",model:model,answer:false) }.buttonStyle(NativeButton())
                                    Button("确认在线修改") { chat.send("",model:model,answer:true) }.buttonStyle(NativeButton(kind:.primary))
                                }.disabled(model.locked)
                            }
                            Color.clear.frame(height:1).id("end")
                        }.padding(.top,20).padding(.horizontal,8)
                    }
                }
                .onChange(of:chat.messages.last?.text) { _,_ in position.scrollTo("end",anchor:.bottom) }
            }
            VStack(spacing:10) {
                TextField(model.isDemo ? "核对材料，或准备一份模拟预览…" : "问问留学申请顾问…",text:$input,axis:.vertical)
                    .lineLimit(2...5).font(.system(size:14)).textFieldStyle(.plain)
                    .disabled(chat.pending != nil).onSubmit { submit() }
                HStack {
                    Image(systemName:model.isDemo ? "desktopcomputer" : "cloud")
                    Text(model.isDemo ? "本机千问 · 仅核对和模拟预览" : "在线顾问 · 消息会发送至 LeapAshore")
                    Spacer()
                    if input.count > limit { Text("最多 \(limit) 字").foregroundStyle(Color.danger) }
                    if chat.busy {
                        Button("停止") { chat.stop(model) }.buttonStyle(NativeButton(kind:.stop,compact:true))
                    } else {
                        Button(action:submit) {
                            Image(systemName:"arrow.up").font(.system(size:15,weight:.semibold))
                                .foregroundStyle(Color.paper).frame(width:30,height:30)
                                .background(Color.ink.opacity(eligible ? 1 : 0.28),in:Circle()).contentShape(Circle())
                        }.buttonStyle(.plain).disabled(!eligible).accessibilityLabel("发送").controlID("send-message").keyboardShortcut(.return,modifiers:.command)
                    }
                }.font(.system(size:12)).foregroundStyle(Color.softInk)
            }.padding(15).outlined(16).padding(.vertical,18)
        }.padding(.horizontal,34).frame(maxWidth:870).frame(maxWidth:.infinity)
            .onAppear {
                if model.isDemo && !(model.selected.map { model.isSample($0) } ?? false), let sample = model.sample {
                    model.selectedID = sample.id
                }
            }
    }

    var eligible: Bool { input.nonempty != nil && input.count <= limit && !model.locked && chat.pending == nil }
    func submit() {
        guard eligible else { return }
        chat.send(input,model:model)
        input = ""
    }
    private var welcome: some View {
        VStack(spacing:15) {
            Logo(size:46)
            Text(model.isDemo ? "今天想准备哪份申请？" : "今天想聊什么？").font(.system(size:23,weight:.semibold))
            Text(model.isDemo ? "使用上方的虚构申请体验本机委托。登录后可使用在线顾问。" :
                 "可以咨询项目要求、规划申请或检查材料。发送后顾问可按对话更新档案。")
                .font(.system(size:13)).foregroundStyle(Color.softInk).multilineTextAlignment(.center)
            if model.isDemo {
                VStack(spacing:8) {
                    suggestion("请核实材料，表格暂时不要碰。",icon:"checklist")
                    suggestion("把我选好的留学申请填到预览页，先别提交。",icon:"cursorarrow.motionlines")
                }.frame(maxWidth:445).padding(.top,12)
            }
        }.padding(.horizontal,22).frame(maxWidth:.infinity)
    }

    private func suggestion(_ text: String, icon:String) -> some View {
        Button { input = text } label: {
            HStack(spacing:12) {
                Image(systemName:icon).foregroundStyle(Color.softInk).frame(width:19)
                Text(text).multilineTextAlignment(.leading)
                Spacer()
                Image(systemName:"arrow.up.left").foregroundStyle(Color.muted)
            }.padding(14)
        }.buttonStyle(RowButton()).outlined(10).controlID("suggestion-" + icon)
    }
    private func bubble(_ message: Message) -> some View {
        HStack(alignment:.top,spacing:10) {
            if message.user { Spacer(minLength:50) } else { Logo(size:23).padding(.top,2) }
            VStack(alignment:.leading,spacing:10) {
                if message.text.isEmpty && chat.busy { ProgressView().controlSize(.small) }
                else {
                    Text(message.text).font(.system(size:14)).textSelection(.enabled).lineSpacing(4)
                        .fixedSize(horizontal:false,vertical:true)
                }
                ForEach(message.citations) { citation in
                    if let url = citation.url.webURL {
                        Link("[\(citation.n)] \(citation.title) · \(citation.status)",destination:url)
                    }
                }
                if let id = message.previewID, let record = model.selectedOrStored(id) {
                    Button("核对\(record.school)的委托") { model.delegate(record) }
                        .buttonStyle(NativeButton(kind:.primary)).disabled(!model.canPreview(record))
                        .controlID("chat-delegate")
                }
            }.padding(message.user ? 12 : 3)
                .background(message.user ? Color.inset : Color.clear,in:RoundedRectangle(cornerRadius:14))
            if !message.user { Spacer(minLength:36) }
        }
    }
}
