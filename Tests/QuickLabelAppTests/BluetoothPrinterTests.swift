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
    func editorPanelsStayWithinWindowDuringConnectionAndErrors() async throws {
        _ = NSApplication.shared
        let defaults = UserDefaults.standard
        let originalArguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = originalArguments
        arguments["labelDraft"] = try JSONEncoder().encode(LabelDraft())
        arguments["savedPresets"] = Data("[]".utf8)
        struct RecentFixture: Encodable {
            let id = UUID()
            let title: String
            let draft = LabelDraft()
        }
        arguments["recentLabels"] = try JSONEncoder().encode((1...40).map { RecentFixture(title: "Recent \($0)") })
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(originalArguments, forName: UserDefaults.argumentDomain) }
        let device = TestPrinterDevice()
        let printer = makePrinter(device)
        // A pending mock connection prevents the view from starting real printer discovery.
        printer.check(selection) { _ in }
        try #require(printer.isBusy)
        defer { printer.rfcommChannelOpenComplete(device.currentChannel, status: -1) }
        let hosting = NSHostingView(rootView: ContentView().environment(printer).id("converter"))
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
            let fields = descendants(hosting).compactMap { $0 as? NSTextField }
            let defaultSize = try #require(fields.first { $0.placeholderString == "Default font size" })
            let lineSpacing = try #require(fields.first { $0.placeholderString == "Auto" })
            let letterSpacing = try #require(fields.first { $0.placeholderString == "Letter spacing" })
            let lineFrame = hosting.convert(lineSpacing.bounds, from: lineSpacing)
            let letterFrame = hosting.convert(letterSpacing.bounds, from: letterSpacing)
            #expect(lineFrame.minY == letterFrame.minY)
            #expect(lineFrame.maxX < letterFrame.minX)
            #expect(letterFrame.maxX < frame.midX)
            #expect(hosting.convert(defaultSize.bounds, from: defaultSize).minY < lineFrame.minY)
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

            if width == 850 {
                let scroll = try #require(descendants(hosting).compactMap { $0 as? NSScrollView }.first {
                    let rect = hosting.convert($0.bounds, from: $0)
                    return rect.width > 100 && rect.maxX <= frame.minX + 1
                })
                let scrollFrame = hosting.convert(scroll.bounds, from: scroll)
                let footer = CGRect(x: scrollFrame.minX + 12, y: scrollFrame.maxY + 12,
                                    width: scrollFrame.width - 24, height: hosting.bounds.height - scrollFrame.maxY - 24)
                try #require(footer.height > 100)
                let footerBefore = try croppedPixels(bitmap, rect: footer, scale: scale)
                let document = try #require(scroll.documentView)
                try #require(document.bounds.height > scroll.contentView.bounds.height)
                let beforeScroll = scroll.contentView.bounds.origin
                scroll.contentView.scroll(to: CGPoint(x: 0, y: document.bounds.height - scroll.contentView.bounds.height))
                scroll.reflectScrolledClipView(scroll.contentView)
                hosting.layoutSubtreeIfNeeded()
                let afterBitmap = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
                hosting.cacheDisplay(in: hosting.bounds, to: afterBitmap)
                #expect(scroll.contentView.bounds.origin != beforeScroll)
                #expect(try croppedPixels(afterBitmap, rect: footer, scale: scale).elementsEqual(footerBefore))

                let preview = try #require(descendants(hosting).compactMap { $0 as? LabelPreviewView }.first)
                #expect(preview.paddingGuides == nil)
                let offset = try #require(fields.first { $0.placeholderString == "Vertical offset" })
                try #require(window.makeFirstResponder(offset))
                try await Task.sleep(for: .milliseconds(30))
                hosting.layoutSubtreeIfNeeded()
                #expect(preview.paddingGuides?.offsetMillimeters == -0.6)
                try #require(window.makeFirstResponder(nil))
                try await Task.sleep(for: .milliseconds(30))
                hosting.layoutSubtreeIfNeeded()
                #expect(preview.paddingGuides == nil)
            }
        }

        var titleDraft = LabelDraft()
        titleDraft.template = .titleDetail
        titleDraft.tapeWidth = .mm24
        titleDraft.titleFontSize = 18
        titleDraft.detailFontSize = 9
        arguments["labelDraft"] = try JSONEncoder().encode(titleDraft)
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        hosting.rootView = ContentView().environment(printer).id("title-detail")
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(30))
        let overrides = descendants(hosting).compactMap { $0 as? NSTextField }.filter { $0.placeholderString == "Default" }
        #expect(overrides.count == 2)
        #expect(Set(overrides.map(\.stringValue)) == Set(["18", "9"]))

        for width in [850.0, 1100.0] {
            window.setContentSize(NSSize(width: width, height: 660))
            hosting.rootView = ContentView().environment(printer).id("baseline-\(width)")
            try await Task.sleep(for: .milliseconds(30))
            hosting.layoutSubtreeIfNeeded()
            let split = try #require(descendants(hosting).compactMap { $0 as? NSSplitView }.first)
            let sidebar = try #require(split.arrangedSubviews.first)
            let detail = try #require(split.arrangedSubviews.last)
            let sidebarFrame = hosting.convert(sidebar.safeAreaRect, from: sidebar)
            let detailFrame = hosting.convert(detail.safeAreaRect, from: detail)
            let list = try #require(descendants(sidebar).compactMap { $0 as? NSScrollView }.first)
            let listBeforeError = hosting.convert(list.bounds, from: list)
            let footer = CGRect(x: sidebarFrame.minX + 12, y: listBeforeError.maxY + 12,
                                width: sidebarFrame.width - 24, height: sidebarFrame.maxY - listBeforeError.maxY - 24)
            let baseline = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: baseline)
            let scale = CGFloat(baseline.pixelsWide) / hosting.bounds.width
            // Exclude the animated connection spinner in the editor's bottom bar.
            let editorContent = CGRect(x: detailFrame.minX + 4, y: detailFrame.minY + 4,
                                       width: detailFrame.width - 8, height: detailFrame.height - 60)
            var previousHeight: CGFloat = 0
            let messages = [
                "Printer unavailable.",
                "The printer has no cached serial service. Pair it again in System Settings > Bluetooth.",
                String(repeating: "The printer connection failed. Use Refresh list and try again. ", count: 50)
            ]
            for (index, message) in messages.enumerated() {
                hosting.rootView = ContentView(errorMessage: message).environment(printer).id("error-\(width)-\(index)")
                try await Task.sleep(for: .milliseconds(30))
                hosting.layoutSubtreeIfNeeded()
                let currentSplit = try #require(descendants(hosting).compactMap { $0 as? NSSplitView }.first)
                let currentSidebar = try #require(currentSplit.arrangedSubviews.first)
                let currentDetail = try #require(currentSplit.arrangedSubviews.last)
                #expect(hosting.convert(currentDetail.safeAreaRect, from: currentDetail) == detailFrame)
                let currentList = try #require(descendants(currentSidebar).compactMap { $0 as? NSScrollView }.first)
                let listWithError = hosting.convert(currentList.bounds, from: currentList)
                let errorHeight = listBeforeError.height - listWithError.height
                #expect(listWithError.minY == listBeforeError.minY)
                #expect(listWithError.minY >= 0)
                #expect(errorHeight > previousHeight)
                #expect(errorHeight <= sidebarFrame.height * 0.35 + 1)
                previousHeight = errorHeight
                let errorBitmap = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
                hosting.cacheDisplay(in: hosting.bounds, to: errorBitmap)
                #expect(try croppedPixels(errorBitmap, rect: footer, scale: scale)
                    == croppedPixels(baseline, rect: footer, scale: scale))
                #expect(try croppedPixels(errorBitmap, rect: editorContent, scale: scale)
                    == croppedPixels(baseline, rect: editorContent, scale: scale))
                let dismiss = try #require(descendants(currentSidebar).compactMap { $0 as? NSButton }.first {
                    let rect = hosting.convert($0.bounds, from: $0)
                    return rect.minY > listWithError.maxY && rect.maxY < listBeforeError.maxY
                })
                let errorScroll = try #require(descendants(currentSidebar).compactMap { $0 as? NSScrollView }.first {
                    let rect = hosting.convert($0.bounds, from: $0)
                    return rect.minY > listWithError.maxY && rect.maxY < listBeforeError.maxY
                })
                let errorDocument = try #require(errorScroll.documentView)
                if index == messages.count - 1 {
                    try #require(errorDocument.bounds.height > errorScroll.contentView.bounds.height)
                    let dismissFrame = hosting.convert(dismiss.bounds, from: dismiss)
                    errorScroll.contentView.scroll(to: CGPoint(
                        x: 0, y: errorDocument.bounds.height - errorScroll.contentView.bounds.height
                    ))
                    errorScroll.reflectScrolledClipView(errorScroll.contentView)
                    hosting.layoutSubtreeIfNeeded()
                    #expect(errorScroll.contentView.bounds.minY > 0)
                    #expect(hosting.convert(dismiss.bounds, from: dismiss) == dismissFrame)
                    #expect(hosting.convert(currentList.bounds, from: currentList) == listWithError)
                } else {
                    #expect(errorDocument.bounds.height <= errorScroll.contentView.bounds.height + 1)
                }
                dismiss.performClick(nil)
                try await Task.sleep(for: .milliseconds(30))
                hosting.layoutSubtreeIfNeeded()
                #expect(hosting.convert(currentList.bounds, from: currentList) == listBeforeError)
                #expect(device.openCount == 1)
            }
        }
    }

    private func croppedPixels(_ bitmap: NSBitmapImageRep, rect: CGRect, scale: CGFloat) throws -> [UInt8] {
        let pixels = rect.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        try #require(pixels.minX >= 0 && pixels.maxX <= CGFloat(bitmap.pixelsWide))
        try #require(pixels.minY >= 0 && pixels.maxY <= CGFloat(bitmap.pixelsHigh))
        let buffer = try #require(bitmap.bitmapData)
        let bytesPerPixel = bitmap.bitsPerPixel / 8
        return (Int(pixels.minY)..<Int(pixels.maxY)).flatMap { row in
            Array(UnsafeBufferPointer(
                start: buffer.advanced(by: row * bitmap.bytesPerRow + Int(pixels.minX) * bytesPerPixel),
                count: Int(pixels.width) * bytesPerPixel
            ))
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
    func missingSerialServiceFailsBeforeOpeningAndAllowsRetry() throws {
        let device = TestPrinterDevice()
        device.hasSerialService = false
        let printer = makePrinter(device)
        var failure: BluetoothPrintFailure?
        printer.check(selection) { if case .failure(let error) = $0 { failure = error } }
        let error = try #require(failure)
        #expect(error.message.contains("Refresh list"))
        #expect(!error.outcomeUncertain)
        #expect(error.confirmedCopies == 0)
        #expect(!printer.isBusy)
        #expect(!printer.needsConnectionReset)
        #expect(device.openCount == 0)
        #expect(device.currentChannel.writes.isEmpty)

        device.hasSerialService = true
        printer.check(selection) { _ in }
        #expect(device.openCount == 1)
        #expect(printer.isBusy)
        printer.rfcommChannelOpenComplete(device.currentChannel, status: -1)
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
    var hasSerialService = true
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
        hasSerialService ? TestPrinterService() : nil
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
