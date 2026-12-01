import CoreBluetooth
import IOBluetooth
import QuickLabelCore
import SwiftUI
import Testing
@testable import QuickLabelApp

@MainActor
struct BluetoothPrinterTests {
    private let selection = BluetoothPrinterDevice(id: "test-printer", name: "PT-P910BT test")

    @Test
    func compactSettingsStayCenteredDuringPrinterConnection() throws {
        _ = NSApplication.shared
        let defaults = UserDefaults.standard
        let originalArguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = originalArguments
        arguments["labelDraft"] = try JSONEncoder().encode(LabelDraft())
        arguments["savedPresets"] = Data("[]".utf8)
        arguments["recentLabels"] = Data("[]".utf8)
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(originalArguments, forName: UserDefaults.argumentDomain) }
        let device = TestPrinterDevice()
        let printer = makePrinter(device)
        // A pending mock connection prevents the view from starting real printer discovery.
        printer.check(selection) { _ in }
        try #require(printer.isBusy)
        defer { printer.rfcommChannelOpenComplete(device.currentChannel, status: -1) }
        let hosting = NSHostingView(rootView: ContentView().environment(printer))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 850, height: 660),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        defer { window.close() }
        hosting.appearance = NSAppearance(named: .aqua)
        func descendants(_ view: NSView) -> [NSView] {
            view.subviews.flatMap { [$0] + descendants($0) }
        }
        for width in [850.0, 1100.0] {
            window.setContentSize(NSSize(width: width, height: 660))
            hosting.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let split = try #require(descendants(hosting).compactMap { $0 as? NSSplitView }.first)
            let detail = try #require(split.arrangedSubviews.last)
            // The detail view can extend behind the sidebar, outside its safe area.
            let frame = hosting.convert(detail.safeAreaRect, from: detail)
            let bitmap = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
            let scale = CGFloat(bitmap.pixelsWide) / hosting.bounds.width
            try #require(frame.width > 40)
            var dividerColumns: [Int] = []
            // Find the continuous divider in the settings row, not the shorter control borders.
            for x in Int((frame.minX + 20) * scale)..<Int((frame.maxX - 20) * scale) {
                var longest = 0
                var current = 0
                for y in Int(Double(bitmap.pixelsHigh) * 0.7)..<Int(Double(bitmap.pixelsHigh) * 0.92) {
                    let color = try #require(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                    if max(color.redComponent, color.greenComponent, color.blueComponent) < 0.95 {
                        current += 1
                        longest = max(longest, current)
                    } else {
                        current = 0
                    }
                }
                if CGFloat(longest) > 100 * scale { dividerColumns.append(x) }
            }
            #expect(!dividerColumns.isEmpty)
            for x in dividerColumns {
                #expect(abs(CGFloat(x) / scale - frame.midX) <= 1)
            }
        }
    }

    @Test(arguments: [true, false])
    func failedOpenReleasesChannelAndAllowsAnotherAttempt(synchronous: Bool) {
        let device = TestPrinterDevice()
        device.openResult = synchronous ? -1 : 0
        let printer = makePrinter(device)
        var failures: [BluetoothPrintFailure] = []
        printer.check(selection) { if case .failure(let error) = $0 { failures.append(error) } }
        let first = device.currentChannel
        printer.rfcommChannelOpenComplete(first, status: -1)
        #expect(!printer.isBusy)
        #expect(!printer.needsConnectionReset)
        #expect(failures.count == 1)

        device.openResult = 0
        printer.check(selection) { if case .failure(let error) = $0 { failures.append(error) } }
        #expect(device.openCount == 2)
        #expect(printer.isBusy)
        printer.rfcommChannelOpenComplete(first, status: -1)
        #expect(printer.isBusy)
        #expect(failures.count == 1)
        printer.rfcommChannelOpenComplete(device.currentChannel, status: -1)
        #expect(failures.count == 2)
    }

    @Test
    func busyOperationIsNotReportedAsAnUnclosedConnection() {
        let device = TestPrinterDevice()
        let printer = makePrinter(device)
        printer.check(selection) { _ in }
        var failure: BluetoothPrintFailure?
        printer.check(selection) { if case .failure(let error) = $0 { failure = error } }
        #expect(failure?.message.contains("printer is busy") == true)
        #expect(device.openCount == 1)
        printer.rfcommChannelOpenComplete(device.currentChannel, status: -1)
    }

    @Test
    func canceledOpenClosesAgainIfItSucceedsLateWithoutSendingAnything() {
        let device = TestPrinterDevice()
        let printer = makePrinter(device)
        var completions = 0
        printer.check(selection) { _ in completions += 1 }
        let channel = device.currentChannel
        printer.cancel()
        #expect(channel.closeCount == 1)
        #expect(completions == 0)
        device.disconnect()
        #expect(printer.isBusy)
        device.connected = true
        printer.rfcommChannelOpenComplete(channel, status: 0)
        #expect(channel.closeCount == 2)
        #expect(channel.writes.isEmpty)
        printer.rfcommChannelClosed(channel)
        #expect(completions == 1)
        #expect(!printer.isBusy)
        #expect(!printer.needsConnectionReset)
    }

    @Test
    func deviceDisconnectRecoversWhenChannelCloseCallbackIsMissing() {
        let device = TestPrinterDevice()
        let printer = makePrinter(device)
        var completions = 0
        printer.check(selection) { _ in completions += 1 }
        let channel = device.currentChannel
        printer.rfcommChannelOpenComplete(channel, status: 0)
        #expect(channel.writes.count == 1)
        printer.cancel()
        #expect(printer.isBusy)
        device.disconnect()
        #expect(!printer.isBusy)
        #expect(!printer.needsConnectionReset)
        #expect(completions == 1)
        printer.check(selection) { _ in }
        #expect(device.openCount == 2)
        printer.rfcommChannelWriteComplete(channel, refcon: nil, status: 0)
        printer.rfcommChannelClosed(channel)
        #expect(printer.isBusy)
        #expect(device.currentChannel.writes.isEmpty)
        printer.rfcommChannelOpenComplete(device.currentChannel, status: -1)
    }

    @Test(arguments: [true, false])
    func unconfirmedCloseBlocksReconnectUntilExplicitReset(resetFailsFirst: Bool) async throws {
        let device = TestPrinterDevice()
        let printer = makePrinter(device)
        var completions = 0
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            printer.check(selection) { _ in
                completions += 1
                continuation.resume()
            }
            printer.rfcommChannelOpenComplete(device.currentChannel, status: 0)
            printer.cancel()
        }
        let channel = device.currentChannel
        #expect(!channel.isOpen())
        #expect(completions == 1)
        #expect(!printer.isBusy)
        #expect(printer.needsConnectionReset)
        printer.check(selection) { _ in }
        #expect(device.openCount == 1)
        if resetFailsFirst {
            device.closeResult = -1
            let failedReset = await withCheckedContinuation { continuation in
                printer.resetConnection { continuation.resume(returning: $0) }
            }
            if case .success = failedReset { Issue.record("An unsuccessful disconnect must not report reset success.") }
            #expect(printer.needsConnectionReset)
            #expect(!printer.isBusy)
            printer.check(selection) { _ in }
            #expect(device.openCount == 1)
            device.closeResult = 0
        }
        let result = await withCheckedContinuation { continuation in
            printer.resetConnection { continuation.resume(returning: $0) }
        }
        try result.get()
        #expect(!printer.needsConnectionReset)
        #expect(device.disconnectCount == (resetFailsFirst ? 2 : 1))
        #expect(channel.writes.count == 1)
        printer.check(selection) { _ in }
        #expect(device.openCount == 2)
        printer.rfcommChannelOpenComplete(device.currentChannel, status: -1)
    }

    private func makePrinter(_ device: TestPrinterDevice) -> BluetoothPrinter {
        BluetoothPrinter(pairedDevices: { [device] }, bluetoothState: { _ in .poweredOn })
    }
}

private final class TestPrinterNotification: IOBluetoothUserNotification {
    override func unregister() {}
}

private final class TestPrinterService: IOBluetoothSDPServiceRecord {
    override func getRFCOMMChannelID(_ channelID: UnsafeMutablePointer<BluetoothRFCOMMChannelID>!) -> IOReturn {
        channelID.pointee = 2
        return 0
    }
}

private final class TestPrinterDevice: IOBluetoothDevice {
    var currentChannel = TestPrinterChannel()
    var connected = true
    var openCount = 0
    var openResult: IOReturn = 0
    var closeResult: IOReturn = 0
    var disconnectCount = 0
    private var notification = TestPrinterNotification()
    private weak var observer: NSObject?
    private var disconnectSelector: Selector?

    override var name: String! { "PT-P910BT test" }
    override var addressString: String! { "test-printer" }
    override func isConnected() -> Bool { connected }
    override func getServiceRecord(for uuid: IOBluetoothSDPUUID!) -> IOBluetoothSDPServiceRecord! {
        TestPrinterService()
    }
    override func register(forDisconnectNotification observer: Any!, selector: Selector!) -> IOBluetoothUserNotification! {
        self.observer = observer as? NSObject
        disconnectSelector = selector
        notification = TestPrinterNotification()
        return notification
    }
    override func openRFCOMMChannelAsync(_ output: AutoreleasingUnsafeMutablePointer<IOBluetoothRFCOMMChannel?>!,
                                        withChannelID channelID: BluetoothRFCOMMChannelID, delegate: Any!) -> IOReturn {
        openCount += 1
        currentChannel = TestPrinterChannel()
        connected = true
        output.pointee = currentChannel
        return openResult
    }
    override func closeConnection() -> IOReturn {
        disconnectCount += 1
        if closeResult == 0 { connected = false }
        return closeResult
    }
    func disconnect() {
        connected = false
        if let disconnectSelector {
            observer?.perform(disconnectSelector, with: notification, with: self)
        }
    }
}

private final class TestPrinterChannel: IOBluetoothRFCOMMChannel {
    var closeCount = 0
    var writes: [Data] = []
    private var open = true
    override func isOpen() -> Bool { open }
    override func getMTU() -> BluetoothRFCOMMMTU { 1024 }
    override func setDelegate(_ delegate: Any!) -> IOReturn { 0 }
    override func close() -> IOReturn {
        closeCount += 1
        open = false
        return 0
    }
    override func writeAsync(_ data: UnsafeMutableRawPointer!, length: UInt16,
                             refcon: UnsafeMutableRawPointer!) -> IOReturn {
        writes.append(Data(bytes: data, count: Int(length)))
        return 0
    }
}
