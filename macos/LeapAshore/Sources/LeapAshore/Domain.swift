import Foundation

enum Page: String, Identifiable, CaseIterable {
    case overview = "申请总览", applications = "我的申请", checklist = "材料清单"
    case programs = "项目库", advisor = "申请顾问", computer = "电脑操控", profile = "个人档案"
    var id: Self { self }
    var icon: String {
        switch self {
        case .overview: return "rectangle.grid.2x2"
        case .applications: return "folder"
        case .checklist: return "checklist"
        case .programs: return "building.columns"
        case .advisor: return "bubble.left.and.bubble.right"
        case .computer: return "cursorarrow.motionlines"
        case .profile: return "person.crop.circle"
        }
    }
}

struct ChecklistItem: Codable, Identifiable, Equatable {
    let id: String
    var label: String
    var done: Bool
}

struct Requirement: Codable, Identifiable, Equatable {
    var id: String { key }
    let key: String
    let type: String
    let digest: String
    let quote: String
    let sourceUrl: String
    var ready: Bool
    var changed: Bool
    var label: String {
        ["transcript":"成绩单", "language_score":"语言成绩", "cv":"个人简历", "recommendation":"推荐信",
         "personal_statement":"个人陈述", "test_score":"标化考试成绩", "writing_sample":"写作样本",
         "portfolio":"作品集", "other":"其他材料"][type] ?? type
    }
}

enum Stage: String, Codable, CaseIterable, Identifiable {
    case considering, applying, submitted, offered, rejected, excluded
    var id: Self { self }
    var label: String {
        switch self {
        case .considering: return "考虑中"
        case .applying: return "准备中"
        case .submitted: return "已提交"
        case .offered: return "已录取"
        case .rejected: return "未录取"
        case .excluded: return "已放弃"
        }
    }
    var active: Bool { self == .considering || self == .applying }
}

enum Day {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }()
    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false
        return f
    }()
    static func add(_ days: Int, to base: Date = Date()) -> String {
        formatter.string(from: calendar.date(byAdding: .day, value: days, to: base) ?? base)
    }
    static func parse(_ date: String?) -> Date? {
        guard let date, let value = formatter.date(from: date), formatter.string(from: value) == date else { return nil }
        return value
    }
    static func distance(_ date: String?, from now: Date = Date()) -> Int? {
        guard let value = parse(date) else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: value).day
    }
    static func short(_ date: String?) -> String {
        guard let value = parse(date) else { return "日期待定" }
        return "\(calendar.component(.month, from: value)) 月 \(calendar.component(.day, from: value)) 日"
    }
}

struct ApplicationRecord: Codable, Identifiable, Equatable {
    let id: String
    var programId: String?
    var school: String
    var name: String
    var round: String?
    var status: Stage
    var deadline: String?
    var sourceUrl: String?
    var materials: [Requirement] = []
    var customMaterials: [ChecklistItem] = []
    var materialNotes = ""
    var version: String = UUID().uuidString

    var total: Int { materials.count + customMaterials.count }
    var done: Int { materials.filter { $0.ready && !$0.changed }.count + customMaterials.filter(\.done).count }
    var ready: Bool { total > 0 && done == total }
    var remaining: Int? { Day.distance(deadline) }
    var due: String {
        guard let days = remaining else { return "未设日期" }
        if days == 0 { return "今天截止" }
        if days < 0 { return "已过期" }
        return "余 \(days) 天"
    }
    var target: String { school + " · " + name }
    var canonical: String { school + "\n" + name }
    var query: String { school + " " + name + " " + (round ?? "") }
    static func byDate(_ a: Self, _ b: Self) -> Bool {
        if a.status.active != b.status.active { return a.status.active }
        if a.deadline == b.deadline { return a.id < b.id }
        return (a.deadline ?? "~") < (b.deadline ?? "~")
    }
}

struct Profile: Codable, Equatable {
    var version: Int?
    var schoolName: String?
    var major: String?
    var educationLevel: String?
    var gpaScore: Double?
    var gpaScale: Double?
    var englishScore: String?
    var intake: String?
    var targetDegree: String?
    var targetField: String?
    var gpa: String {
        guard let score = gpaScore, let scale = gpaScale else { return "未填写" }
        return "\(score.formatted()) / \(scale.formatted())"
    }
}

struct Program: Codable, Identifiable, Equatable {
    struct Source: Codable, Equatable { let url: String }
    var id: String { slug }
    let slug: String
    let university: String
    var original: String?
    let name: String
    var nameEn: String?
    var country: String?
    var source: Source?
    var variant: String?
    var collected: String?
    var academicRequirement: String?
    var englishRequirement: String?
    var searchText: String { [university, original, name, nameEn, country].compactMap { $0 }.joined(separator: " ") }
}

struct Workspace: Codable {
    var profile: Profile
    var records: [ApplicationRecord]
}

struct SampleData: Decodable {
    struct Sample: Decodable {
        let id, school, name, round: String
        let days: Int
        let status: Stage
        let items: [String]
        let done: Int

        func record(now: Date) -> ApplicationRecord {
            let checks = items.enumerated().map { ChecklistItem(id: "c-\($0.offset)", label: $0.element, done: $0.offset < done) }
            return .init(id: id, school: school, name: name, round: round, status: status,
                         deadline: Day.add(days, to: now), customMaterials: checks)
        }
    }
    let profile: Profile
    let applications: [Sample]
    func workspace(now: Date = Date()) -> Workspace {
        Workspace(profile: profile, records: applications.map { $0.record(now: now) })
    }
    // Free-form edits or account data must never enter the synthetic worker.
    func matches(_ record: ApplicationRecord, profile current: Profile) -> Bool {
        guard current == profile, let sample = applications.first(where: { $0.id == record.id }) else { return false }
        let source = sample.record(now: Date())
        return record.school == source.school && record.name == source.name && record.round == source.round &&
               record.customMaterials.map(\.id) == source.customMaterials.map(\.id) &&
               record.customMaterials.map(\.label) == sample.items && record.materials.isEmpty
    }
}

struct WorkspaceFile {
    let location: URL
    func load() throws -> Workspace? {
        guard FileManager.default.fileExists(atPath: location.path) else { return nil }
        let workspace = try JSONDecoder().decode(Workspace.self, from: Data(contentsOf: location))
        guard Set(workspace.records.map(\.id)).count == workspace.records.count else { throw AppIssue("本机记录有重复编号。") }
        return workspace
    }
    func save(_ value: Workspace) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(value).write(to: location, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: location.path)
    }
}

struct AppIssue: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nonempty: String? { trimmed.isEmpty ? nil : trimmed }
    var webURL: URL? {
        guard let u = URL(string: self), u.scheme?.lowercased() == "https", u.user == nil,
              u.password == nil, u.host != nil else { return nil }
        return u
    }
}
