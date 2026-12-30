import SwiftUI

struct ProfilePage: View {
    let model: WorkspaceModel
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:23) {
                HStack {
                    Heading(title:"个人档案",hint:model.isDemo ? "内置虚构档案 · 仅供本机体验" : model.account?.email ?? "")
                    if !model.isDemo {
                        Button("编辑档案") { model.panel = .profile }.buttonStyle(NativeButton()).disabled(model.locked)
                    }
                }
                VStack(alignment:.leading,spacing:16) {
                    Subtitle(title:"教育背景")
                    entry("毕业院校",model.profile.schoolName)
                    entry("当前学历",model.profile.educationLevel)
                    entry("本科专业",model.profile.major)
                    entry("平均成绩",model.profile.gpa)
                    entry("语言成绩",model.profile.englishScore)
                }.padding(21).outlined()
                VStack(alignment:.leading,spacing:16) {
                    Subtitle(title:"申请计划")
                    entry("目标学位",model.profile.targetDegree)
                    entry("研究方向",model.profile.targetField)
                    entry("入学时间",model.profile.intake)
                }.padding(21).outlined()
                if model.isDemo {
                    Text("体验档案只读。登录后可查看和编辑自己的在线资料，体验记录不会自动上传。")
                        .foregroundStyle(Color.softInk)
                    Button("登录 LeapAshore") { model.panel = .login }.buttonStyle(NativeButton(kind:.primary)).disabled(model.locked)
                } else {
                    Text("登录会话仅在本次应用运行期间有效。").foregroundStyle(Color.softInk)
                    Button("退出账号") { Task { await model.logout() } }.buttonStyle(NativeButton()).disabled(model.locked)
                }
            }.padding(.horizontal,34).padding(.vertical,24)
        }
    }
    private func entry(_ label: String, _ text: String?) -> some View {
        HStack(alignment:.top) {
            Text(label).foregroundStyle(Color.softInk).frame(width:110,alignment:.leading)
            Text(text?.nonempty ?? "未填写").textSelection(.enabled)
            Spacer()
        }
    }
}

struct ProfileEditor: View {
    let model: WorkspaceModel
    @State private var draft: Profile
    @State private var score: String
    @State private var scale: String
    @State private var error: String?
    init(model: WorkspaceModel) {
        self.model = model
        _draft = State(initialValue:model.profile)
        _score = State(initialValue:model.profile.gpaScore.map { String($0) } ?? "")
        _scale = State(initialValue:model.profile.gpaScale.map { String($0) } ?? "")
    }
    private func field(_ name:String, _ key:WritableKeyPath<Profile,String?>) -> some View {
        GridRow {
            Text(name)
            TextField(name,text:Binding(get:{draft[keyPath:key] ?? ""},set:{draft[keyPath:key] = $0}))
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            Subtitle(title:"编辑在线档案")
            Grid(alignment:.leading,horizontalSpacing:20,verticalSpacing:12) {
                field("毕业院校",\.schoolName)
                field("当前学历",\.educationLevel)
                field("本科专业",\.major)
                GridRow {
                    Text("平均成绩")
                    HStack {
                        TextField("分数",text:$score)
                        Text("/")
                        TextField("满分",text:$scale)
                    }
                }
                field("语言成绩",\.englishScore)
                field("目标学位",\.targetDegree)
                field("研究方向",\.targetField)
                field("入学时间",\.intake)
            }.textFieldStyle(.roundedBorder)
            if let error { Text(error).foregroundStyle(Color.danger) }
            HStack {
                Spacer()
                Button("取消") { model.panel = nil }.buttonStyle(NativeButton()).keyboardShortcut(.cancelAction)
                Button("更新在线档案") {
                    if score.trimmed.isEmpty && scale.trimmed.isEmpty {
                        draft.gpaScore = nil
                        draft.gpaScale = nil
                    } else if let n = Double(score), let full = Double(scale), n >= 0, full > 0, n <= full, full.isFinite {
                        draft.gpaScore = n
                        draft.gpaScale = full
                    } else { error = "请检查成绩，分数必须在 0 和满分之间。"; return }
                    Task {
                        do { try await model.saveProfile(draft); model.panel = nil }
                        catch { self.error = error.localizedDescription }
                    }
                }.buttonStyle(NativeButton(kind:.primary))
            }
        }.disabled(model.saving).interactiveDismissDisabled(model.saving).sheetBody()
    }
}

struct LoginPanel: View {
    let model: WorkspaceModel
    @State private var email = ""
    @State private var code = ""
    @State private var sending = false
    @State private var sent = false
    @State private var error: String?
    @State private var retry = 0
    var body: some View {
        VStack(alignment:.leading,spacing:17) {
            HStack(spacing:9) { Logo(); Text("登录鱼跃彼岸").font(.system(size:18,weight:.semibold)) }
            Text("登录后直接使用 LeapAshore 账号里的申请和档案。本机体验数据保持独立，账号空间不提供电脑操控。")
                .foregroundStyle(Color.softInk).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            TextField("邮箱地址",text:$email).textFieldStyle(.roundedBorder)
                .onChange(of:email) { _,_ in sent = false; code = ""; error = nil }
            HStack {
                SecureField("6 位验证码",text:$code).textFieldStyle(.roundedBorder)
                Button(retry > 0 ? "\(retry) 秒后重发" : "发送验证码") {
                    sending = true
                    error = nil
                    let target = email.trimmed.lowercased()
                    Task {
                        do {
                            retry = try await model.api.requestCode(email: target)
                            sent = true
                        } catch { self.error = error.localizedDescription }
                        sending = false
                    }
                }.buttonStyle(NativeButton(compact:true)).disabled(!email.contains("@") || retry > 0)
            }
            if let error { Text(error).foregroundStyle(Color.danger) }
            else if sent { Text("请查看邮箱中的验证码。").foregroundStyle(Color.positive) }
            Text("仅在本次启动期间保持登录。首次验证将按平台流程创建账号。")
                .font(.system(size:12)).foregroundStyle(Color.softInk).fixedSize(horizontal:false,vertical:true)
            HStack {
                Button("取消") { model.panel = nil }.buttonStyle(NativeButton()).keyboardShortcut(.cancelAction)
                Spacer()
                if sending || model.saving { ProgressView().controlSize(.small) }
                Button("验证并登录") {
                    Task {
                        do { try await model.login(email:email.trimmed.lowercased(),code:code.trimmed); model.panel = nil }
                        catch { self.error = error.localizedDescription }
                    }
                }.buttonStyle(NativeButton(kind:.primary)).disabled(email.nonempty == nil || code.trimmed.count != 6)
            }
        }.disabled(sending || model.saving).interactiveDismissDisabled(sending || model.saving)
            .task(id:retry) {
                guard retry > 0 else { return }
                try? await Task.sleep(for:.seconds(1))
                if !Task.isCancelled { retry -= 1 }
            }.sheetBody(width:432)
    }
}
