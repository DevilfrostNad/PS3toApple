import AppKit

struct GameReport {
    let details: [String]
    let log: URL?
    let canConfirm: Bool
    private let buildSummary: TestReport
    let signature: String

    init(_ game: Game) {
        let fm = FileManager.default
        let buildURL = game.url.appendingPathComponent("Contents/Resources/Build.json")
        let data = try? Data(contentsOf: buildURL)
        let meta = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let modules = meta["modules"] as? [String: [String]]
        var summary = TestReport(serial: meta["serial"] as? String, version: meta["version"] as? String,
                                 prxCount: modules?["prx"]?.count, spuCount: modules?["spu"]?.count)
        if let stages = meta["buildStages"] as? [String] {
            summary.stages = stages.filter(TestReport.buildStages.contains)
        }
        if let count = meta["compiledFiles"] as? Int {
            summary.counter = FileCounter("◇ \(count)/\(count)")
        }
        if let version = Bundle(url: game.url)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           version.range(of: #"^[0-9]+(?:\.[0-9]+){0,3}$"#, options: .regularExpression) != nil {
            summary.diagnostics.append("Версия сборщика игры: " + version)
        }
        buildSummary = summary
        let stamp = (try? buildURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let identity = (meta["builtAt"] as? String) ?? String(stamp?.timeIntervalSince1970 ?? 0)
        signature = game.bundleID + "." + identity
        var rows = [game.installed ? "Приложение собрано" : "Файл приложения недоступен"]
        if let n = meta["untranslated_ppu_instructions"] as? Int, n > 0 { rows.append("Непереведённые инструкции PPU · " + String(n)) }
        let root = RunRecord.root(game.bundleID)
        if let id = RunRecord.latest(in: root) {
            let dir = RunRecord.folder(id, in: root)
            let file = dir.appendingPathComponent("Последний запуск.log")
            log = fm.fileExists(atPath: file.path) ? file : nil
            let record = (try? Data(contentsOf: dir.appendingPathComponent("run.json"))).flatMap { try? JSONDecoder().decode(RunRecord.self,from: $0) }
            if let r = record {
                rows.append("Последний запуск · " + r.started.formatted(.dateTime.year().month(.abbreviated).day().hour().minute().locale(InterfaceLanguage.current.locale)))
                if let e = r.error { rows.append("Ошибка запуска · " + e) }
                else if let code = r.exitCode {
                    rows.append(r.signal == true ? "Процесс прерван сигналом " + String(code) :
                                code == 0 ? "Завершено штатно" : "Ошибка · код завершения " + String(code))
                } else if let pid = r.pid, kill(pid,0) == 0 { rows.append("Игра запущена") }
                else { rows.append("Итог запуска не записан") }
            }
            if fm.fileExists(atPath: dir.appendingPathComponent("first-frame").path) { rows.append("Получен первый графический кадр") }
            else if fm.fileExists(atPath: dir.appendingPathComponent("screen.txt").path) { rows.append("Получен текстовый экран игры") }
            else { rows.append("Первый кадр не зарегистрирован") }
            let sameBuild = record?.buildStamp == meta["builtAt"] as? String
            if !sameBuild && record?.pid != nil { rows.append("Последний запуск относится к другой сборке этой игры") }
            canConfirm = sameBuild && record?.pid != nil
        } else {
            let old = root.appendingPathComponent("Последний запуск.log")
            if let date = (try? old.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
                log = old; canConfirm = true
                rows.append("Предыдущая версия · журнал от " + date.formatted(.dateTime.year().month(.abbreviated).day().hour().minute().locale(InterfaceLanguage.current.locale)))
                rows.append("Эта версия игры не записывала статус кадра и код завершения")
            } else {
                log = nil; canConfirm = false
                rows.append("Запусков пока нет")
            }
        }
        details = rows
    }

    func testReport(attempt: TestReport? = nil, gameplayConfirmed: Bool) -> TestReport {
        var summary = buildSummary
        if let attempt {
            summary.stages = attempt.stages
            summary.diagnostics += attempt.diagnostics
        }
        summary.result = details.map { row in
            row.hasPrefix("Ошибка запуска ·") ? "Ошибка запуска приложения." : row
        }.joined(separator: "\n")
        if gameplayConfirmed { summary.diagnostics.append("Игровой процесс проверен пользователем.") }
        summary.diagnostics += TestReport.runtimeMessages(log)
        return summary
    }
}
