import AppKit
import SwiftUI

@main
enum Launch {
    @MainActor static func main() {
        signal(SIGPIPE, SIG_IGN)
        if CommandLine.arguments.dropFirst().first == "--verify-native" {
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            Task { @MainActor in
                do {
                    try await NativeCheck.run()
                    exit(0)
                } catch {
                    FileHandle.standardError.write(Data("Native verification failed: \(error)\n".utf8))
                    exit(1)
                }
            }
            app.run()
        } else {
            LeapAshoreDesktop.main()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct LeapAshoreDesktop: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: WorkspaceModel?

    init() {
        if let directory = Bundle.main.resourceURL, let resources = try? MacResources(folder: directory),
           let storage = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first {
            _model = State(initialValue:WorkspaceModel(resources: resources,
                                directory:storage.appendingPathComponent("LeapAshore/Practice")))
        }
    }

    var body: some Scene {
        Window("鱼跃彼岸",id:"main") {
            if let model {
                Workbench(model:model)
                    .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in
                        model.preview.cancel()
                        model.api.discard()
                    }
            } else {
                Blank(icon:"exclamationmark.triangle",title:"应用资源不完整",detail:"请从 CUP 工作区重新安装本机客户端。")
            }
        }.windowStyle(.hiddenTitleBar)
            .defaultSize(width:1110,height:790)
            .windowResizability(.contentMinSize)
            .commands {
                CommandGroup(replacing:.newItem) {
                    Button("添加申请") { model?.panel = .newRecord }
                        .disabled(model?.locked != false || model?.panel != nil).keyboardShortcut("n")
                }
                CommandMenu("工作区") {
                    ForEach(Array(Page.allCases.enumerated()),id:\.offset) { index, item in
                        Button(item.rawValue) { model?.page = item }
                            .disabled(model?.panel != nil).keyboardShortcut(KeyEquivalent(Character(String(index+1))))
                    }
                    Divider()
                    Button("停止当前电脑任务") { model?.preview.cancel() }
                        .disabled(model?.preview.running != true).keyboardShortcut(".",modifiers:[.command,.shift])
                }
            }
    }
}
