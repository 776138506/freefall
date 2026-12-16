import Foundation

/// Repair TCC records after an ad-hoc replacement changed the app signature.
/// Only Freefall's bundle id is touched; no system setting or other app is
/// modified. The app must quit and reopen before granting fresh permissions.
enum PermissionRepair {
    static let services = ["ScreenCapture", "Accessibility", "Microphone"]
    static let bundleID = "ai.freefall.app"

    typealias Runner = (String) -> (status: Int32, output: String)

    static func reset(run: Runner = runService) -> [String] {
        services.compactMap { service in
            let result = run(service)
            return result.status == 0 ? nil : "\(service): \(result.output)"
        }
    }

    static func runService(_ service: String) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", service, bundleID]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        do {
            try process.run()
            process.waitUntilExit()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return (process.terminationStatus, text.isEmpty ? "tccutil failed" : text)
        } catch {
            return (-1, error.localizedDescription)
        }
    }
}
