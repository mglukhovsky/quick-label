import CoreBluetooth
import Foundation
import IOBluetooth
import Observation
import QuickLabelCore

struct BluetoothPrinterDevice: Identifiable, Equatable {
    let id: String
    let name: String
}

struct BluetoothPrintFailure: LocalizedError {
    let message: String
    let outcomeUncertain: Bool
    let confirmedCopies: Int

    var errorDescription: String? {
        var details = message
        if confirmedCopies > 0 { details += " \(confirmedCopies) copies were confirmed complete." }
        if outcomeUncertain {
            details += " The current label may have printed. Check the printer before retrying; nothing was resent."
        }
        return details
    }
}

private struct PrinterDisconnectRequest: @unchecked Sendable {
    // The blocking IOBluetooth call runs off-main while new operations remain locked out.
    let device: IOBluetoothDevice
    func run() -> IOReturn { device.closeConnection() }
}

@MainActor
@Observable
final class BluetoothPrinter: NSObject,
    @preconcurrency CBCentralManagerDelegate, @preconcurrency IOBluetoothRFCOMMChannelDelegate
{
    enum Outcome {
        case checked(BrotherStatus)
        case printed(Int)
    }

    private enum Operation {
        case check
        case print(BrotherRasterPage, copies: Int, cutMode: LabelCutMode)
    }

    private enum Phase { case opening, initializing, checking, printing }

    private(set) var devices: [BluetoothPrinterDevice] = []
    private(set) var availabilityMessage = "Bluetooth has not been checked."
    private(set) var isBusy = false
    private(set) var activityMessage = ""
    private(set) var lastStatus: BrotherStatus?
    private(set) var lastStatusDeviceID: String?

    private var manager: CBCentralManager?
    private let pairedDevices: () -> [IOBluetoothDevice]?
    private let bluetoothState: (CBCentralManager?) -> CBManagerState
    private var device: IOBluetoothDevice?
    private var channel: IOBluetoothRFCOMMChannel?
    private var operation: Operation?
    private var phase = Phase.opening
    private var decoder = BrotherStatusDecoder()
    private var preflightStatus: BrotherStatus?
    private var pageCompletion = BrotherPageCompletion()
    private var pageCounted = false
    private var confirmedCopies = 0
    private var sentPrintData = false
    private var finishing = false
    private var completion: ((Result<Outcome, BluetoothPrintFailure>) -> Void)?
    private var pendingResult: Result<Outcome, BluetoothPrintFailure>?
    private var deadline: Task<Void, Never>?
    private var statusDelay: Task<Void, Never>?
    private var closeDeadline: Task<Void, Never>?
    private var disconnectNotification: IOBluetoothUserNotification?
    private var isOpeningChannel = false

    var needsConnectionReset: Bool { !isBusy && channel != nil }

    private var outgoing = Data()
    private var outgoingOffset = 0
    private var inFlight: NSMutableData?
    private var onSent: (() -> Void)?

    init(pairedDevices: @escaping () -> [IOBluetoothDevice]? = { IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] },
         bluetoothState: @escaping (CBCentralManager?) -> CBManagerState = { $0?.state ?? .unknown }) {
        self.pairedDevices = pairedDevices
        self.bluetoothState = bluetoothState
        super.init()
    }

    func refresh() {
        guard !isBusy else { return }
        releaseDisconnectedChannel()
        if let manager {
            centralManagerDidUpdateState(manager)
        } else {
            manager = CBCentralManager(delegate: self, queue: .main)
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            guard let paired = pairedDevices() else {
                devices = []
                availabilityMessage = "Could not read paired Bluetooth devices."
                return
            }
            devices = paired.compactMap { device in
                guard let name = device.name, name.hasPrefix("PT-P910BT"),
                      let address = device.addressString else { return nil }
                return BluetoothPrinterDevice(id: address, name: name)
            }.sorted { $0.name < $1.name }
            availabilityMessage = devices.isEmpty
                ? "Pair the PT-P910BT in System Settings > Bluetooth, then refresh."
                : ""
        case .unauthorized:
            devices = []
            availabilityMessage = "Allow Quick Label in System Settings > Privacy & Security > Bluetooth."
        case .poweredOff:
            devices = []
            availabilityMessage = "Turn on Bluetooth in System Settings."
        case .unsupported:
            devices = []
            availabilityMessage = "Bluetooth is not available on this Mac."
        case .resetting, .unknown:
            availabilityMessage = "Waiting for Bluetooth to become ready."
        @unknown default:
            availabilityMessage = "Bluetooth is in an unsupported state."
        }
        if isBusy, central.state != .poweredOn, !finishing {
            fail(availabilityMessage)
        }
    }

    func check(_ device: BluetoothPrinterDevice,
               completion: @escaping (Result<Outcome, BluetoothPrintFailure>) -> Void) {
        start(.check, device: device, completion: completion)
    }

    func printLabel(_ page: BrotherRasterPage, copies: Int, cutMode: LabelCutMode,
                    device: BluetoothPrinterDevice,
                    completion: @escaping (Result<Outcome, BluetoothPrintFailure>) -> Void) {
        guard (1...99).contains(copies) else {
            completion(.failure(BluetoothPrintFailure(
                message: "Choose between 1 and 99 copies.", outcomeUncertain: false, confirmedCopies: 0
            )))
            return
        }
        start(.print(page, copies: copies, cutMode: cutMode), device: device, completion: completion)
    }

    func cancel() {
        guard isBusy, !finishing else { return }
        fail(sentPrintData ? "Stopped sending the job. The printer may continue printing." : "Printer operation canceled.")
    }

    private func start(_ operation: Operation, device selected: BluetoothPrinterDevice,
                       completion: @escaping (Result<Outcome, BluetoothPrintFailure>) -> Void) {
        guard !isBusy else {
            completion(.failure(BluetoothPrintFailure(
                message: "The printer is busy. Wait for the current operation to finish.",
                outcomeUncertain: false, confirmedCopies: 0
            )))
            return
        }
        releaseDisconnectedChannel()
        guard channel == nil, bluetoothState(manager) == .poweredOn else {
            completion(.failure(BluetoothPrintFailure(
                message: channel != nil ? "The previous Bluetooth connection has not finished closing. Use Reset connection, then retry. No job was resent."
                    : "Bluetooth is busy or unavailable. Use Refresh list in the printer menu and try again.",
                outcomeUncertain: false, confirmedCopies: 0
            )))
            return
        }
        self.operation = operation
        self.completion = completion
        closeDeadline?.cancel()
        isBusy = true
        finishing = false
        phase = .opening
        confirmedCopies = 0
        sentPrintData = false
        preflightStatus = nil
        decoder = BrotherStatusDecoder()
        lastStatus = nil
        lastStatusDeviceID = selected.id
        activityMessage = "Connecting to \(selected.name)..."
        guard let paired = pairedDevices(),
              let device = paired.first(where: { $0.addressString == selected.id && $0.name?.hasPrefix("PT-P910BT") == true })
        else {
            fail("The selected printer is no longer paired. Refresh the printer list.")
            return
        }
        self.device = device
        disconnectNotification = device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:)))
        guard disconnectNotification != nil else {
            fail("Could not monitor the printer connection. Use Refresh list in the printer menu and try again.")
            return
        }
        guard let uuid = IOBluetoothSDPUUID(uuid16: 0x1101),
              let service = device.getServiceRecord(for: uuid) else {
            fail("The printer's Bluetooth serial service is unavailable. Use Refresh list in the printer menu, then try again. If it still fails, turn the printer off and on; pair it again in System Settings > Bluetooth only if needed.")
            return
        }
        var channelID: BluetoothRFCOMMChannelID = 0
        guard service.getRFCOMMChannelID(&channelID) == 0, channelID > 0 else {
            fail("The printer's serial service has no RFCOMM channel.")
            return
        }
        armDeadline(seconds: 30, message: "Bluetooth connection timed out. Wake the printer and close P-touch Editor.")
        isOpeningChannel = true
        let result = device.openRFCOMMChannelAsync(&channel, withChannelID: channelID, delegate: self)
        log("Opening RFCOMM channel \(channelID): \(result)")
        if result != 0 {
            isOpeningChannel = false
            if let channel { releaseChannel(channel) }
            fail("Could not open the Bluetooth printer (\(result)).")
        }
    }

    func rfcommChannelOpenComplete(_ opened: IOBluetoothRFCOMMChannel!, status: IOReturn) {
        guard let opened, opened === channel else { return }
        isOpeningChannel = false
        if finishing {
            if status == 0 {
                log("A canceled connection opened late; closing it without sending data.")
                closeCurrentChannel()
            } else {
                releaseChannel(opened)
                deliverResult()
            }
            return
        }
        guard status == 0 else {
            releaseChannel(opened)
            fail("Bluetooth connection failed (\(status)). Wake the printer and close P-touch Editor.")
            return
        }
        guard opened.isOpen() else {
            fail("Bluetooth connection failed (\(status)). Wake the printer and close P-touch Editor.")
            return
        }
        phase = .initializing
        activityMessage = "Initializing printer and checking tape..."
        armDeadline(seconds: 15, message: "The printer did not respond to initialization or the tape check.")
        send(BrotherRasterPage.initialization) { [weak self] in
            guard let self else { return }
            self.statusDelay = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(500)) }
                catch is CancellationError { return }
                catch { self?.fail(error.localizedDescription); return }
                guard let self, !self.finishing else { return }
                self.phase = .checking
                self.send(BrotherRasterPage.statusRequest) { [weak self] in self?.finishPreflightIfReady() }
            }
        }
    }

    private func send(_ data: Data, onSent: @escaping () -> Void) {
        guard !finishing else { return }
        guard self.onSent == nil, inFlight == nil else {
            fail("An unexpected overlapping printer write was prevented.")
            return
        }
        outgoing = data
        outgoingOffset = 0
        self.onSent = onSent
        writeNextChunk()
    }

    private func writeNextChunk() {
        guard !finishing, inFlight == nil, let channel else { return }
        guard outgoingOffset < outgoing.count else {
            outgoing = Data()
            let done = onSent
            onSent = nil
            done?()
            return
        }
        let mtu = Int(channel.getMTU())
        guard mtu > 0 else { fail("The Bluetooth channel has an invalid packet size."); return }
        let end = min(outgoingOffset + min(mtu, 1024), outgoing.count)
        let buffer = NSMutableData(data: outgoing.subdata(in: outgoingOffset..<end))
        inFlight = buffer
        let result = channel.writeAsync(buffer.mutableBytes, length: UInt16(buffer.length), refcon: nil)
        if result != 0 {
            inFlight = nil
            fail("Bluetooth could not accept printer data (\(result)).")
        }
    }

    func rfcommChannelWriteComplete(_ source: IOBluetoothRFCOMMChannel!, refcon: UnsafeMutableRawPointer!,
                                   status: IOReturn) {
        guard source === channel, let inFlight else { return }
        let count = inFlight.length
        self.inFlight = nil
        guard !finishing else { return }
        guard status == 0 else { fail("Bluetooth data transmission failed (\(status))."); return }
        outgoingOffset += count
        // Yield between chunks so status, cancellation and UI events remain responsive.
        DispatchQueue.main.async { [weak self] in self?.writeNextChunk() }
    }

    func rfcommChannelData(_ source: IOBluetoothRFCOMMChannel!, data: UnsafeMutableRawPointer!, length: Int) {
        guard !finishing, source === channel, let data, length > 0 else { return }
        do {
            let statuses = try decoder.append(Data(bytes: data, count: length))
            for status in statuses where !finishing {
                log("Status: type=\(status.type), phase=\(status.phase), width=\(status.widthCode), media=\(status.mediaCode), errors=\(status.error1)/\(status.error2)")
                try status.checkForErrors()
                if phase == .checking, status.type == 0 {
                    preflightStatus = status
                    finishPreflightIfReady()
                } else if phase == .printing {
                    try pageCompletion.accept(status)
                    advanceIfComplete()
                }
            }
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func finishPreflightIfReady() {
        guard !finishing, phase == .checking, onSent == nil, inFlight == nil,
              let status = preflightStatus, let operation else { return }
        do {
            switch operation {
            case .check:
                try status.validateMedia()
                lastStatus = status
                finish(.success(.checked(status)))
            case .print(let page, _, _):
                try status.validateMedia(expected: page.tapeWidth)
                lastStatus = status
                sendPage()
            }
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func sendPage() {
        guard case .print(let page, let copies, let cutMode) = operation else { return }
        do {
            let commands = try page.commands(copyIndex: confirmedCopies, copies: copies, cutMode: cutMode)
            phase = .printing
            pageCompletion = BrotherPageCompletion()
            pageCounted = false
            activityMessage = "Sending label \(confirmedCopies + 1) of \(copies)..."
            armDeadline(seconds: 180, message: "The printer did not acknowledge completion before the deadline.")
            sentPrintData = true
            send(commands.data) { [weak self] in
                guard let self else { return }
                self.pageCompletion.didSubmitPrintCommand()
                self.send(Data([commands.printCommand])) { [weak self] in
                    guard let self else { return }
                    self.pageCompletion.didFinishSending()
                    self.activityMessage = "Printing label \(self.confirmedCopies + 1) of \(copies)..."
                    self.advanceIfComplete()
                }
            }
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func advanceIfComplete() {
        guard !finishing, phase == .printing,
              case .print(_, let copies, _) = operation, pageCompletion.isComplete else { return }
        if !pageCounted {
            pageCounted = true
            confirmedCopies += 1
        }
        if confirmedCopies == copies {
            finish(.success(.printed(confirmedCopies)))
        } else if pageCompletion.canSendNextPage {
            sendPage()
        } else {
            activityMessage = "\(confirmedCopies) of \(copies) printed; waiting for printer readiness..."
        }
    }

    private func armDeadline(seconds: Double, message: String) {
        deadline?.cancel()
        deadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) }
            catch is CancellationError { return }
            catch { self?.fail(error.localizedDescription); return }
            self?.fail(message)
        }
    }

    private func fail(_ message: String) {
        guard isBusy, !finishing else { return }
        finish(.failure(BluetoothPrintFailure(
            message: message, outcomeUncertain: sentPrintData, confirmedCopies: confirmedCopies
        )))
    }

    private func finish(_ result: Result<Outcome, BluetoothPrintFailure>) {
        guard !finishing else { return }
        finishing = true
        deadline?.cancel()
        statusDelay?.cancel()
        onSent = nil
        outgoing = Data()
        pendingResult = result
        switch result {
        case .success: log("Printer operation acknowledged successfully.")
        case .failure(let error): log(error.localizedDescription)
        }
        activityMessage = "Closing printer connection..."
        closeCurrentChannel()
    }

    private func closeCurrentChannel() {
        closeDeadline?.cancel()
        if let channel {
            let result = channel.close()
            if result != 0 { log("Channel close returned \(result).") }
            guard self.channel != nil, pendingResult != nil else { return }
            closeDeadline = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(2)) }
                catch is CancellationError { return }
                catch { self?.log(error.localizedDescription); return }
                guard let self else { return }
                self.releaseDisconnectedChannel()
                if self.channel != nil {
                    self.log("Channel closure is unconfirmed; another connection will not be opened until it closes.")
                }
                self.deliverResult()
            }
        } else {
            disconnectNotification?.unregister()
            disconnectNotification = nil
            device = nil
            deliverResult()
        }
    }

    func rfcommChannelClosed(_ closed: IOBluetoothRFCOMMChannel!) {
        guard closed === channel else { return }
        releaseChannel(closed)
        if finishing {
            deliverResult()
        } else {
            fail("The printer disconnected before the operation finished.")
        }
    }

    private func releaseChannel(_ closed: IOBluetoothRFCOMMChannel) {
        let result = closed.setDelegate(nil)
        if result != 0 { log("Removing the channel delegate returned \(result).") }
        channel = nil
        device = nil
        inFlight = nil
        isOpeningChannel = false
        disconnectNotification?.unregister()
        disconnectNotification = nil
        closeDeadline?.cancel()
    }

    private func releaseDisconnectedChannel() {
        // isOpen() == false also means opening/closing, so it cannot prove a completed close.
        guard finishing, !isOpeningChannel, let channel, let device, !device.isConnected() else { return }
        log("Releasing a stale channel after confirmed device disconnection.")
        releaseChannel(channel)
    }

    @objc private func deviceDisconnected(_ notification: IOBluetoothUserNotification, device disconnected: IOBluetoothDevice) {
        guard notification === disconnectNotification, disconnected === device else { return }
        if finishing {
            releaseDisconnectedChannel()
            if channel == nil { deliverResult() }
        } else {
            fail("The printer disconnected before the operation finished.")
        }
    }

    func resetConnection(completion: @escaping (Result<Void, BluetoothPrintFailure>) -> Void) {
        guard needsConnectionReset, let device else {
            completion(.failure(BluetoothPrintFailure(
                message: "There is no idle connection to reset.", outcomeUncertain: false, confirmedCopies: 0
            )))
            return
        }
        isBusy = true
        activityMessage = "Resetting printer connection..."
        let request = PrinterDisconnectRequest(device: device)
        Task {
            let result = await Task.detached { request.run() }.value
            if result == 0 && !device.isConnected() && !isOpeningChannel {
                if let channel { releaseChannel(channel) }
                isBusy = false
                activityMessage = ""
                completion(.success(()))
            } else {
                isBusy = false
                activityMessage = ""
                completion(.failure(BluetoothPrintFailure(
                    message: "Could not reset the Bluetooth connection (\(result)). Turn the printer off and on, then refresh. No job was resent.",
                    outcomeUncertain: false, confirmedCopies: 0
                )))
            }
        }
    }

    private func deliverResult() {
        guard let result = pendingResult else { return }
        pendingResult = nil
        let callback = completion
        completion = nil
        operation = nil
        isBusy = false
        activityMessage = ""
        callback?(result)
    }

    private func log(_ message: String) {
        NSLog("Quick Label Bluetooth: %@", message)
    }
}
