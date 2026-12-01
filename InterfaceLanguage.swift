import Foundation

enum InterfaceLanguage: String {
    case russian = "ru"
    case english = "en"

    static let preference = "interfaceLanguage"
    static var current: Self {
        UserDefaults.standard.string(forKey: preference).flatMap(Self.init(rawValue:)) ?? .russian
    }
    var name: String { self == .russian ? "Русский" : "English" }
    var other: Self { self == .russian ? .english : .russian }
    var locale: Locale { Locale(identifier: rawValue) }

    private static let englishBundle = Bundle.main.url(forResource: "en", withExtension: "lproj").flatMap(Bundle.init(url:))

    func text(_ key: String) -> String {
        guard self == .english else { return key }
        return Self.englishBundle?.localizedString(forKey: key, value: key, table: nil) ?? key
    }

    func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: text(key), locale: locale, arguments: arguments)
    }

    // Build events and older saved reports use Russian identifiers. Translate at presentation time
    // so the parser, filesystem names and user-provided filenames stay unchanged.
    func message(_ line: String) -> String {
        guard self == .english else { return line }
        let translated = text(line)
        if translated != line { return translated }
        let errorPrefix = "Ошибка сборки: "
        if line.hasPrefix(errorPrefix) {
            return text(errorPrefix) + message(String(line.dropFirst(errorPrefix.count)))
        }
        let prefixes = ["Последний запуск · ", "Предыдущая версия · журнал от ", "Ошибка запуска · ",
                        "Непереведённые инструкции PPU · ", "Процесс прерван сигналом ", "Ошибка · код завершения ",
                        "Версия сборщика игры: ", "непереведённых инструкций PPU — ", "Код ошибки инструмента: ",
                        "В папке игры есть ссылка или специальный файл: "]
        if let prefix = prefixes.first(where: { line.hasPrefix($0) }) {
            return text(prefix) + line.dropFirst(prefix.count)
        }
        if let match = line.wholeMatch(of: #/^Сборка завершилась ошибкой \(код (-?[0-9]+)\)\.$/#) {
            return format("Сборка завершилась ошибкой (код %@).", String(match.1))
        }
        if let match = line.wholeMatch(of: #/^Недостаточно места на томе «(.+)»\. Оценка для сборки — ([0-9]+) МБ, свободно ([0-9]+) МБ\.$/#) {
            return format("Недостаточно места на томе «%@». Оценка для сборки — %@ МБ, свободно %@ МБ.",
                          String(match.1), String(match.2), String(match.3))
        }
        return line
    }
}
