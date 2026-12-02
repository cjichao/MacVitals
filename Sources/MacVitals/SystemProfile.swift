import Foundation

enum SystemProfile {
    enum Section: String {
        case hardware = "SPHardwareDataType"
        case memory = "SPMemoryDataType"
    }

    enum Detail: String {
        case basic, full
    }

    static func records(in section: Section, detail: Detail) -> [[String: Any]] {
        let tool = Process()
        let output = Pipe()
        tool.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        tool.arguments = [section.rawValue, "-json", "-detailLevel", detail.rawValue]
        tool.standardOutput = output
        tool.standardError = FileHandle.nullDevice

        do {
            try tool.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            tool.waitUntilExit()
            guard tool.terminationStatus == 0,
                  let profile = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
            return profile[section.rawValue] as? [[String: Any]] ?? []
        } catch {
            return []
        }
    }
}
