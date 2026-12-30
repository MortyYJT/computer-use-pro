import Foundation
import XCTest
@testable import LeapAshore

private func temporaryDirectory() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

@MainActor
private func workspace(in folder: URL) throws -> WorkspaceModel {
    let repo = URL(fileURLWithPath:#filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    try FileManager.default.copyItem(at:repo.appendingPathComponent("Resources/Demo.json"),
                                    to:folder.appendingPathComponent("Demo.json"))
    // The test directory intentionally has no launcher or external worker.
    let install = Installation(root:folder.path,api:folder.path,path:"/usr/bin:/bin")
    try JSONEncoder().encode(install).write(to:folder.appendingPathComponent("Installation.json"))
    return try WorkspaceModel(resources:MacResources(folder:folder),directory:folder)
}

final class WorkspaceTests: XCTestCase {
    func testBeijingDayAndYearBoundary() throws {
        let late = try XCTUnwrap(ISO8601DateFormatter().date(from:"2026-12-31T16:01:00Z"))
        XCTAssertEqual(Day.add(0, to:late), "2027-01-01")
        XCTAssertEqual(Day.distance("2026-12-31",from:late), -1)
        XCTAssertEqual(Day.distance("2027-01-10",from:late), 9)
        XCTAssertNotNil(Day.parse("2028-02-29"))
        XCTAssertNil(Day.parse("2027-02-29"))
        XCTAssertNil(Day.parse("2026-2-1"))
        XCTAssertNil(Day.parse("2026-03-09x"))
    }

    func testRequiresEveryCurrentChecklistItem() {
        var item = ApplicationRecord(id:"1",school:"School",name:"Course",status:.considering)
        XCTAssertFalse(item.ready)
        item.customMaterials = [.init(id:"c-1",label:"CV",done:true)]
        XCTAssertTrue(item.ready)
        item.materials = [.init(key:"new",type:"cv",digest:"basis",quote:"CV",sourceUrl:"",ready:true,changed:true)]
        XCTAssertFalse(item.ready)
        item.materials[0].changed = false
        XCTAssertTrue(item.ready)
    }

    func testOnlyHTTPSWebLinks() {
        XCTAssertNotNil("https://example.invalid/path?a=1".webURL)
        for bad in ["http://example.invalid","file:///file","https://user@example.invalid","app://test","javascript:void(0)"] {
            XCTAssertNil(bad.webURL)
        }
    }

    @MainActor func testFixtureMustMatchAndBeActive() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at:root) }
        let model = try workspace(in:root)
        let initial = try XCTUnwrap(model.sample)
        XCTAssertTrue(model.canPreview(initial))
        var item = initial
        item.name += " changed"
        XCTAssertFalse(model.canPreview(item))
        item = initial
        item.customMaterials[0].label = "different"
        XCTAssertFalse(model.canPreview(item))
        item = initial
        item.status = .submitted
        XCTAssertFalse(model.canPreview(item))
        item = initial
        item.customMaterials[0].done = false
        XCTAssertFalse(model.canPreview(item))
        var profile = model.profile
        profile.major = "different"
        XCTAssertFalse(model.resources.demo.matches(initial,profile:profile))
        model.preview.prepare(initial,profile:profile,local:true)
        XCTAssertEqual(model.preview.phase,.blocked)
        XCTAssertNil(model.preview.ticket)
        model.preview.prepare(initial,profile:model.profile,local:false)
        XCTAssertEqual(model.preview.phase,.blocked)
        XCTAssertFalse(model.preview.running)
    }

    @MainActor func testConflictingEditAndStaleDelegation() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at:root) }
        let model = try workspace(in:root)
        let old = try XCTUnwrap(model.sample)
        var item = old
        item.materialNotes = "local note"
        try await model.submit(item)
        XCTAssertNotEqual(model.selected?.version,old.version)
        do { try await model.submit(old); XCTFail("stale edit succeeded") }
        catch { XCTAssertTrue(error is AppIssue) }
        model.delegate(old)
        XCTAssertEqual(model.preview.phase,.idle)
        let saved = try XCTUnwrap(model.disk.load())
        XCTAssertEqual(saved.records.first(where:{$0.id == old.id})?.materialNotes,"local note")
        let attributes = try FileManager.default.attributesOfItem(atPath:model.disk.location.path)
        XCTAssertEqual(attributes[.posixPermissions] as? Int,0o600)
    }

    @MainActor func testSameProgramAddedOnceAndIsNeverDelegated() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at:root) }
        let model = try workspace(in:root)
        let count = model.records.count
        let program = Program(slug:"local", university:"School", name:"Course")
        try await model.addProgram(program)
        try await model.addProgram(program)
        XCTAssertEqual(model.records.count,count+1)
        let added = try XCTUnwrap(model.selected)
        XCTAssertEqual(added.programId,program.id)
        XCTAssertFalse(model.isSample(added))
        model.resetDemo()
        XCTAssertEqual(model.records.count,count)
        XCTAssertNil(model.selectedOrStored(added.id))
    }

    @MainActor func testCorruptWorkspaceIsPreservedUntilReset() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at:root) }
        let file = root.appendingPathComponent("practice.json")
        let bad = Data("not JSON".utf8)
        try bad.write(to:file)
        let model = try workspace(in:root)
        XCTAssertNotNil(model.errorMessage)
        do { try await model.submit(try XCTUnwrap(model.sample)); XCTFail("corrupt file overwritten") }
        catch { XCTAssertTrue(error is AppIssue) }
        XCTAssertEqual(try Data(contentsOf:file),bad)
        model.resetDemo()
        var saved = try XCTUnwrap(model.disk.load())
        saved.records.append(saved.records[0])
        try model.disk.save(saved)
        XCTAssertThrowsError(try model.disk.load())
    }

    func testInvalidReceiptsNeverCountAsSuccess() throws {
        var event = WorkerEvent(event:"verified",ticket:"ticket",target:"target",checked:12,
              submitAttempts:0,verified:true,frames:[Data(),Data()],calls:2,tokens:10,
              elapsedMs:5,model:"local",runtime:"SkyDiveRuntime")
        XCTAssertNil(PreviewReceipt(message:event,ticket:"ticket",target:"target"))
        event.frames = [Data([1]),Data([2])]
        XCTAssertNil(PreviewReceipt(message:event,ticket:"ticket",target:"target"))
        event.submitAttempts = 1
        XCTAssertNil(PreviewReceipt(message:event,ticket:"ticket",target:"target"))
        XCTAssertNil(PreviewReceipt(message:event,ticket:"other",target:"target"))
    }
}

/// All URL requests, including unexpected paths, terminate inside the test process.
private final class SampleTransport: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        guard url.host == "leapashore.mortyyjt.site", url.scheme == "https" else {
            client?.urlProtocol(self,didFailWithError:URLError(.unsupportedURL))
            return
        }
        let result: (Int,String)
        switch (request.httpMethod ?? "",url.path) {
        case ("POST","/api/auth/verify"):
            result = (200,#"{"account":{"email":"student@example.invalid"}}"#)
        case ("GET","/api/auth/me"):
            result = (200,#"{"authEnabled":true,"account":{"email":"student@example.invalid"}}"#)
        case ("GET","/api/profile"):
            result = (200,#"{"version":7,"schoolName":"Account only"}"#)
        case ("GET","/api/application-records"):
            result = (200,#"[{"id":"lake","school":"Account school","name":"Course","status":"applying","materials":[],"customMaterials":[],"materialNotes":"","version":"1"}]"#)
        case ("POST","/api/application-records") where request.value(forHTTPHeaderField:"Idempotency-Key") == "id-new":
            result = (200,#"{"id":"new","school":"Created","name":"Course","status":"considering","materials":[],"customMaterials":[],"materialNotes":"","version":"1"}"#)
        case ("PATCH","/api/application-records/lake"): result = (409,"{}")
        case ("POST","/api/advisor/chat"):
            result = (200,"data: {\"type\":\"execute\",\"text\":\"untrusted\"}\n\ndata: {\"type\":\"token\",\"text\":\"content\"}\n\ndata: {\"type\":\"done\"}\n\n")
        case ("POST","/api/auth/logout"): result = (200,"{}")
        default: result = (404,"{}")
        }
        let response = HTTPURLResponse(url:url,statusCode:result.0,httpVersion:"HTTP/1.1",headerFields:nil)!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:Data(result.1.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor private func inMemoryAPI() -> LeapAPI {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [SampleTransport.self]
    return LeapAPI(configuration:config)
}

final class AccountTests: XCTestCase {
    @MainActor func testDifferentAccountRejected() async throws {
        let api = inMemoryAPI()
        defer { api.discard() }
        do {
            _ = try await api.verify(email:"different@example.invalid",code:"000000")
            XCTFail("accepted different account")
        } catch { XCTAssertTrue(error.localizedDescription.contains("登录身份")) }
    }

    @MainActor func testLogoutAndAccountIsolation() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at:root) }
        let model = try workspace(in:root)
        model.api.discard()
        model.api = inMemoryAPI()
        let old = try XCTUnwrap(model.sample)
        let disk = try Data(contentsOf:model.disk.location)
        try await model.login(email:"student@example.invalid",code:"000000")
        XCTAssertFalse(model.isDemo)
        XCTAssertEqual(model.profile.schoolName,"Account only")
        XCTAssertFalse(model.isSample(old))
        model.delegate(old)
        XCTAssertEqual(model.preview.phase,.idle)
        model.chat.send("hello",model:model)
        for _ in 0..<150 where model.chat.busy { try await Task.sleep(for:.milliseconds(20)) }
        XCTAssertFalse(model.chat.busy)
        XCTAssertEqual(model.chat.messages.last?.text,"content")
        XCTAssertNil(model.chat.messages.last?.previewID)
        XCTAssertEqual(model.preview.phase,.idle)
        XCTAssertEqual(try Data(contentsOf:model.disk.location),disk)
        await model.logout()
        XCTAssertTrue(model.isDemo)
        XCTAssertTrue(model.chat.messages.isEmpty)
        XCTAssertEqual(model.sample,old)
        XCTAssertEqual(try Data(contentsOf:model.disk.location),disk)
        model.api.discard()
    }

    @MainActor func testCreateKeyAndWriteConflict() async throws {
        let api = inMemoryAPI()
        defer { api.discard() }
        let draft = ApplicationRecord(id:"id-new",school:"School",name:"Course",status:.considering)
        let created = try await api.save(draft,previous:nil)
        XCTAssertEqual(created.id,"new")
        let data = try await api.load()
        let current = try XCTUnwrap(data.records.first)
        do {
            _ = try await api.save(current, previous:current)
            XCTFail("failed to reject a stale update")
        } catch { XCTAssertTrue(error.localizedDescription.contains("刷新")) }
    }
}
