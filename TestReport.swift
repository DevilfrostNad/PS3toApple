import AppKit
import Darwin

struct FileCounter: Codable {
    let done: Int
    let total: Int

    init?(_ line: String) {
        guard line.hasPrefix("◇ ") else { return nil }
        let parts = line.dropFirst(2).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let done = Int(parts[0]), let total = Int(parts[1]),
              total > 0, (0...total).contains(done) else { return nil }
        self.done = done
        self.total = total
    }

    func label(in language: InterfaceLanguage) -> String {
        language.format("Скомпилировано файлов: %lld из %lld", done, total)
    }
}

struct TestReport: Codable {
    var serial: String?
    var version: String?
    var prxCount: Int?
    var spuCount: Int?
    var result = ""
    var stages: [String] = []
    var counter: FileCounter?
    var diagnostics: [String] = []

    static let buildStages = ["Проверка файлов игры", "Загрузка компонента RPCS3 для расшифровки",
        "Расшифровка дискового EBOOT.BIN", "Загрузка Basic Water 2.0.0 из релиза автора",
        "Подготовка исполняемого файла PS3", "Анализ кода PowerPC", "Перевод инструкций PPU в C++",
        "Поиск и перевод встроенных программ SPU", "Компиляция для Apple Silicon", "Компоновка приложения",
        "Упаковка приложения и файлов игры", "Подпись и проверка приложения", "Проверка результата вычисления тестовой программы",
        "Сохранение приложения", "Приложение собрано"]

    // Export fixed messages and numeric diagnostics only. Logs can contain paths, arguments and guest output.
    mutating func record(_ line: String) {
        if line.hasPrefix("◆ "), Self.buildStages.contains(String(line.dropFirst(2))) {
            let stage = String(line.dropFirst(2))
            if stages.last != stage { stages.append(stage) }
        } else if let value = FileCounter(line) {
            counter = value
        } else if let message = Self.buildMessage(line), !diagnostics.contains(message), diagnostics.count < 20 {
            diagnostics.append(message)
        }
    }

    static func buildMessage(_ line: String) -> String? {
        let categories = [("Не удалось загрузить компонент RPCS3", "Не удалось загрузить компонент RPCS3."),
            ("RPCS3 не смог подготовить", "Расшифровка EBOOT.BIN не удалась."),
            ("зашифрован", "Исполняемый файл зашифрован."),
            ("Недостаточно места", "Недостаточно места для сборки."),
            ("приложение с таким именем", "Имя приложения уже занято."),
            ("распаковать", "Требуется распакованная игра."),
            ("нет USRDIR", "В папке игры отсутствует EBOOT."),
            ("PowerPC 64", "Формат исполняемого файла не поддерживается."),
            ("Поврежд", "Повреждена структура исполняемого файла."),
            ("за предел", "Некорректный диапазон адресов или данных."),
            ("обрываются", "Файл содержит неполные данные."),
            ("ссылка или специальный файл", "Папка игры содержит ссылку или специальный файл."),
            ("Command Line Tools", "Недоступны инструменты компиляции Xcode."),
            ("требуется Python", "Требуется поддерживаемая версия Python."),
            ("контрольная сумма", "Не совпала контрольная сумма загрузки."),
            ("программы SPU удалось", "Не все программы SPU удалось перевести."),
            ("не нашёл функций", "Не найдены функции для перекомпиляции."),
            ("сборка отменена", "Сборка отменена."),
            ("fatal error:", "Компилятор сообщил о критической ошибке."),
            ("undefined symbols", "Компоновщик обнаружил неопределённые символы.")]
        if let message = categories.first(where: { line.localizedCaseInsensitiveContains($0.0) }) { return message.1 }
        if let range = line.range(of: #"непереведённых инструкций PPU — [0-9]{1,12}"#, options: .regularExpression) {
            return String(line[range])
        }
        if let range = line.range(of: #"returned non-zero exit status [0-9]{1,3}"#, options: .regularExpression) {
            return "Код ошибки инструмента: " + String(line[range].split(separator: " ").last!)
        }
        return nil
    }

    static func runtimeMessages(_ url: URL?) -> [String] {
        guard let url, let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        // Large games can generate multi-gigabyte logs. Inspect only the beginning and the end.
        do {
            let size = try handle.seekToEnd()
            try handle.seek(toOffset: 0)
            var bytes = try handle.read(upToCount: 32768) ?? Data()
            if size > 32768 {
                try handle.seek(toOffset: max(32768, size - min(size, 32768)))
                bytes.append(10)
                bytes.append(try handle.read(upToCount: 32768) ?? Data())
            }
            let patterns = [#"^\[ppu\] loaded [0-9]{1,4} PT_LOAD segments, entry OPD 0x[0-9A-Fa-f]{1,8}$"#,
                #"^\[boot\] dispatching entry OPD 0x[0-9A-Fa-f]{1,8} \(stack top 0x[0-9A-Fa-f]{1,8}\)$"#,
                #"^\[cellVideoOut\] GetResolution\(id=[0-9]{1,4}\) -> [0-9]{1,5}x[0-9]{1,5}$"#]
            var result: [String] = []
            for part in String(decoding: bytes, as: UTF8.self).split(separator: "\n") {
                let line = String(part)
                let message: String
                if line.hasPrefix("[sys_fs] open FAILED:") { message = "Ошибка открытия файла в игре." }
                else if line.count < 150 && patterns.contains(where: { line.range(of: $0, options: .regularExpression) != nil }) { message = line }
                else { continue }
                if !result.contains(message) { result.append(message) }
                if result.count == 16 { break }
            }
            return result
        } catch { return [] }
    }

    private static var chip: String {
        var length = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &length, nil, 0) == 0, length > 0 else { return "arm64" }
        var buffer = [CChar](repeating: 0, count: length)
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &length, nil, 0) == 0 else { return "arm64" }
        return String(cString: buffer)
    }

    func text(in language: InterfaceLanguage) -> String {
        func checked(_ field: String?, _ pattern: String) -> String {
            guard let field, let match = field.range(of: pattern, options: .regularExpression), match == field.startIndex..<field.endIndex else { return language.text("нет данных") }
            return field
        }
        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var rows = [language.format("Отчёт о тесте PS3toApple %@", appVersion), "macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion) · \(Self.chip)",
                    language.text("Код игры: ") + checked(serial, #"[A-Za-z0-9_-]{1,20}"#), language.text("Версия игры: ") + checked(version, #"[0-9]+(?:\.[0-9]+){0,3}"#)]
        if let prxCount, let spuCount { rows.append(language.format("Дополнительные модули PRX: %lld · Отдельные программы SPU: %lld", prxCount, spuCount)) }
        rows += result.components(separatedBy: "\n").map(language.message)
        rows += stages.map { "◆ " + language.message($0) }
        if let counter { rows.append(counter.label(in: language)) }
        rows += diagnostics.map(language.message)
        return rows.joined(separator: "\n") + "\n"
    }
}
