import SwiftUI

struct Workbench: View {
    @Bindable var model: WorkspaceModel
    @State private var collapsed = false
    @State private var reset = false
    @State private var signout = false

    var body: some View {
        HStack(spacing:0) {
            if !collapsed {
                sidebar.frame(width:208).background(Color.rail)
                Rectangle().fill(Color.line).frame(width:1)
            }
            VStack(spacing:0) {
                bar
                Rule()
                content.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            }.background(Color.paper)
        }
        .frame(minWidth:955,minHeight:640)
        .font(.system(size:13)).foregroundStyle(Color.ink)
        .background(Color.paper).ignoresSafeArea(.container,edges:.top)
        .sheet(item:$model.panel) { sheet in panel(sheet).environment(\.locale,Locale(identifier:"zh_Hans_CN")) }
        .alert("未完成操作",isPresented:Binding(get:{model.errorMessage != nil},set:{ if !$0 { model.errorMessage = nil } })) {
            Button("知道了",role:.cancel) {}
        } message: { Text(model.errorMessage ?? "") }
        .alert("恢复体验空间？",isPresented:$reset) {
            Button("取消",role:.cancel) {}
            Button("恢复示例",role:.destructive) { model.resetDemo() }
        } message: { Text("本机添加的体验申请、勾选和备注将清除。在线账号不受影响。") }
        .alert("退出当前账号？",isPresented:$signout) {
            Button("取消",role:.cancel) {}
            Button("退出账号") { Task { await model.logout() } }
        } message: { Text("将清空当前窗口的账号数据和对话，返回本机体验空间。") }
        .onChange(of:model.preview.phase) { _,phase in
            if phase == .verified {
                model.chat.report(model.preview)
                if model.page != .computer { model.toast("网申预览已核验，前往电脑操控查看") }
            }
        }
        .overlay(alignment:.bottom) {
            if let notice = model.notice {
                Text(notice).font(.system(size:12.5,weight:.medium)).foregroundStyle(Color.paper)
                    .padding(.horizontal,17).padding(.vertical,10).background(Color.ink,in:Capsule())
                    .padding(.bottom,22).allowsHitTesting(false)
            }
        }
        .environment(\.locale,Locale(identifier:"zh_Hans_CN"))
    }

    private var sidebar: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:9) {
                Logo(size:29)
                Text("鱼跃彼岸").font(.system(size:18,weight:.semibold))
            }.padding(.leading,10).padding(.top,53).padding(.bottom,23)
            nav(.overview)
            nav(.applications)
            nav(.checklist)
            nav(.programs)
            segment("助手")
            nav(.advisor)
            nav(.computer)
            Spacer()
            if model.preview.running {
                Button { model.page = .computer } label: {
                    HStack(spacing:9) {
                        ProgressView().controlSize(.small)
                        Text(model.preview.phase.title).font(.system(size:12)).lineLimit(2)
                    }.padding(10)
                }.buttonStyle(RowButton()).padding(.bottom,6)
            }
            nav(.profile)
            Rule().padding(.vertical,11)
            HStack(spacing:8) {
                Button {
                    if model.isDemo { model.panel = .login }
                    else { model.page = .profile }
                } label: {
                    HStack(spacing:10) {
                        Image(systemName:model.isDemo ? "person" : "person.fill").font(.system(size:14))
                            .frame(width:30,height:30).background(Color.ink.opacity(0.07),in:Circle())
                        VStack(alignment:.leading,spacing:2) {
                            Text(model.isDemo ? "体验空间" : model.account?.email ?? "").fontWeight(.medium).lineLimit(1)
                            Text(model.isDemo ? "登录以同步申请" : "已登录").font(.system(size:11)).foregroundStyle(Color.softInk)
                        }
                    }.padding(5)
                }.buttonStyle(RowButton()).disabled(model.locked)
                Menu {
                    if model.isDemo {
                        Button("登录 LeapAshore") { model.panel = .login }
                        Button("恢复体验数据…") { reset = true }
                    } else {
                        Button("刷新资料") { Task { await model.refresh() } }
                        Button("退出账号…") { signout = true }
                    }
                } label: { Image(systemName:"ellipsis").font(.system(size:14)) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .disabled(model.locked).accessibilityLabel("空间选项")
            }.padding(.bottom,14).padding(.horizontal,4)
        }.padding(.horizontal,12)
    }
    private func segment(_ label:String) -> some View {
        Text(label).font(.system(size:11,weight:.medium)).foregroundStyle(Color.muted)
            .padding(.leading,12).padding(.top,24).padding(.bottom,7)
    }
    private func nav(_ page:Page) -> some View {
        Button { model.page = page } label: {
            HStack(spacing:11) {
                Image(systemName:page.icon).font(.system(size:15,weight:.regular)).frame(width:19)
                Text(page.rawValue).font(.system(size:13.5,weight:model.page == page ? .medium : .regular))
                Spacer()
                if page == .applications {
                    Text(String(model.records.count)).foregroundStyle(Color.muted).font(.system(size:12)).monospacedDigit()
                }
                if page == .computer && model.preview.phase == .verified {
                    Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.positive)
                }
            }.padding(.horizontal,12).frame(height:37)
        }.buttonStyle(RowButton(selected:model.page == page)).padding(.bottom,3)
            .controlID("nav-" + page.icon)
    }

    private var bar: some View {
        HStack(spacing:12) {
            GlyphButton(symbol:"sidebar.left",hint:"切换侧边栏") { collapsed.toggle() }
            Text("LeapAshore").font(.system(size:13,weight:.medium))
            Image(systemName:"chevron.right").font(.system(size:9)).foregroundStyle(Color.muted)
            Text(model.page.rawValue).foregroundStyle(Color.softInk)
            Spacer()
            if model.saving { ProgressView().controlSize(.small) }
            if model.preview.running && model.page != .computer {
                Button("查看本机任务") { model.page = .computer }.buttonStyle(NativeButton(compact:true))
                Button("停止",action:model.preview.cancel).buttonStyle(NativeButton(kind:.stop,compact:true))
            } else if model.isDemo {
                Tag(title:"本机体验 · 虚构资料",symbol:"desktopcomputer")
            } else {
                Tag(title:"在线账号",color:.positive,symbol:"cloud")
                GlyphButton(symbol:"arrow.clockwise",hint:"刷新资料") { Task { await model.refresh() } }.disabled(model.locked)
            }
        }.padding(.leading,collapsed ? 86 : 20).padding(.trailing,27).frame(height:53)
    }

    @ViewBuilder private var content: some View {
        switch model.page {
        case .overview: Overview(model:model)
        case .applications: ApplicationPage(model:model)
        case .checklist: ChecklistPage(model:model)
        case .programs: ProgramLibrary(model:model)
        case .advisor: AdvisorPage(model:model)
        case .computer: ComputerPage(model:model)
        case .profile: ProfilePage(model:model)
        }
    }
    @ViewBuilder private func panel(_ item:Panel) -> some View {
        switch item {
        case .login: LoginPanel(model:model)
        case .newRecord: RecordEditor(model:model,existing:nil)
        case .edit(let record): RecordEditor(model:model,existing:record)
        case .profile: ProfileEditor(model:model)
        case .program(let program): ProgramDetail(model:model,program:program)
        case .image(let index):
            if let receipt = model.preview.receipt {
                VStack(alignment:.leading,spacing:15) {
                    HStack {
                        Subtitle(title:index == 0 ? "选择申请" : "核对申请")
                        Spacer()
                        Button("关闭") { model.panel = nil }.buttonStyle(NativeButton(compact:true)).keyboardShortcut(.cancelAction)
                    }
                    Image(nsImage:index == 0 ? receipt.before : receipt.after).resizable().scaledToFit()
                        .frame(maxHeight:min(740,(NSScreen.main?.visibleFrame.height ?? 800) - 200))
                }.sheetBody(width:720)
            }
        }
    }
}
