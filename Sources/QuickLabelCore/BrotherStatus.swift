import Foundation

public struct BrotherStatus: Equatable, Sendable {
    public let type: UInt8
    public let phase: UInt8
    public let mediaCode: UInt8
    public let widthCode: UInt8
    public let error1: UInt8
    public let error2: UInt8
    public let extendedError: UInt8
    public var tapeWidth: TapeWidth? { TapeWidth(printerCode: widthCode) }

    public init(packet: Data) throws {
        let bytes = [UInt8](packet)
        guard bytes.count == 32, Array(bytes.prefix(5)) == [0x80, 0x20, 0x42, 0x30, 0x78] else {
            throw BrotherPrinterError("Received an invalid PT-P910BT status packet.")
        }
        type = bytes[18]
        phase = bytes[19]
        mediaCode = bytes[11]
        widthCode = bytes[10]
        error1 = bytes[8]
        error2 = bytes[9]
        extendedError = bytes[7]
    }

    public func checkForErrors() throws {
        var messages: [String] = []
        let flags1: [(UInt8, String)] = [
            (0x01, "No tape is loaded"), (0x02, "The tape has run out"),
            (0x04, "The cutter is jammed"), (0x08, "The battery is weak")
        ]
        let flags2: [(UInt8, String)] = [
            (0x01, "The loaded tape does not match the job"),
            (0x02, "The expansion buffer is full"), (0x04, "Printer communication error"),
            (0x08, "The communication buffer is full"), (0x10, "The cover is open"),
            (0x20, "The printer is overheating"), (0x40, "Media detection failed"),
            (0x80, "Printer system error")
        ]
        for (flag, message) in flags1 where error1 & flag != 0 { messages.append(message) }
        for (flag, message) in flags2 where error2 & flag != 0 { messages.append(message) }
        if error1 & 0xF0 != 0 { messages.append(String(format: "Printer error 0x%02X", error1)) }
        if extendedError != 0 {
            messages.append(extendedError == 0x21 ? "Incompatible tape" : String(format: "Extended printer error 0x%02X", extendedError))
        }
        if type == 4 { messages.append("The printer was turned off") }
        if type == 2, messages.isEmpty { messages.append("The printer reported an unspecified error") }
        guard messages.isEmpty else { throw BrotherPrinterError(messages.joined(separator: ". ") + ".") }
    }

    public func validateMedia(expected: TapeWidth? = nil) throws {
        try checkForErrors()
        guard type == 0, phase == 0 else {
            throw BrotherPrinterError("The printer is not idle. Wait for its current job to finish.")
        }
        guard let tapeWidth, mediaCode != 0 else {
            throw BrotherPrinterError("The printer did not detect a supported tape cassette. Reseat the tape and close the cover.")
        }
        guard mediaCode == 1 else {
            throw BrotherPrinterError("Direct printing currently supports laminated TZe tape only.")
        }
        if let expected, tapeWidth != expected {
            throw BrotherPrinterError("Tape mismatch: the label needs \(expected.title), but the printer reports \(tapeWidth.title).")
        }
    }
}

public struct BrotherStatusDecoder {
    private var buffer = Data()
    public init() {}

    public mutating func append(_ data: Data) throws -> [BrotherStatus] {
        buffer.append(data)
        var statuses: [BrotherStatus] = []
        while buffer.count >= 32 {
            let status = try BrotherStatus(packet: Data(buffer.prefix(32)))
            buffer.removeFirst(32)
            statuses.append(status)
        }
        return statuses
    }
}

public struct BrotherPageCompletion {
    private var commandIssued = false
    private var transmissionFinished = false
    private var printingSeen = false
    private var completionReceived = false
    private var readyReceived = false

    public init() {}
    public mutating func didSubmitPrintCommand() { commandIssued = true }
    public mutating func didFinishSending() { transmissionFinished = true }
    public var isComplete: Bool { transmissionFinished && completionReceived }
    public var canSendNextPage: Bool { isComplete && readyReceived }

    public mutating func accept(_ status: BrotherStatus) throws {
        // An error takes precedence even if it accompanies a completion status.
        try status.checkForErrors()
        guard commandIssued else { return }
        if status.type == 6, status.phase == 1 { printingSeen = true }
        if status.type == 1, printingSeen { completionReceived = true }
        if status.type == 6, status.phase == 0, completionReceived { readyReceived = true }
    }
}
