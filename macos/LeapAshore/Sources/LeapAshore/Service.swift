import Foundation

struct AdvisorEvent: Decodable {
    struct Citation: Decodable, Identifiable {
        let n: Int
        let title: String
        let url: String
        let status: String
        var id: Int { n }
    }
    let type: String
    var text: String?
    var message: String?
    var summary: String?
    var id: String?
    var citations: [Citation]?
}

struct Account: Decodable { let email: String }
struct SessionInfo: Decodable { let authEnabled: Bool; let account: Account? }

private final class SameOrigin: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// The authenticated API never receives an instruction to start a local process.
/// The session and its cookies are scoped to this login, with no disk cache.
@MainActor final class LeapAPI {
    static let site = "https://leapashore.mortyyjt.site"
    private let session: URLSession
    private let decoder = JSONDecoder()

    init(configuration: URLSessionConfiguration = .ephemeral) {
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 180
        configuration.httpCookieAcceptPolicy = .onlyFromMainDocumentDomain
        session = URLSession(configuration: configuration, delegate: SameOrigin(), delegateQueue: nil)
    }

    func discard() { session.invalidateAndCancel() }

    private func request(_ path: String, _ method: String = "GET", fields: [String: Any]? = nil,
                         query: [URLQueryItem] = [], key: String? = nil) throws -> URLRequest {
        guard var components = URLComponents(string: Self.site + "/api/" + path) else { throw URLError(.badURL) }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url, url.scheme == "https", url.host == "leapashore.mortyyjt.site",
              url.path.hasPrefix("/api/") else { throw URLError(.badURL) }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.mainDocumentURL = URL(string: Self.site)
        if let fields {
            r.httpBody = try JSONSerialization.data(withJSONObject: fields)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let key { r.setValue(key, forHTTPHeaderField: "Idempotency-Key") }
        return r
    }

    private func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 200...299: return
        case 401, 403: throw AppIssue("登录已失效或没有操作权限，请重新登录。")
        case 409: throw AppIssue("这份资料已在其他设备上更新，请刷新后重新核对。")
        case 429: throw AppIssue("操作过于频繁或额度不足，请稍后再试。")
        case 400, 422: throw AppIssue("请检查填写的内容或验证码。")
        default: throw AppIssue("服务暂时无法响应，请稍后刷新确认。")
        }
    }

    private func get<T: Decodable>(_ r: URLRequest) async throws -> T {
        let (data, response) = try await session.data(for: r)
        try validate(response)
        return try decoder.decode(T.self, from: data)
    }

    func requestCode(email: String) async throws -> Int {
        struct Code: Decodable { let sent: Bool; let resendAfter: Int }
        let result: Code = try await get(request("auth/code", "POST", fields: ["email": email]))
        guard result.sent else { throw AppIssue("验证码未发送。") }
        return max(1, result.resendAfter)
    }

    func verify(email: String, code: String) async throws -> Account {
        struct Login: Decodable { let account: Account }
        let login: Login = try await get(request("auth/verify", "POST", fields: ["email":email, "code":code]))
        let info: SessionInfo = try await get(request("auth/me"))
        guard info.authEnabled, let current = info.account, current.email.lowercased() == email.lowercased(),
              current.email == login.account.email else { throw AppIssue("未能验证当前登录身份。") }
        return current
    }

    func logout() async throws {
        let (_, response) = try await session.data(for: request("auth/logout", "POST", fields: [:]))
        try validate(response)
    }

    func load() async throws -> Workspace {
        let profile: Profile = try await get(request("profile"))
        let records: [ApplicationRecord] = try await get(request("application-records"))
        guard Set(records.map(\.id)).count == records.count else { throw AppIssue("收到重复记录，请刷新。") }
        return .init(profile: profile, records: records)
    }

    func save(_ profile: Profile, previous: Profile) async throws -> Profile {
        guard let version = previous.version else { throw AppIssue("缺少档案版本，请刷新。") }
        let new = try JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as? [String: Any] ?? [:]
        let old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(previous)) as? [String: Any] ?? [:]
        var fields: [String:Any] = ["baseVersion": version]
        for name in Set(new.keys).union(old.keys) where name != "version" {
            if !(new[name] as? NSObject ?? NSNull()).isEqual(old[name] ?? NSNull()) {
                fields[name] = new[name] ?? NSNull()
            }
        }
        return try await get(request("profile", "PATCH", fields: fields))
    }

    func save(_ record: ApplicationRecord, previous: ApplicationRecord?) async throws -> ApplicationRecord {
        var fields = [String:Any]()
        if let previous {
            guard record.id == previous.id, !record.id.isEmpty,
                  record.id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                      (97...122).contains($0) || [45,58,95].contains($0) }) else { throw AppIssue("无效的申请编号。") }
            fields["baseVersion"] = previous.version
        }
        if previous == nil || (record.programId == nil && record.school != previous?.school) { fields["school"] = record.school }
        if previous == nil || (record.programId == nil && record.name != previous?.name) { fields["name"] = record.name }
        if record.round != previous?.round { fields["round"] = (record.round as Any?) ?? NSNull() }
        if record.status != previous?.status { fields["status"] = record.status.rawValue }
        if record.deadline != previous?.deadline { fields["deadline"] = (record.deadline as Any?) ?? NSNull() }
        if record.materialNotes != previous?.materialNotes { fields["materialNotes"] = record.materialNotes }
        if record.customMaterials != previous?.customMaterials {
            fields["customMaterials"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(record.customMaterials))
        }
        if let previous {
            let changes = record.materials.filter { item in previous.materials.contains { $0.key == item.key && $0.ready != item.ready } }
            if !changes.isEmpty {
                fields["materialTicks"] = Dictionary(changes.map { ($0.key, $0.ready) }, uniquingKeysWith: { _, b in b })
                fields["materialBasis"] = Dictionary(changes.map { ($0.key, $0.digest) }, uniquingKeysWith: { _, b in b })
            }
            return try await get(request("application-records/" + record.id, "PATCH", fields: fields))
        }
        return try await get(request("application-records", "POST", fields: fields, key: record.id))
    }

    func programs(matching query: String, offset: Int) async throws -> [Program] {
        try await get(request("programs", query: [URLQueryItem(name:"q", value:query),
                        URLQueryItem(name:"limit", value:"60"), URLQueryItem(name:"offset", value:String(offset))]))
    }
    func addProgram(_ id: String) async throws -> ApplicationRecord {
        try await get(request("application-records/catalog", "POST", fields:["programId":id]))
    }

    func chat(thread: String, text: String, approval: (String, Bool)? = nil,
              handle: (AdvisorEvent) -> Void) async throws {
        var fields: [String:Any] = ["conversationId": thread]
        if let approval {
            fields["interruptId"] = approval.0
            fields["approved"] = approval.1
        } else { fields["message"] = text }
        let r = try request(approval == nil ? "advisor/chat" : "advisor/confirm", "POST", fields:fields)
        let (stream, response) = try await session.bytes(for:r)
        try validate(response)
        for try await line in stream.lines where line.hasPrefix("data:") {
            try Task.checkCancellation()
            let event = try decoder.decode(AdvisorEvent.self, from: Data(line.dropFirst(5).utf8))
            handle(event)
            if event.type == "done" { return }
        }
        throw AppIssue("回复中断，已停止接收。")
    }

    func stop(_ thread: String) async {
        guard let r = try? request("advisor/stop", "POST", fields:["conversationId": thread]) else { return }
        _ = try? await session.data(for:r)
    }
}
