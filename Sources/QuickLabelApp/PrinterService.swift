import AppKit
import Foundation

enum PrinterConnection: String {
    case usb = "USB"
    case bluetooth = "Bluetooth"
}

struct PrinterQueue: Identifiable, Equatable, Sendable {
    let name: String
    let uri: String?

    var id: String { "\(name)|\(uri ?? "")" }
    var displayName: String {
        guard let connection else { return name }
        return "\(connection.rawValue): \(name)"
    }

    var isPTP910BT: Bool {
        (name + (uri ?? "")).lowercased().filter { $0.isLetter || $0.isNumber }.contains("ptp910bt")
    }

    var connection: PrinterConnection? {
        guard let uri else { return nil }
        let normalized = uri.lowercased()
        if normalized.hasPrefix("usb:") { return .usb }
        if normalized.hasPrefix("bluetooth:") { return .bluetooth }
        return nil
    }
}

enum PrinterChoice: Identifiable, Equatable {
    case queue(PrinterQueue)
    case bluetooth(BluetoothPrinterDevice)

    var id: String {
        switch self {
        case .queue(let queue): "queue:\(queue.id)"
        case .bluetooth(let device): "bluetooth:\(device.id)"
        }
    }

    var displayName: String {
        switch self {
        case .queue(let queue): queue.displayName
        case .bluetooth(let device): "Bluetooth: \(device.name)"
        }
    }
}

enum PrinterService {
    enum DiscoveryError: LocalizedError {
        case commandFailed(String)

        var errorDescription: String? {
            switch self {
            case .commandFailed(let details):
                "Could not read the macOS printer list. \(details)"
            }
        }
    }

    static func discover() throws -> [PrinterQueue] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/lpstat")
        process.arguments = ["-v"]
        process.environment = ProcessInfo.processInfo.environment.merging(["LC_ALL": "C"]) { _, new in new }

        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors

        do {
            try process.run()
        } catch {
            throw DiscoveryError.commandFailed(error.localizedDescription)
        }

        let standardOutput = output.fileHandleForReading.readDataToEndOfFile()
        let standardError = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let details = String(data: standardError, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let message = details.flatMap { $0.isEmpty ? nil : $0 }
                ?? "lpstat exited with status \(process.terminationStatus)."
            throw DiscoveryError.commandFailed(message)
        }

        let lines = String(decoding: standardOutput, as: UTF8.self).split(whereSeparator: \.isNewline)
        return lines.compactMap { line in
            let prefix = "device for "
            guard line.hasPrefix(prefix), let separator = line.firstIndex(of: ":") else { return nil }
            let nameStart = line.index(line.startIndex, offsetBy: prefix.count)
            let name = String(line[nameStart..<separator]).trimmingCharacters(in: .whitespaces)
            let uri = String(line[line.index(after: separator)...]).trimmingCharacters(in: .whitespaces)
            return PrinterQueue(name: name, uri: uri.isEmpty ? nil : uri)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

}
