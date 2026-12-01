import Foundation

@main
struct InterfaceLanguageCheck {
    static func main() throws {
        let defaults = UserDefaults.standard
        let key = InterfaceLanguage.preference
        if CommandLine.arguments.last == "reopen" {
            precondition(InterfaceLanguage.current == .english)
            defaults.set(InterfaceLanguage.current.other.rawValue, forKey: key)
            precondition(InterfaceLanguage.current.text("Сборка") == "Сборка")
            return
        }

        precondition(InterfaceLanguage.current == .russian)
        defaults.set(InterfaceLanguage.english.rawValue, forKey: key)
        let language = InterfaceLanguage.current
        precondition(language.text("Настройки") == "Settings")
        precondition(language.text("Язык интерфейса") == "Interface language")
        precondition(language.text("Язык системы PS3") == "PS3 system language")
        precondition(language.message("Ошибка сборки: Приложение с таким именем уже существует. Выберите другое имя.")
                     == "Build error: An app with this name already exists. Choose a different name.")
        precondition(language.message("Недостаточно места на томе «Игры». Оценка для сборки — 128 МБ, свободно 15 МБ.")
                     == "Insufficient space on “Игры”. The build needs about 128 MB; 15 MB is available.")
        var report = TestReport(serial: "SIGN00001", version: "01.00", prxCount: 2, spuCount: 1)
        report.record("◆ Компиляция для Apple Silicon")
        report.record("◇ 2/5")
        report.result = "Сборка завершилась ошибкой (код 7)."
        let english = report.text(in: language)
        precondition(english.contains("Files compiled: 2 of 5") && english.contains("Compiling for Apple silicon"))
        precondition(english.contains("Build failed (exit code 7).") && english.contains("Game ID: SIGN00001"))
        precondition(english.range(of: #"[А-Яа-яЁё]"#, options: .regularExpression) == nil)
        precondition(report.text(in: .russian).contains("Скомпилировано файлов: 2 из 5"))
        precondition(LaunchOptions.environment(for: nil)["PS3_LANG"] == nil)
        precondition(InterfaceLanguage.english.text(Option.videoMode.title) == "PS3 video mode")
        precondition(LaunchOptions.environment(for: nil)["PS3TOAPPLE_VIDEO_MODE"] == nil)
        try LaunchOptions.set(.videoMode, 1, game: "video-mode-fixture")
        precondition(LaunchOptions.environment(for: "video-mode-fixture")["PS3TOAPPLE_VIDEO_MODE"] == "480p")
        try LaunchOptions.reset(game: "video-mode-fixture")
        precondition(LaunchOptions.environment(for: "video-mode-fixture")["PS3TOAPPLE_VIDEO_MODE"] == nil)

        defaults.synchronize()
    }
}
