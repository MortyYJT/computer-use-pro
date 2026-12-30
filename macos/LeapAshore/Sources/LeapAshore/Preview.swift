import AppKit
import CryptoKit
import CUPBridge

typealias Installation = CUPBridge.Installation
typealias PreviewPhase = CUPBridge.PreviewPhase
typealias PreviewReceipt = CUPBridge.PreviewReceipt
typealias WorkerEvent = CUPBridge.WorkerEvent
typealias PreviewController = PreviewRun<ApplicationRecord, Profile>

struct MacResources {
    let demo: SampleData
    let digest: String
    let install: Installation
    let catalogURL: URL

    init(folder: URL) throws {
        let data = try Data(contentsOf: folder.appendingPathComponent("Demo.json"))
        demo = try JSONDecoder().decode(SampleData.self, from: data)
        digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        install = try JSONDecoder().decode(Installation.self,
                                            from: Data(contentsOf: folder.appendingPathComponent("Installation.json")))
        catalogURL = folder.appendingPathComponent("Programs.json")
    }
}

extension PreviewRun where Record == ApplicationRecord, ProfileData == Profile {
    convenience init(resources: MacResources) {
        self.init(install: resources.install, digest: resources.digest) { record, profile in
            guard resources.demo.matches(record, profile: profile) else { return nil }
            return FormReference(id: record.id, target: record.target,
                checked: record.customMaterials.filter(\.done).map(\.id),
                ready: record.ready && record.status.active)
        }
    }
}
