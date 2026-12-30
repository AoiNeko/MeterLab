import Cocoa
import FlutterMacOS
import UniformTypeIdentifiers

final class MainFlutterWindow: NSWindow {
    private var archives: FlutterMethodChannel?
    private let maximumArchive = 128 * 1024 * 1024 + 36 * 1024

    override func awakeFromNib() {
        let controller = FlutterViewController()
        contentViewController = controller
        RegisterGeneratedPlugins(registry: controller)
        let channel = FlutterMethodChannel(
            name: "com.meterlab.studio/archives",
            binaryMessenger: controller.engine.binaryMessenger
        )
        archives = channel
        channel.setMethodCallHandler { [weak self] call, reply in
            guard let window = self else {
                reply(FlutterError(code: "CLOSED", message: "窗口已关闭", details: nil))
                return
            }
            window.handle(call, reply)
        }
        super.awakeFromNib()
        let visible = (screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width: 1440, height: 920)
        let width = min(1440, visible.width - 24)
        let height = min(955, visible.height - 54)
        contentMinSize = NSSize(width: min(1090, width), height: min(680, height))
        setContentSize(NSSize(width: width, height: height))
        center()
        title = "MeterLab · 多能源设备模拟器"
    }

    private func handle(_ call: FlutterMethodCall, _ reply: @escaping FlutterResult) {
        if call.method == "workspace" {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            reply(base?.appendingPathComponent("MeterLabStudio", isDirectory: true).path)
            return
        }
        guard let args = call.arguments as? [String: String], let directory = args["folder"] else {
            reply(FlutterError(code: "ARGUMENT", message: "缺少归档目录", details: nil))
            return
        }
        let folder = URL(fileURLWithPath: directory, isDirectory: true).resolvingSymlinksInPath()
        let storage = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("MeterLabStudio/backups", isDirectory: true).resolvingSymlinksInPath()
        guard folder.path == storage?.path else {
            reply(FlutterError(code: "FOLDER", message: "归档目录与本机工作区不一致", details: nil))
            return
        }
        switch call.method {
        case "copyIn":
            let panel = NSOpenPanel()
            configure(panel)
            panel.allowsMultipleSelection = false
            panel.canChooseDirectories = false
            panel.resolvesAliases = false
            panel.prompt = "导入并校验"
            panel.beginSheetModal(for: self) { result in
                guard result == .OK, let selected = panel.url else {
                    reply(nil)
                    return
                }
                let target = folder.appendingPathComponent("import-\(UUID().uuidString).emsim")
                self.copyArchive(from: selected, to: target, imported: true, reply: reply)
            }
        case "copyOut":
            guard let name = args["name"], name.range(of: #"^[a-zA-Z0-9._-]{1,122}\.emsim$"#, options: .regularExpression) != nil else {
                reply(FlutterError(code: "FILENAME", message: "文件名无效", details: nil))
                return
            }
            let panel = NSSavePanel()
            configure(panel)
            panel.nameFieldStringValue = name
            panel.prompt = "另存为"
            panel.beginSheetModal(for: self) { result in
                guard result == .OK, let selected = panel.url else {
                    reply(nil)
                    return
                }
                self.copyArchive(from: folder.appendingPathComponent(name), to: selected, imported: false, reply: reply)
            }
        default:
            reply(FlutterMethodNotImplemented)
        }
    }

    private func configure(_ panel: NSSavePanel) {
        if #available(macOS 11.0, *), let kind = UTType(filenameExtension: "emsim", conformingTo: .data) {
            panel.allowedContentTypes = [kind]
        } else {
            panel.allowedFileTypes = ["emsim"]
        }
        panel.allowsOtherFileTypes = false
    }

    private func copyArchive(from source: URL, to target: URL, imported: Bool, reply: @escaping FlutterResult) {
        let limit = maximumArchive
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let file = try source.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
                guard file.isRegularFile == true, file.isSymbolicLink != true,
                      let length = file.fileSize, length > 0, length <= limit,
                      source.pathExtension.lowercased() == "emsim",
                      target.pathExtension.lowercased() == "emsim" else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                let archive = try Data(contentsOf: source, options: .mappedIfSafe)
                guard archive.count == length else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                try archive.write(to: target, options: imported ? .withoutOverwriting : .atomic)
                DispatchQueue.main.async { reply(target.lastPathComponent) }
            } catch {
                DispatchQueue.main.async {
                    reply(FlutterError(code: "ARCHIVE_IO", message: "请检查文件大小、格式和读写权限", details: nil))
                }
            }
        }
    }
}
