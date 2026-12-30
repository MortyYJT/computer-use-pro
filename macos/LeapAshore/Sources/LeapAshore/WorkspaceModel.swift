import AppKit
import Observation

enum Panel: Identifiable {
    case login, edit(ApplicationRecord), newRecord, profile, program(Program), image(Int)
    var id: String {
        switch self {
        case .login: return "login"
        case .edit(let value): return "edit-" + value.id
        case .newRecord: return "newRecord"
        case .profile: return "profile"
        case .program(let value): return "program-" + value.id
        case .image(let index): return "image-\(index)"
        }
    }
}

@MainActor @Observable final class WorkspaceModel {
    let resources: MacResources
    let preview: PreviewController
    let disk: WorkspaceFile
    private(set) var workspace: Workspace
    private(set) var account: Account?
    var api = LeapAPI()
    var chat = Conversation()
    var page: Page = .overview
    var selectedID = ""
    var panel: Panel?
    var errorMessage: String?
    var notice: String?
    var saving = false
    var localCatalog: [Program] = []
    var loadingPrograms = false
    var programsIssue: String?
    private var timer: Task<Void, Never>?
    private var storageError = false

    init(resources: MacResources, directory: URL) {
        self.resources = resources
        self.preview = PreviewController(resources: resources)
        self.disk = WorkspaceFile(location: directory.appendingPathComponent("practice.json"))
        self.workspace = resources.demo.workspace()
        do {
            if let saved = try disk.load() {
                workspace = saved
            } else {
                try disk.save(workspace)
            }
        } catch {
            storageError = true
            errorMessage = "本机体验数据无法读取，已保留原文件。可选择重置体验空间。"
        }
        selectedID = records.first?.id ?? ""
    }

    var isDemo: Bool { account == nil }
    var records: [ApplicationRecord] { workspace.records.sorted(by: ApplicationRecord.byDate) }
    var active: [ApplicationRecord] { records.filter { $0.status.active } }
    var selected: ApplicationRecord? { records.first { $0.id == selectedID } }
    var profile: Profile { workspace.profile }
    var locked: Bool { saving || preview.running || chat.busy }
    var sample: ApplicationRecord? { active.first { isSample($0) && $0.ready } ?? active.first { isSample($0) } }

    func isSample(_ record: ApplicationRecord) -> Bool {
        isDemo && resources.demo.matches(record, profile: profile)
    }
    func canPreview(_ record: ApplicationRecord) -> Bool {
        isSample(record) && record.ready && record.status.active && !locked
    }
    func open(_ record: ApplicationRecord, at destination: Page = .applications) {
        selectedID = record.id
        page = destination
    }
    func delegate(_ record: ApplicationRecord) {
        guard canPreview(record), selectedOrStored(record.id) == record else { return }
        open(record, at: .computer)
        preview.prepare(record, profile: profile, local: isDemo)
    }
    func approve() {
        preview.approve(current: selectedOrStored(preview.selected?.id ?? ""), profile: profile, local: isDemo)
    }
    func selectedOrStored(_ id: String) -> ApplicationRecord? {
        workspace.records.first(where: { $0.id == id })
    }
    func toast(_ text: String) {
        timer?.cancel()
        notice = text
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.notice = nil }
        }
    }
    private func replace(_ value: Workspace) throws {
        if isDemo {
            guard !storageError else { throw AppIssue("请先重置无法读取的体验空间。") }
            try disk.save(value)
        }
        workspace = value
        if selected == nil { selectedID = records.first?.id ?? "" }
    }
    func resetDemo() {
        guard isDemo, !locked else { return }
        do {
            let data = resources.demo.workspace()
            try disk.save(data)
            storageError = false
            chat.reset()
            preview.clear()
            workspace = data
            selectedID = records.first?.id ?? ""
            page = .overview
            toast("已恢复虚构申请")
        } catch { errorMessage = "无法写入体验数据，请检查本机存储。 " }
    }
    func submit(_ draft: ApplicationRecord, isNew: Bool = false) async throws {
        guard !locked else { throw AppIssue("有任务正在执行，请稍后再保存。") }
        guard !draft.name.trimmed.isEmpty && !draft.school.trimmed.isEmpty else { throw AppIssue("请填写学校和项目名称。") }
        let old = selectedOrStored(draft.id)
        guard isNew ? old == nil : (old != nil && old?.version == draft.version) else {
            throw AppIssue("申请已变化，请关闭后重新打开。")
        }
        saving = true
        defer { saving = false }
        var value = draft
        if isDemo {
            value.version = UUID().uuidString
        } else {
            value = try await api.save(draft, previous: old)
        }
        try upsert(value)
        if isNew {
            selectedID = value.id
            page = .applications
        }
    }
    private func upsert(_ value: ApplicationRecord) throws {
        var next = workspace
        if let index = next.records.firstIndex(where: { $0.id == value.id }) {
            next.records[index] = value
        } else {
            next.records.append(value)
        }
        try replace(next)
        if preview.selected?.id == value.id { preview.clear() }
    }
    func toggle(_ record: ApplicationRecord, customID: String? = nil, key: String? = nil) {
        guard !locked else { return }
        var copy = record
        if let index = copy.customMaterials.firstIndex(where: { $0.id == customID }) {
            copy.customMaterials[index].done.toggle()
        } else if let index = copy.materials.firstIndex(where: { $0.key == key }) {
            copy.materials[index].ready.toggle()
        } else { return }
        Task {
            do { try await submit(copy) }
            catch { errorMessage = error.localizedDescription }
        }
    }
    func saveProfile(_ profile: Profile) async throws {
        guard !locked else { throw AppIssue("有任务正在进行，请稍后再试。") }
        saving = true
        defer { saving = false }
        var next = workspace
        if isDemo { next.profile = profile } else { next.profile = try await api.save(profile, previous: self.profile) }
        try replace(next)
        preview.clear()
        toast("档案已更新")
    }
    func addProgram(_ program: Program) async throws {
        guard !locked else { throw AppIssue("有任务正在执行，请稍后再试。") }
        if let existing = records.first(where: { $0.programId == program.id }) {
            open(existing)
            return
        }
        let item: ApplicationRecord
        saving = true
        defer { saving = false }
        if isDemo {
            item = .init(id: UUID().uuidString, programId: program.id, school: program.university,
                         name: program.name, status: .considering, sourceUrl: program.source?.url)
        } else {
            item = try await api.addProgram(program.id)
        }
        try upsert(item)
        open(item)
        toast("已加入我的申请")
    }
    func login(email: String, code: String) async throws {
        guard isDemo && !locked else { throw AppIssue("请先结束本机任务。") }
        saving = true
        defer { saving = false }
        do {
            let owner = try await api.verify(email: email, code: code)
            let value = try await api.load()
            preview.clear()
            chat.reset()
            account = owner
            workspace = value
            selectedID = records.first?.id ?? ""
            page = .overview
        } catch {
            api.discard()
            api = LeapAPI()
            throw error
        }
    }
    func logout() async {
        guard !isDemo && !locked else { return }
        saving = true
        defer { saving = false }
        do { try await api.logout() }
        catch { errorMessage = "本机已退出，服务端未确认会话注销。" }
        api.discard()
        api = LeapAPI()
        account = nil
        chat.reset()
        preview.clear()
        workspace = (try? disk.load()) ?? resources.demo.workspace()
        selectedID = records.first?.id ?? ""
        page = .overview
    }
    func refresh() async {
        guard !isDemo && !saving else { return }
        saving = true
        defer { saving = false }
        do { try await replace(api.load()) }
        catch { errorMessage = error.localizedDescription }
    }
    func loadCatalog() async {
        guard localCatalog.isEmpty, !loadingPrograms else { return }
        loadingPrograms = true
        programsIssue = nil
        let file = resources.catalogURL
        defer { loadingPrograms = false }
        do {
            localCatalog = try await Task.detached(priority: .userInitiated) {
                try JSONDecoder().decode([Program].self, from: Data(contentsOf: file))
            }.value
        } catch { programsIssue = "无法打开随客户端安装的项目库。" }
    }
}
