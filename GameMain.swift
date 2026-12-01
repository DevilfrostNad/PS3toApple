import AppKit
import Darwin

@main
struct GameMain {
    static func run() throws -> Int32 {
        let bundle = Bundle.main
        guard let resources = bundle.resourceURL, let id = bundle.bundleIdentifier,
              let exec = bundle.executableURL else { throw CocoaError(.fileReadCorruptFile) }
        let root = RunRecord.root(id)
        var record = RunRecord(id: UUID(), started: Date())
        let dir = RunRecord.folder(record.id, in: root)
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try record.write(in: dir)
        try JSONEncoder().encode(record.id).write(to: root.appendingPathComponent("LatestRun.json"), options: .atomic)
        do {
            let disk = root.appendingPathComponent("dev_hdd0")
            let cache = root.appendingPathComponent("dev_hdd1")
            for folder in [disk.appendingPathComponent("tmp"), disk.appendingPathComponent("home/00000001/savedata"), cache] {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            let child = Process()
            child.executableURL = exec.deletingLastPathComponent().appendingPathComponent("Game")
            child.arguments = [resources.appendingPathComponent("Boot.elf").path]
            child.currentDirectoryURL = root
            let title = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "PS3"
            var env = LaunchOptions.environment(for: id).merging(ProcessInfo.processInfo.environment) { _, inherited in inherited }
            env["PS3_VFS_ROOT"] = resources.appendingPathComponent("Disc").path
            env["PS3_HDD0_ROOT"] = disk.path
            env["PS3_HDD1_ROOT"] = cache.path
            env["PS3_TITLE"] = title
            env["PS3TOAPPLE_LAUNCHER_PID"] = String(getpid())
            env["PS3TOAPPLE_FRAME_FILE"] = dir.appendingPathComponent("first-frame").path
            let console = CommandLine.arguments.contains("--console")
            // Finder launches redirect stderr to the run report. Keep per-event
            // traces opt-in there, just as on an interactive terminal.
            if !console && env["PS3_VERBOSE"] == nil { env["PS3_VERBOSE"] = "0" }
            let build = try JSONSerialization.jsonObject(with: Data(contentsOf: resources.appendingPathComponent("Build.json"))) as? [String: Any]
            if build?["infamous_runtime"] as? Bool == true {
                if env["PS3TOAPPLE_METAL_BATCH_RECORDS"] == nil { env["PS3TOAPPLE_METAL_BATCH_RECORDS"] = "2048" }
                for key in ["SPU_MFC_LOOKUP_CACHE", "PS3RECOMP_GCM_SPU_PUT_KICK", "PS3RECOMP_GCM_PPU_PUT_KICK",
                            "PS3TOAPPLE_INTERACTIVE_RSX", "PS3TOAPPLE_METAL_MESH_CACHE"] where env[key] == nil {
                    env[key] = "1"
                }
            }
            record.buildStamp = build?["builtAt"] as? String
            let textGame = build?["textConsole"] as? Bool == true
            if !textGame, env["PS3RECOMP_MSL_CACHE"] == nil,
               let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
                let shaders = caches.appendingPathComponent(id).appendingPathComponent("MetalShaders")
                if (try? fm.createDirectory(at: shaders, withIntermediateDirectories: true)) != nil {
                    env["PS3RECOMP_MSL_CACHE"] = shaders.path
                }
            }
            let screen = dir.appendingPathComponent("screen.txt")
            let input = Pipe()
            if textGame {
                env["PS3TOAPPLE_TTY_FILE"] = screen.path
                env["PS3RECOMP_METAL_HEADLESS"] = "1"
                child.standardInput = console ? FileHandle.standardInput as Any : input
            }
            let log = dir.appendingPathComponent("Последний запуск.log")
            var writer: FileHandle?
            if !console {
                try Data().write(to: log)
                writer = try FileHandle(forWritingTo: log)
                child.standardOutput = writer
                child.standardError = writer
            }
            defer { try? writer?.close() }
            child.environment = env
            try child.run()
            record.pid = child.processIdentifier
            try? record.write(in: dir)
            let forward = [SIGTERM, SIGINT, SIGHUP].map { number -> DispatchSourceSignal in
                Darwin.signal(number, SIG_IGN)
                let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
                source.setEventHandler {
                    guard child.isRunning else { return }
                    kill(child.processIdentifier, number)
                    DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
                        if child.isRunning { kill(child.processIdentifier, SIGKILL) }
                    }
                }
                source.resume()
                return source
            }
            defer { forward.forEach { $0.cancel() } }
            if textGame && !console {
                let display = TextGameWindow(title: title, screen: screen, input: input.fileHandleForWriting, child: child)
                display.play()
            }
            child.waitUntilExit()
            record.exitCode = child.terminationStatus
            record.signal = child.terminationReason == .uncaughtSignal
            record.ended = Date()
            try record.write(in: dir)
            return child.terminationStatus
        } catch {
            record.error = error.localizedDescription
            record.ended = Date()
            try? record.write(in: dir)
            throw error
        }
    }
    static func main() {
        do { exit(try run()) } catch {
            if CommandLine.arguments.contains("--console") { fputs(error.localizedDescription + "\n", stderr) }
            else {
                let alert = NSAlert(error: error)
                alert.messageText = "Не удалось запустить игру"
                alert.runModal()
            }
            exit(1)
        }
    }
}
