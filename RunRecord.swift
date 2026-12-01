import Foundation

struct RunRecord: Codable {
    let id: UUID
    let started: Date
    var buildStamp: String?
    var ended: Date?
    var exitCode: Int32?
    var signal: Bool?
    var error: String?
    var pid: Int32?

    static func root(_ bundleID: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(bundleID)
    }
    static func latest(in root: URL) -> UUID? {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("LatestRun.json")) else { return nil }
        return try? JSONDecoder().decode(UUID.self, from: data)
    }
    static func folder(_ id: UUID, in root: URL) -> URL {
        root.appendingPathComponent("Runs").appendingPathComponent(id.uuidString)
    }
    func write(in dir: URL) throws {
        try JSONEncoder().encode(self).write(to: dir.appendingPathComponent("run.json"), options: .atomic)
    }
}
