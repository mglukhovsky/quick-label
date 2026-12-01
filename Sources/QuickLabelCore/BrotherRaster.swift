import CoreGraphics
import Foundation

public extension TapeWidth {
    var printerCode: UInt8 { self == .mm3_5 ? 4 : UInt8(rawValue) }

    init?(printerCode: UInt8) {
        guard let width = Self.allCases.first(where: { $0.printerCode == printerCode }) else { return nil }
        self = width
    }

    var printableDots: Int {
        switch self {
        case .mm3_5: 48
        case .mm6: 64
        case .mm9: 106
        case .mm12: 150
        case .mm18: 234
        case .mm24: 320
        case .mm36: 454
        }
    }

    var printHeadOffset: Int { 272 - printableDots / 2 }
}

public struct BrotherPrinterError: LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public struct BrotherRasterPage: Sendable {
    public static let initialization = Data(repeating: 0, count: 200) + Data([0x1B, 0x40])
    public static let statusRequest = Data([0x1B, 0x69, 0x53])
    public static let feedMarginDots = 14

    public let tapeWidth: TapeWidth
    public let rasterCount: Int
    let rasterLines: Data

    public func commands(copyIndex: Int, copies: Int, cutMode: LabelCutMode) throws
        -> (data: Data, printCommand: UInt8)
    {
        guard (1...99).contains(copies), (0..<copies).contains(copyIndex) else {
            throw BrotherPrinterError("Choose between 1 and 99 copies.")
        }
        let last = copyIndex == copies - 1
        let pageMarker: UInt8 = last ? 2 : (copyIndex == 0 ? 0 : 1)
        let advanced: UInt8 = (last ? 0x08 : 0) | (cutMode == .peelStrip ? 0x04 : 0)
        // Brother PT-P910BT Raster Command Reference: 360 dpi, 560 pins, 70 bytes per line.
        var data = Data([
            0x1B, 0x69, 0x61, 0x01,
            0x1B, 0x69, 0x21, 0x00,
            0x1B, 0x69, 0x7A, 0x8E, 0x00, tapeWidth.printerCode, 0x00,
            UInt8(rasterCount & 0xFF), UInt8((rasterCount >> 8) & 0xFF),
            UInt8((rasterCount >> 16) & 0xFF), UInt8((rasterCount >> 24) & 0xFF),
            pageMarker, 0x00,
            0x1B, 0x69, 0x4D, 0x40,
            0x1B, 0x69, 0x41, 0x01,
            0x1B, 0x69, 0x4B, advanced,
            0x1B, 0x69, 0x64, UInt8(Self.feedMarginDots), 0x00,
            0x4D, 0x00
        ])
        data.append(rasterLines)
        return (data, last ? 0x1A : 0x0C)
    }
}

public enum BrotherRasterRenderer {
    public static func render(_ draft: LabelDraft, verticalOffsetMillimeters: Double = 0) throws -> BrotherRasterPage {
        try draft.validatePadding()
        try draft.validateFontSizeOverrides()
        try draft.validateTypographySpacing()
        try draft.validateArrowOffset()
        let layout = LabelLayoutEngine.layout(for: draft)
        guard draft.hasText, !layout.overflowsTape else {
            throw BrotherPrinterError("Enter text that fits the selected tape before printing.")
        }
        guard layout.lengthMillimeters.isFinite, !layout.exceedsMaximumLength else {
            throw BrotherPrinterError("The label exceeds the printer's 1,000 mm maximum length.")
        }
        guard (1...99).contains(draft.copies) else {
            throw BrotherPrinterError("Choose between 1 and 99 copies.")
        }
        let verticalOffset = try LabelPDFRenderer.validatedPrintOffsetPoints(verticalOffsetMillimeters, for: layout)
        let scale: CGFloat = 360 / 72
        let columns = Int((layout.pageWidthPoints * scale).rounded()) - 2 * BrotherRasterPage.feedMarginDots
        guard (1...14_173).contains(columns) else {
            throw BrotherPrinterError("The label's raster length is outside the printer's supported range.")
        }
        var pixels = [UInt8](repeating: 255, count: columns * 560)
        try pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: columns, height: 560, bitsPerComponent: 8, bytesPerRow: columns,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else {
                throw BrotherPrinterError("Could not render the label bitmap.")
            }
            // Bitmap rows run top-down; center their ink at head pin 272.
            // The printer supplies 14 dots at each end, already included in the PDF's margins.
            context.translateBy(
                x: -CGFloat(BrotherRasterPage.feedMarginDots),
                y: 560 - 272 - layout.pageHeightPoints * scale / 2
            )
            context.scaleBy(x: scale, y: scale)
            LabelPDFRenderer.draw(layout, in: context, verticalOffsetPoints: verticalOffset)
        }
        let printablePins = draft.tapeWidth.printHeadOffset..<(draft.tapeWidth.printHeadOffset + draft.tapeWidth.printableDots)
        var lines = Data(capacity: columns * 73)
        var hasInk = false
        for column in 0..<columns {
            var row = [UInt8](repeating: 0, count: 70)
            for pin in 0..<560 where pixels[pin * columns + column] < 128 {
                guard printablePins.contains(pin) else {
                    throw BrotherPrinterError("Text extends outside the printable tape area. Use a smaller font or wider tape.")
                }
                row[pin / 8] |= UInt8(1 << (7 - pin % 8))
                hasInk = true
            }
            lines.append(contentsOf: [0x47, 70, 0])
            lines.append(contentsOf: row)
        }
        guard hasInk else {
            throw BrotherPrinterError("The label contains no visible printable text.")
        }
        return BrotherRasterPage(tapeWidth: draft.tapeWidth, rasterCount: columns, rasterLines: lines)
    }
}
