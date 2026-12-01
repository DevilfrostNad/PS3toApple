import AppKit
import SwiftUI

struct Game: Identifiable, Codable, Equatable {
    var path: String
    var bookmark: Data?
    var bundleID: String
    var title: String
    var id: String { path }
    var url: URL { URL(fileURLWithPath: path) }
    var isDemo: Bool { bundleID == "local.ps3toapple.gca51e0be686d1c52799f09c0" }
    static let demo = Game(path: "", bundleID: "local.ps3toapple.gca51e0be686d1c52799f09c0", title: "Basic Water")
    var installed: Bool { !path.isEmpty && FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/MacOS/Game").path) }
    static func read(_ url: URL) -> Game? {
        let u = url.standardizedFileURL.resolvingSymlinksInPath()
        guard u.pathExtension.lowercased() == "app", let bundle = Bundle(url: u),
              let id = bundle.bundleIdentifier, id.hasPrefix("local.ps3toapple.g"), !id.contains("/"),
              let resource = bundle.resourceURL, FileManager.default.fileExists(atPath: resource.appendingPathComponent("Build.json").path),
              FileManager.default.isExecutableFile(atPath: u.appendingPathComponent("Contents/MacOS/Game").path)
        else { return nil }
        return Game(path: u.path, bookmark: try? u.bookmarkData(options: [.minimalBookmark], includingResourceValuesForKeys: nil, relativeTo: nil),
                    bundleID: id, title: u.deletingPathExtension().lastPathComponent)
    }
    private static let imageCache = NSCache<NSURL, NSImage>()
    private static func cachedImage(_ url: URL) -> NSImage? {
        if let image = imageCache.object(forKey: url as NSURL) { return image }
        guard let image = NSImage(contentsOf: url) else { return nil }
        imageCache.countLimit = 32
        imageCache.setObject(image, forKey: url as NSURL)
        return image
    }
    func artwork(background: Bool) -> NSImage? {
        if isDemo {
            return Bundle.main.url(forResource: "BasicWater", withExtension: "jpg").flatMap(Self.cachedImage)
        }
        let root = url.appendingPathComponent("Contents/Resources/Disc/PS3_GAME")
        for file in background ? ["PIC1.PNG", "PIC0.PNG", "ICON0.PNG"] : ["ICON0.PNG", "PIC1.PNG"] {
            if let image = Self.cachedImage(root.appendingPathComponent(file)) { return image }
        }
        return nil
    }
}

@MainActor
final class Library: ObservableObject {
    @Published private(set) var games: [Game] = []
    @Published var index = 0 { didSet { if items.indices.contains(index) { storage.set(items[index].id, forKey: "library.selection") } } }
    @Published var error: String?
    private let storage = UserDefaults.standard
    var items: [Game] { games.contains(where: \.isDemo) ? games : games + [.demo] }
    var selected: Game { items.indices.contains(index) ? items[index] : items[0] }

    init() {
        let previous = storage.string(forKey: "library.selection")
        let existing = storage.data(forKey: "library.v2").flatMap { try? JSONDecoder().decode([Game].self, from: $0) } ?? []
        games = existing.map { game in
            if let current = Game.read(game.url), current.bundleID == game.bundleID { return current }
            var stale = false
            if let bookmark = game.bookmark, let moved = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale),
               let current = Game.read(moved) { return current }
            return game
        }
        // Migrate the first release's adjacent example on first use.
        if storage.object(forKey: "library.v2") == nil, let nearby = Game.read(Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Basic Water.app")), nearby.isDemo { games.append(nearby) }
        index = items.firstIndex(where: { $0.id == previous }) ?? 0
        persist()
    }
    private func persist() { if let data = try? JSONEncoder().encode(games) { storage.set(data, forKey: "library.v2") } }
    func add(_ url: URL) {
        guard let game = Game.read(url) else { error = "Выберите приложение игры, собранное в PS3toApple."; return }
        if let n = games.firstIndex(where: { $0.path == game.path || ($0.bundleID == game.bundleID && !$0.installed) }) {
            games[n] = game; index = n
        } else { games.append(game); index = games.count - 1 }
        persist()
    }
    func importGame() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.prompt = InterfaceLanguage.current.text("Добавить")
        panel.message = InterfaceLanguage.current.text("Выберите собранную игру PS3toApple.")
        if panel.runModal() == .OK, let url = panel.url { add(url) }
    }
    func remove() {
        guard games.indices.contains(index) else { return }
        games.remove(at: index)
        index = min(index, items.count - 1)
        persist()
    }
    func play() {
        let game = selected
        guard game.installed else { error = "Приложение перемещено. Добавьте его из новой папки."; return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        cfg.environment = LaunchOptions.environment(for: game.bundleID)
        NSWorkspace.shared.openApplication(at: game.url, configuration: cfg) { _, e in
            if let e {
                Task { @MainActor in
                    self.error = e.localizedDescription
                    let record = RunRecord(id: UUID(), started: Date(), ended: Date(), error: e.localizedDescription)
                    let root = RunRecord.root(game.bundleID)
                    let dir = RunRecord.folder(record.id, in: root)
                    do {
                        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                        try record.write(in: dir)
                        try JSONEncoder().encode(record.id).write(to: root.appendingPathComponent("LatestRun.json"), options: .atomic)
                    } catch { self.error = e.localizedDescription + "\n" + error.localizedDescription }
                }
            }
        }
    }
}
