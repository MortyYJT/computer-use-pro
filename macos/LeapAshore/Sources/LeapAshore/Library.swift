import SwiftUI

struct ProgramLibrary: View {
    let model: WorkspaceModel
    @State private var query = ""
    @State private var found = [Program]()
    @State private var limit = 60
    @State private var loading = false
    @State private var more = false
    @State private var issue: String?

    var body: some View {
        VStack(alignment:.leading,spacing:17) {
            Heading(title:"项目库",hint:model.isDemo ?
                "本机快照 · \(model.localCatalog.count.formatted()) 个项目 · 申请前请核对官方网页" : "在线检索 LeapAshore 项目库")
            SearchBox(text:$query,placeholder:"搜索中英文校名、项目或地区")
            HStack {
                if loading || model.loadingPrograms { ProgressView().controlSize(.small); Text("正在查找项目") }
                else if let error = issue ?? model.programsIssue { Text(error).foregroundStyle(Color.danger) }
                else { Text(model.isDemo ? "找到 \(found.count.formatted()) 个项目" : "已载入 \(found.count.formatted()) 个项目") }
                Spacer()
                if model.isDemo { Label("离线可用",systemImage:"internaldrive") }
            }.font(.system(size:12)).foregroundStyle(Color.softInk)
            Rule()
            if !loading && found.isEmpty {
                Blank(icon:"magnifyingglass", title:"没有匹配的项目", detail:"可以换一个校名或用英文专业名搜索。")
            } else {
                ScrollView {
                    LazyVStack(spacing:2) {
                        ForEach(found.prefix(limit)) { item in
                            Button { model.panel = .program(item) } label: {
                                HStack(spacing:14) {
                                    Image(systemName:"building.columns").font(.system(size:18))
                                        .foregroundStyle(Color.softInk).frame(width:31)
                                    VStack(alignment:.leading,spacing:5) {
                                        Text(item.name).font(.system(size:14,weight:.medium)).lineLimit(2)
                                        Text(item.university).foregroundStyle(Color.softInk).lineLimit(1)
                                        if let path = item.variant {
                                            Text(path).font(.system(size:11)).foregroundStyle(Color.muted)
                                                .lineLimit(1).truncationMode(.middle).help(path)
                                        }
                                    }
                                    Spacer()
                                    if let country = item.country { Text(country).font(.system(size:12)).foregroundStyle(Color.softInk) }
                                    Image(systemName:"chevron.right").font(.system(size:11)).foregroundStyle(Color.muted)
                                }.padding(.vertical,12).padding(.horizontal,9)
                            }.buttonStyle(RowButton())
                        }
                        if more || found.count > limit {
                            Button("显示更多") {
                                if model.isDemo { limit += 60 }
                                else { Task { await loadRemote(append:true) } }
                            }.buttonStyle(NativeButton()).disabled(loading).padding(10)
                        }
                    }
                }.id(query)
            }
        }.padding(.horizontal,34).padding(.vertical,25)
            .task(id:query) {
                limit = 60
                more = false
                issue = nil
                loading = true
                do {
                    if !query.isEmpty { try await Task.sleep(for:.milliseconds(210)) }
                    if model.isDemo {
                        await model.loadCatalog()
                        try Task.checkCancellation()
                        filterLocal()
                    } else { await loadRemote(append:false) }
                } catch {}
            }.onChange(of:model.localCatalog.count) { _,_ in
                if model.isDemo { filterLocal() }
            }
    }

    private func filterLocal() {
        let match = query.trimmed
        found = match.isEmpty ? model.localCatalog : model.localCatalog.filter { $0.searchText.localizedCaseInsensitiveContains(match) }
        loading = false
    }

    private func loadRemote(append:Bool) async {
        let text = query
        let login = model.account?.email
        guard !model.isDemo else { return }
        loading = true
        issue = nil
        do {
            let results = try await model.api.programs(matching:String(text.trimmed.prefix(100)),offset:append ? found.count : 0)
            guard !Task.isCancelled, text == query, login == model.account?.email else { return }
            if !append { found = [] }
            var ids = Set(found.map(\.id))
            let new = results.filter { ids.insert($0.id).inserted }
            found += new
            limit = found.count
            more = results.count == 60 && !new.isEmpty
        } catch {
            guard !Task.isCancelled, text == query else { return }
            if !append { found = [] }
            issue = error.localizedDescription
        }
        loading = false
    }
}

struct ProgramDetail: View {
    let model: WorkspaceModel
    let program: Program
    @State private var error: String?
    var body: some View {
        VStack(alignment:.leading,spacing:17) {
            HStack {
                Text(program.university).fontWeight(.medium).foregroundStyle(Color.softInk)
                Spacer()
                if let country = program.country { Tag(title:country) }
            }
            Text(program.name).font(.system(size:20,weight:.semibold)).fixedSize(horizontal:false,vertical:true)
            if let name = program.nameEn ?? program.original { Text(name).foregroundStyle(Color.softInk) }
            Rule()
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    if let path = program.variant {
                        Text(path).font(.system(size:12)).textSelection(.enabled).foregroundStyle(Color.softInk)
                    }
                    if let text = program.academicRequirement?.nonempty { excerpt("学术要求摘录",text) }
                    if let text = program.englishRequirement?.nonempty { excerpt("语言要求摘录",text) }
                    if let stamp = program.collected { Text("资料采集于 " + stamp).foregroundStyle(Color.muted) }
                    Text("收录内容可能发生变化，申请前请核对官方页面。").foregroundStyle(Color.caution)
                    if let url = program.source?.url.webURL { Link("查看来源网页 ↗",destination:url) }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:229)
            if let error { Text(error).foregroundStyle(Color.danger) }
            HStack {
                Button("关闭") { model.panel = nil }.buttonStyle(NativeButton()).keyboardShortcut(.cancelAction)
                Spacer()
                let existing = model.records.contains { $0.programId == program.id }
                Button(existing ? "查看申请" : model.isDemo ? "添加到本机体验空间" : "添加到我的申请") {
                    Task {
                        do { try await model.addProgram(program); model.panel = nil }
                        catch { self.error = error.localizedDescription }
                    }
                }.buttonStyle(NativeButton(kind:.primary)).disabled(model.locked)
            }
        }.interactiveDismissDisabled(model.saving).sheetBody(width:535)
    }
    private func excerpt(_ label: String,_ text: String) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(label).fontWeight(.medium)
            Text(text).textSelection(.enabled).foregroundStyle(Color.softInk).lineSpacing(2)
        }
    }
}
