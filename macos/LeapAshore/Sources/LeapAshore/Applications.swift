import SwiftUI

struct ApplicationPage: View {
    let model: WorkspaceModel
    @State private var query = ""
    private var filtered: [ApplicationRecord] {
        model.records.filter { query.trimmed.isEmpty || $0.query.localizedCaseInsensitiveContains(query.trimmed) }
    }
    var body: some View {
        VStack(spacing:22) {
            HStack {
                Heading(title:"我的申请",hint:"共 \(model.records.count) 份申请")
                Button { model.panel = .newRecord } label: { Label("添加申请",systemImage:"plus") }
                    .buttonStyle(NativeButton(kind:.primary)).disabled(model.locked)
            }
            HStack(spacing:0) {
                VStack(spacing:12) {
                    SearchBox(text:$query,placeholder:"学校或项目").padding(.horizontal,6)
                    ScrollView {
                        LazyVStack(spacing:5) {
                            ForEach(filtered) { item in
                                Button { model.selectedID = item.id } label: {
                                    HStack(alignment:.top,spacing:9) {
                                        Circle().fill(model.color(for:item)).frame(width:8,height:8).padding(.top,6)
                                        VStack(alignment:.leading,spacing:4) {
                                            Text(item.school).font(.system(size:13.5,weight:.medium)).lineLimit(1)
                                            Text(item.name).font(.system(size:12)).lineLimit(2).foregroundStyle(Color.softInk)
                                        }
                                    }.padding(12)
                                }.buttonStyle(RowButton(selected:item.id == model.selectedID))
                            }
                            if filtered.isEmpty { Text("没有匹配的申请").foregroundStyle(Color.softInk).padding(.top,15) }
                        }
                    }
                }.frame(width:205).padding(.trailing,16)
                Rectangle().fill(Color.line).frame(width:1)
                ScrollView {
                    if let record = model.selected, filtered.contains(where: { $0.id == record.id }) {
                        detail(record).id(record.id)
                    } else {
                        Blank(icon:"folder",title:"选择一份申请",detail:"可以从现有项目中选择，或添加一份新申请。")
                    }
                }.padding(.leading,23).frame(maxWidth:.infinity,maxHeight:.infinity)
            }.frame(maxHeight:.infinity)
        }.padding(.horizontal,32).padding(.vertical,24)
    }
    private func detail(_ record: ApplicationRecord) -> some View {
        VStack(alignment:.leading,spacing:19) {
            HStack(alignment:.top,spacing:12) {
                RouteIcon(color:model.color(for:record),size:44)
                VStack(alignment:.leading,spacing:5) {
                    Text(record.school).font(.system(size:18,weight:.semibold)).fixedSize(horizontal:false,vertical:true)
                    Text(record.name).foregroundStyle(Color.softInk).fixedSize(horizontal:false,vertical:true)
                }
                Spacer()
                Button("编辑") { model.panel = .edit(record) }.buttonStyle(NativeButton(compact:true)).disabled(model.locked)
            }
            HStack(spacing:10) {
                Tag(title:record.status.label,color:model.color(for:record))
                if let round = record.round?.nonempty { Text(round).lineLimit(1) }
                Spacer()
                Text((record.deadline ?? "日期待定") + (record.deadline == nil ? "" : " 截止")).foregroundStyle(Color.softInk)
            }.font(.system(size:12))
            if let url = record.sourceUrl?.webURL {
                Link(destination:url) { Label("查看资料来源",systemImage:"arrow.up.right.square") }
            }
            Rule()
            MaterialRows(model:model,item:record)
            if !record.materialNotes.isEmpty {
                VStack(alignment:.leading,spacing:8) {
                    Text("备注").fontWeight(.medium)
                    Text(record.materialNotes).foregroundStyle(Color.softInk).textSelection(.enabled)
                }
            }
            if model.isSample(record) && record.status.active {
                HStack(spacing:10) {
                    Image(systemName:"cursorarrow.motionlines").font(.system(size:18))
                    Text(record.ready ? "已完成材料自查，可预演填写。" : "先完成上面的材料自查。")
                        .font(.system(size:12.5)).foregroundStyle(Color.softInk).fixedSize(horizontal:false,vertical:true)
                    Spacer()
                    Button("预演网申") { model.delegate(record) }
                        .buttonStyle(NativeButton(kind:.primary,compact:true)).disabled(!model.canPreview(record))
                }.padding(15).background(Color.inset,in:RoundedRectangle(cornerRadius:12))
            }
            Text("勾选只代表你已备好该项材料。申请要求与日期请以学校官方信息为准。")
                .foregroundStyle(Color.muted).font(.system(size:11.5)).fixedSize(horizontal:false,vertical:true)
        }.padding(.trailing,5).padding(.bottom,24)
    }
}

struct MaterialRows: View {
    let model: WorkspaceModel
    let item: ApplicationRecord
    var body: some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Text("材料自查").font(.system(size:14,weight:.semibold))
                Spacer()
                Text("\(item.done) / \(item.total)").monospacedDigit().foregroundStyle(item.ready ? Color.positive : .softInk)
            }
            if item.total > 0 {
                ProgressView(value:Double(item.done),total:Double(item.total)).tint(model.color(for:item))
            } else {
                Button("编辑申请，添加自查项目") { model.panel = .edit(item) }
                    .buttonStyle(NativeButton(compact:true)).disabled(model.locked)
            }
            ForEach(item.materials) { row in
                VStack(alignment:.leading,spacing:6) {
                    Toggle(row.label, isOn:Binding(get:{ row.ready && !row.changed },
                        set:{ _ in model.toggle(item,key:row.key) })).disabled(model.locked)
                    if row.changed { Text("要求已变动，请重新核对。").foregroundStyle(Color.caution) }
                    if !row.quote.isEmpty {
                        Text(row.quote).lineLimit(3).font(.system(size:12)).foregroundStyle(Color.softInk)
                            .textSelection(.enabled)
                    }
                    if let url = row.sourceUrl.webURL { Link("查看来源",destination:url).font(.system(size:12)) }
                }
            }
            ForEach(item.customMaterials) { row in
                Toggle(row.label,isOn:Binding(get:{ row.done },set:{ _ in model.toggle(item,customID:row.id) }))
                    .disabled(model.locked).controlID("material-" + item.id + "-" + row.id)
            }
        }.toggleStyle(.checkbox).tint(model.color(for:item))
    }
}

struct ChecklistPage: View {
    let model: WorkspaceModel
    @State private var pendingOnly = false
    private var items: [ApplicationRecord] { model.active.filter { !pendingOnly || !$0.ready } }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                let count = model.active.reduce(0) { $0 + $1.total - $1.done }
                HStack {
                    Heading(title:"材料清单",hint:"进行中的申请还有 \(count) 项材料待准备")
                    Toggle("仅看未齐的申请",isOn:$pendingOnly).toggleStyle(.switch).controlSize(.small)
                }
                if items.isEmpty { Blank(icon:"checkmark.circle",title:"这里没有待处理的申请",detail:"可以在「我的申请」中维护清单。") }
                LazyVGrid(columns:[GridItem(.adaptive(minimum:302),spacing:18,alignment:.top)],alignment:.leading,spacing:18) {
                    ForEach(items) { item in
                        VStack(alignment:.leading,spacing:16) {
                            Button { model.open(item) } label: {
                                HStack(spacing:10) {
                                    RouteIcon(color:model.color(for:item))
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(item.school).font(.system(size:14,weight:.semibold))
                                        Text(item.name).font(.system(size:12)).foregroundStyle(Color.softInk)
                                    }.lineLimit(1)
                                    Spacer()
                                    Image(systemName:"chevron.right").font(.system(size:11)).foregroundStyle(Color.muted)
                                }
                            }.buttonStyle(.plain)
                            Rule()
                            MaterialRows(model:model,item:item)
                        }.padding(18).outlined()
                    }
                }
            }.padding(.horizontal,35).padding(.vertical,24)
        }
    }
}

struct RecordEditor: View {
    let model: WorkspaceModel
    let isNew: Bool
    let sample: Bool
    @State private var draft: ApplicationRecord
    @State private var date: Date
    @State private var hasDate: Bool
    @State private var extra = ""
    @State private var error: String?

    init(model: WorkspaceModel, existing: ApplicationRecord?) {
        self.model = model
        self.isNew = existing == nil
        self.sample = model.isDemo && model.resources.demo.applications.contains(where: { $0.id == existing?.id })
        _draft = State(initialValue: existing ?? ApplicationRecord(id:UUID().uuidString,school:"",name:"",status:.applying))
        _date = State(initialValue: Day.parse(existing?.deadline) ?? Date())
        _hasDate = State(initialValue: existing?.deadline != nil)
    }

    private func addItem() {
        guard let text = extra.nonempty else { return }
        draft.customMaterials.append(.init(id:"c-" + UUID().uuidString,label:text,done:false))
        extra = ""
    }
    private func save() {
        addItem()
        draft.name = draft.name.trimmed
        draft.school = draft.school.trimmed
        draft.round = draft.round?.nonempty
        draft.deadline = hasDate ? Day.formatter.string(from:date) : nil
        Task {
            do {
                try await model.submit(draft,isNew:isNew)
                model.panel = nil
                model.toast(model.isDemo ? "已保存到本机体验空间" : "已保存到 LeapAshore")
            } catch { self.error = error.localizedDescription }
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            Subtitle(title:isNew ? "添加申请" : "编辑申请")
            Text(model.isDemo ? "记录保存在这台 Mac 的体验空间，不同步到账号。" : "将更新当前账号的申请记录。")
                .font(.system(size:12)).foregroundStyle(Color.softInk)
            Grid(alignment:.leading,horizontalSpacing:18,verticalSpacing:12) {
                GridRow {
                    Text("学校")
                    TextField("学校名称",text:$draft.school).disabled(sample || draft.programId != nil)
                }
                GridRow {
                    Text("项目")
                    TextField("项目全称",text:$draft.name).disabled(sample || draft.programId != nil)
                }
                GridRow {
                    Text("申请轮次")
                    TextField("可选",text:Binding(get:{draft.round ?? ""},set:{ draft.round = $0 })).disabled(sample)
                }
                GridRow {
                    Text("申请状态")
                    Picker("申请状态",selection:$draft.status) {
                        ForEach(Stage.allCases) { Text($0.label).tag($0) }
                    }.labelsHidden()
                }
                GridRow {
                    Text("截止日期")
                    HStack {
                        Toggle("设置日期",isOn:$hasDate)
                        if hasDate { DatePicker("截止日期",selection:$date,displayedComponents:[.date]).labelsHidden().environment(\.timeZone,Day.calendar.timeZone) }
                    }
                }
            }.textFieldStyle(.roundedBorder)
            Rule()
            Text("自查清单").fontWeight(.medium)
            if !draft.customMaterials.isEmpty {
                ScrollView {
                    VStack(alignment:.leading,spacing:6) {
                        ForEach(draft.customMaterials) { item in
                            HStack {
                                Text(item.label)
                                Spacer()
                                if !sample {
                                    Button { draft.customMaterials.removeAll { $0.id == item.id } } label: {
                                        Image(systemName:"minus.circle")
                                    }.buttonStyle(.plain).accessibilityLabel("移除" + item.label)
                                }
                            }
                        }
                    }
                }.frame(height:min(96,CGFloat(draft.customMaterials.count)*25))
            }
            if !sample {
                HStack {
                    TextField("新增材料名称",text:$extra).textFieldStyle(.roundedBorder).onSubmit { addItem() }
                    Button("添加",action:addItem).disabled(extra.nonempty == nil)
                }
            }
            TextField("材料备注（可选）",text:$draft.materialNotes,axis:.vertical)
                .lineLimit(2...4).textFieldStyle(.roundedBorder)
            if let error { Text(error).font(.system(size:12)).foregroundStyle(Color.danger) }
            HStack {
                Spacer()
                Button("取消") { model.panel = nil }.buttonStyle(NativeButton()).keyboardShortcut(.cancelAction)
                Button("保存",action:save).buttonStyle(NativeButton(kind:.primary))
                    .disabled(draft.school.nonempty == nil || draft.name.nonempty == nil)
            }
        }.disabled(model.saving).interactiveDismissDisabled(model.saving).sheetBody(width:500)
    }
}
