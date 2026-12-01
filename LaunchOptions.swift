import Foundation

enum Option: Int, CaseIterable {
    case fullscreen, size, aa, fps, sound, keyboard, language, videoMode

    var title: String {
        switch self {
        case .fullscreen: return "Полный экран"
        case .size: return "Размер окна"
        case .aa: return "Сглаживание"
        case .fps: return "Счётчик FPS"
        case .sound: return "Звук игры"
        case .keyboard: return "Клавиатура вместо геймпада"
        case .videoMode: return "Видеорежим PS3"
        case .language: return "Язык системы PS3"
        }
    }
    var choices: [String] {
        switch self {
        case .size: return ["По игре", "960 × 540", "1280 × 720", "1920 × 1080"]
        case .videoMode: return ["По игре", "480p (16:9)"]
        case .aa: return ["Выкл.", "FXAA", "SMAA"]
        case .language: return ["Как на Mac", "Русский", "English", "日本語", "Français", "Deutsch"]
        default: return ["Выкл.", "Вкл."]
        }
    }
    var key: String {
        switch self {
        case .fullscreen: return "fullscreen"
        case .size: return "size"
        case .aa: return "aa"
        case .fps: return "fps"
        case .sound: return "sound"
        case .keyboard: return "keyboard"
        case .videoMode: return "videoMode"
        case .language: return "language"
        }
    }
    var standard: Int { self == .sound || self == .keyboard ? 1 : 0 }
}

struct LaunchOptions {
    private static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PS3toApple/LaunchOptions.json")
    private static var profiles = (try? Data(contentsOf: file)).flatMap {
        try? JSONDecoder().decode([String: [String: Int]].self, from: $0)
    } ?? [:]

    static func value(_ option: Option, game: String?) -> Int {
        let local = game.flatMap { profiles[$0]?[option.key] }
        let result = local ?? profiles["default"]?[option.key] ?? option.standard
        return option.choices.indices.contains(result) ? result : option.standard
    }
    private static func save(_ updated: [String: [String: Int]]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: file, options: .atomic)
        profiles = updated
    }
    static func set(_ option: Option, _ value: Int, game: String?) throws {
        guard option.choices.indices.contains(value) else { return }
        var updated = profiles
        updated[game ?? "default", default: [:]][option.key] = value
        try save(updated)
    }
    static func reset(game: String?) throws {
        var updated = profiles
        updated.removeValue(forKey: game ?? "default")
        try save(updated)
    }
    static func environment(for game: String?) -> [String: String] {
        func v(_ o: Option) -> Int { value(o, game: game) }
        var env = ["PS3RECOMP_FULLSCREEN": String(v(.fullscreen)), "PS3RECOMP_METAL_FPS": String(v(.fps)),
                   "PS3_AA": ["off","fxaa","smaa"][v(.aa)]]
        if v(.videoMode) == 1 { env["PS3TOAPPLE_VIDEO_MODE"] = "480p" }
        if v(.size) > 0 { env["PS3RECOMP_METAL_WINDOW"] = ["","960x540","1280x720","1920x1080"][v(.size)] }
        if v(.keyboard) == 0 { env["PAD_NO_KEYBOARD"] = "1" }
        if v(.sound) == 0 { env["PS3_NO_AUDIO"] = "1" }
        if v(.language) > 0 { env["PS3_LANG"] = ["","ru","en","ja","fr","de"][v(.language)] }
        return env
    }
}
