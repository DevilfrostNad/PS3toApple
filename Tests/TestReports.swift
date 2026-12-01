import Foundation

@main
struct TestReports {
    static func main() throws {
        let privatePath = "/Users/Private Person/Library/Application Support/hidden"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let boot = "[ppu] loaded 4 PT_LOAD segments, entry OPD 0x10000000"
        let fs = "[sys_fs] open FAILED: " + privatePath
        let video = "[cellVideoOut] GetResolution(id=2) -> 1280x720"
        let raw = [boot, fs, fs, String(repeating: "x", count: 80000), video, video + privatePath, "secret from guest"]
        try raw.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        let lines = TestReport.runtimeMessages(file)
        precondition(lines == [boot, "Ошибка открытия файла в игре.", video])
        var report = TestReport(serial: privatePath, version: "01.00", prxCount: 2, spuCount: 1)
        for line in ["◆ Компиляция для Apple Silicon", "◆ " + privatePath, "◇ 2/5", "◇ 6/5", "fatal error: " + privatePath] {
            report.record(line)
        }
        report.diagnostics += lines
        let text = report.text(in: .russian)
        precondition(report.stages == ["Компиляция для Apple Silicon"])
        precondition(text.contains("2 из 5") && text.contains("01.00") && text.contains("критической"))
        precondition(!text.contains("Private Person") && !text.contains("secret from guest"))
        print("PASS: stages, file counters, bounded runtime log excerpts, private-path filtering.")
    }
}
