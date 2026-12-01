import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ModuleInventory: Decodable {
    let prx: [String]
    let spu: [String]
}

struct SourceInfo: Decodable {
    let title: String, version: String?, serial: String?, format: String?, estimatedBytes: Int64?
    let modules: ModuleInventory?
    let issue: String?
    func description(in language: InterfaceLanguage) -> String {
        let versionText = version.map { language.format("Версия %@", $0) } ?? language.text("Версия не указана")
        var lines = [[format, versionText, serial].compactMap { $0 }.joined(separator: " · ")]
        if let estimatedBytes {
            let size = estimatedBytes.formatted(.byteCount(style: .file).locale(language.locale))
            lines.append(language.format("Оценка места для сборки · %@", size))
        }
        if format == "SELF" {
            lines.append(language.text("EBOOT.BIN будет расшифрован при сборке. При первом использовании потребуется интернет для загрузки RPCS3."))
        }
        return lines.joined(separator: "\n")
    }
}

@MainActor
final class BuildModel: ObservableObject {
    @Published var source: URL?
    @Published var output: URL?
    @Published var logURL: URL?
    @Published var status = ""
    @Published var failed = false
    @Published var busy = false
    @Published private(set) var info: SourceInfo?
    @Published private(set) var checking = false
    @Published private(set) var startedAt: Date?
    @Published private(set) var counter: FileCounter?
    @Published private(set) var lastReport: TestReport?
    private var attempt = TestReport()
    private var cancelled = false
    private var selection = UUID()
    var ready: Bool { source != nil && !checking && (isDemo || (info != nil && info?.issue == nil)) }
    var signal: URL { Bundle.main.resourceURL!.appendingPathComponent("Signal/PS3_GAME", isDirectory: true) }
    var built: ((URL) -> Void)?
    private var worker: Process?
    init() {
        if let data = UserDefaults.standard.data(forKey: "lastTestReport") {
            lastReport = try? JSONDecoder().decode(TestReport.self, from: data)
        }
        if let path = UserDefaults.standard.string(forKey: "lastBuildLog"), FileManager.default.fileExists(atPath: path) {
            logURL = URL(fileURLWithPath: path)
        }
    }
    var sample: URL { Bundle.main.resourceURL!.appendingPathComponent("Sample.elf") }
    let demo = URL(string: "https://github.com/utkuhalis/ps3-homebrew/releases/download/v2.0.0/basicwater.fake.self")!
    var isDemo: Bool { source == demo }
    var isSample: Bool { source == sample }

    func select(_ url: URL) {
        guard !busy else { return }
        let token = UUID()
        selection = token
        source = url
        output = nil
        status = ""
        failed = false
        info = nil
        lastReport = nil
        logURL = nil
        counter = nil
        checking = !isDemo
        guard checking else { return }
        status = "Проверяем файлы…"
        let script = Bundle.main.resourceURL!.appendingPathComponent("build.sh")
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<SourceInfo, Error> in
                Result {
                    let p = Process(), pipe = Pipe()
                    p.executableURL = URL(fileURLWithPath: "/bin/sh")
                    p.arguments = [script.path, "--inspect-details", url.path]
                    p.standardOutput = pipe; p.standardError = pipe
                    try p.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    p.waitUntilExit()
                    guard p.terminationStatus == 0 else {
                        let message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                            .replacingOccurrences(of: "Ошибка сборки: ", with: "")
                        throw NSError(domain: "PS3toApple", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
                    }
                    return try JSONDecoder().decode(SourceInfo.self, from: data)
                }
            }.value
            guard selection == token else { return }
            checking = false
            switch result {
            case .success(let value):
                info = value
                if let issue = value.issue { inspectionFailed(issue) }
                else { status = "Файлы готовы к сборке" }
            case .failure(let error): inspectionFailed(error.localizedDescription)
            }
        }
    }

    private func startReport() {
        attempt = TestReport(serial: info?.serial, version: info?.version,
                             prxCount: info?.modules?.prx.count, spuCount: info?.modules?.spu.count)
        lastReport = nil
        counter = nil
    }

    private func finishReport(_ result: String) {
        attempt.result = result
        lastReport = attempt
        UserDefaults.standard.set(logURL?.path, forKey: "lastBuildLog")
        if let data = try? JSONEncoder().encode(attempt) { UserDefaults.standard.set(data, forKey: "lastTestReport") }
        startedAt = nil
    }

    private func inspectionFailed(_ message: String) {
        failed = true
        status = message
        startReport()
        attempt.record("◆ Проверка файлов игры")
        attempt.record(message)
        finishReport("Проверка файлов завершилась ошибкой.")
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.prompt = InterfaceLanguage.current.text("Выбрать")
        panel.message = InterfaceLanguage.current.text("Выберите папку игры или исполняемый файл PS3.")
        if panel.runModal() == .OK, let url = panel.url { select(url) }
    }

    func save() {
        guard let source, ready, !busy else { return }
        // Select the destination directory and a fresh name. The builder never
        // replaces an earlier game bundle, including under concurrent builds.
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.canCreateDirectories = true
        let base = source.pathExtension.isEmpty ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = (isSample ? InterfaceLanguage.current.text("Проверка PS3") : (isDemo ? "Basic Water" : (info?.title ?? base))) + ".app"
        panel.prompt = InterfaceLanguage.current.text("Собрать")
        panel.message = InterfaceLanguage.current.text("Сохраните приложение под новым именем.")
        guard panel.runModal() == .OK, let target = panel.url else { return }
        build(to: target)
    }

    func build(to target: URL) {
        guard let source, ready, !busy else { return }
        output = nil
        failed = false
        busy = true
        startReport()
        logURL = nil
        cancelled = false
        startedAt = Date()
        status = "Подготовка к сборке…"
        do {
            let folder = try FileManager.default.url(for: .libraryDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
                .appendingPathComponent("Logs/PS3toApple")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let log = folder.appendingPathComponent(UUID().uuidString + ".log")
            try Data().write(to: log)
            logURL = log
            UserDefaults.standard.set(log.path, forKey: "lastBuildLog")
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [Bundle.main.resourceURL!.appendingPathComponent("build.sh").path, isDemo ? "--basic-water" : source.path, target.path]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            worker = process
            let writer = try FileHandle(forWritingTo: log)
            try process.run()
            // Read entire lines (a UTF-8 scalar may span two pipe reads).
            Task {
                var lastError = ""
                do {
                    for try await line in pipe.fileHandleForReading.bytes.lines {
                        try writer.write(contentsOf: Data((line + "\n").utf8))
                        attempt.record(line)
                        if line.hasPrefix("◆ "), let stage = attempt.stages.last, !cancelled {
                            status = stage
                            counter = nil
                        }
                        if let progress = FileCounter(line), !cancelled { counter = progress }
                        if line.hasPrefix("Ошибка") { lastError = line }
                    }
                } catch { lastError = error.localizedDescription }
                try? writer.close()
                process.waitUntilExit()
                worker = nil
                busy = false
                failed = process.terminationStatus != 0
                if failed {
                    finishReport(cancelled ? "Сборка отменена." : "Сборка завершилась ошибкой (код \(process.terminationStatus)).")
                    status = lastError.isEmpty ? "Сборка остановилась. Подробности в журнале." : lastError
                } else {
                    finishReport("Приложение собрано.")
                    output = target
                    if !isSample { built?(target) }
                    status = isSample ? "Тест пройден · 6 × 7 = 42" : "Сборка завершена. Совместимость проверяется при запуске игры."
                }
            }
        } catch {
            failed = true
            busy = false
            worker = nil
            attempt.record(error.localizedDescription)
            finishReport("Не удалось начать сборку.")
            status = error.localizedDescription
        }
    }

    func cancel() {
        guard let proc = worker, proc.isRunning else { return }
        cancelled = true
        status = "Отмена сборки…"
        if kill(-proc.processIdentifier, SIGTERM) != 0 { proc.terminate() }
    }
}

