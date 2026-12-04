import AppKit
import CoreText
import Foundation

public enum LabelTemplate: String, CaseIterable, Codable, Identifiable, Sendable {
    case basicText = "Basic text"
    case titleDetail = "Title + detail"
    case converter = "Converter"

    public var id: String { rawValue }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let name = try container.decode(String.self)
        switch name {
        case "Single line", "Two lines":
            self = .basicText
        default:
            guard let template = Self(rawValue: name) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown label template: \(name)")
            }
            self = template
        }
    }
}

public enum TapeWidth: Int, CaseIterable, Codable, Identifiable, Sendable {
    case mm3_5 = 3
    case mm6 = 6
    case mm9 = 9
    case mm12 = 12
    case mm18 = 18
    case mm24 = 24
    case mm36 = 36

    public var id: Int { rawValue }
    public var millimeters: Double {
        switch self {
        case .mm3_5: 3.5
        case .mm6: 6
        case .mm9: 9
        case .mm12: 12
        case .mm18: 18
        case .mm24: 24
        case .mm36: 36
        }
    }

    public var title: String {
        "\(millimeters.formatted(.number.precision(.fractionLength(0...1)))) mm"
    }

    public var titleWithInches: String {
        "\(title) (\((millimeters / 25.4).formatted(.number.precision(.fractionLength(2)))) in)"
    }

    public var defaultVerticalOffsetMillimeters: Double {
        self == .mm12 ? -0.6 : 0
    }
}

public enum LabelTypeface: String, CaseIterable, Codable, Identifiable, Sendable {
    case system = "System"
    case rounded = "Rounded"
    case monospaced = "Monospaced"
    case serif = "Serif"

    public var id: String { rawValue }

    func font(size: CGFloat, bold: Bool, italic: Bool = false) -> NSFont {
        let weight: NSFont.Weight = bold ? .bold : .regular
        let baseFont = NSFont.systemFont(ofSize: size, weight: weight)
        let design: NSFontDescriptor.SystemDesign?
        switch self {
        case .system: design = nil
        case .rounded: design = .rounded
        case .monospaced: design = .monospaced
        case .serif: design = .serif
        }
        let font: NSFont
        if let design, let descriptor = baseFont.fontDescriptor.withDesign(design),
           let designedFont = NSFont(descriptor: descriptor, size: size) {
            font = designedFont
        } else {
            font = baseFont
        }
        guard italic else { return font }
        let converted = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        if NSFontManager.shared.traits(of: converted).contains(.italicFontMask) { return converted }
        // Rounded has no italic face; keep its design and synthesize an oblique font.
        var matrix = CTFontGetMatrix(font).concatenating(CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0))
        return CTFontCreateCopyWithAttributes(font, size, &matrix, nil) as NSFont
    }
}

public enum LabelDirection: String, CaseIterable, Codable, Identifiable, Sendable {
    case both = "↔"
    case right = "→"
    case left = "←"

    public var id: String { rawValue }

    public var verticalSymbol: String {
        switch self {
        case .both: "↕"
        case .right: "↓"
        case .left: "↑"
        }
    }

    public var reversed: LabelDirection {
        switch self {
        case .both: .both
        case .right: .left
        case .left: .right
        }
    }
}

public enum LabelCutMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case individual = "Individual labels"
    case peelStrip = "Peel-off strip"

    public var id: String { rawValue }
}

public struct BasicTextLine: Codable, Equatable, Identifiable, Sendable {
    public static let fontSizeRange = 6.0...48.0
    public let id: UUID
    public var text: String
    public var fontSize: Double?
    // Missing row styles inherit the draft's former shared formatting during decoding.
    fileprivate var storedBold: Bool?
    fileprivate var storedItalic: Bool?
    fileprivate var storedUnderline: Bool?
    public var bold: Bool {
        get { storedBold ?? true }
        set { storedBold = newValue }
    }
    public var italic: Bool {
        get { storedItalic ?? false }
        set { storedItalic = newValue }
    }
    public var underline: Bool {
        get { storedUnderline ?? false }
        set { storedUnderline = newValue }
    }

    public init(text: String, bold: Bool = true, fontSize: Double? = nil,
                italic: Bool = false, underline: Bool = false) {
        id = UUID()
        self.text = text
        storedBold = bold
        storedItalic = italic
        storedUnderline = underline
        self.fontSize = fontSize
    }
}

public struct LabelDraft: Codable, Equatable, Sendable {
    public static let arrowFontSizeRange = 6.0...72.0
    public static let arrowOffsetRange = -72.0...72.0
    public static let lineSpacingRange = 0.0...72.0
    public static let letterSpacingRange = -5.0...20.0
    public static let horizontalPaddingRange = 0.0...500.0
    public static let verticalPaddingRange = 0.0...18.0
    public static let defaultHorizontalPadding = 2.0
    public static let defaultVerticalPadding = 1.0

    public var template: LabelTemplate = .converter
    public var basicLines = [BasicTextLine(text: "MONOLITH")]
    public var title = "MONOLITH"
    public var detail = "DETAIL"
    public var titleFontSize: Double?
    public var detailFontSize: Double?
    public var titleBold = true
    public var detailBold = true
    public var titleItalic = false
    public var detailItalic = false
    public var titleUnderline = false
    public var detailUnderline = false
    public var leftEndpoint = "USB-A"
    public var rightEndpoint = "USB-C"
    public var direction: LabelDirection = .both
    public var converterVerticalLayout = false
    public var converterArrowFontSize: Double?
    public var converterArrowOffsetPoints = 0.0
    public var tapeWidth: TapeWidth = .mm12 {
        didSet {
            if tapeWidth != oldValue { storedVerticalOffsetMillimeters = nil }
        }
    }
    private var storedVerticalOffsetMillimeters: Double?
    public var verticalOffsetMillimeters: Double {
        get { storedVerticalOffsetMillimeters ?? tapeWidth.defaultVerticalOffsetMillimeters }
        set { storedVerticalOffsetMillimeters = newValue }
    }
    public var typeface: LabelTypeface = .system
    public var fontSize: Double = 18
    public var autoFontSize = true
    public var lineSpacingPoints: Double?
    public var letterSpacingPoints = 0.0
    public var bold = true
    public var italic = false
    public var underline = false
    public var horizontalPaddingMillimeters = Self.defaultHorizontalPadding
    public var verticalPaddingMillimeters = Self.defaultVerticalPadding
    public var copies = 1
    // Optional storage keeps drafts and presets saved before cutting support readable.
    private var storedCutMode: LabelCutMode?
    public var cutMode: LabelCutMode {
        get { storedCutMode ?? .individual }
        set { storedCutMode = newValue }
    }

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case template, basicLines, title, detail, titleBold, detailBold
        case titleFontSize, detailFontSize
        case titleItalic, detailItalic, titleUnderline, detailUnderline
        case leftEndpoint, rightEndpoint, direction, converterVerticalLayout, converterArrowFontSize, tapeWidth, typeface
        case converterArrowOffsetPoints
        case fontSize, autoFontSize, bold, copies, storedCutMode
        case lineSpacingPoints, letterSpacingPoints
        case horizontalPaddingMillimeters, verticalPaddingMillimeters
        case storedVerticalOffsetMillimeters, italic, underline
    }

    private enum LegacyCodingKeys: String, CodingKey {
        case singleLine, firstLine, secondLine
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        template = try values.decode(LabelTemplate.self, forKey: .template)
        bold = try values.decode(Bool.self, forKey: .bold)
        italic = try values.decodeIfPresent(Bool.self, forKey: .italic) ?? false
        underline = try values.decodeIfPresent(Bool.self, forKey: .underline) ?? false
        if let savedLines = try values.decodeIfPresent([BasicTextLine].self, forKey: .basicLines) {
            basicLines = savedLines
        } else {
            let legacy = try decoder.container(keyedBy: LegacyCodingKeys.self)
            if try values.decode(String.self, forKey: .template) == "Two lines" {
                basicLines = [
                    BasicTextLine(text: try legacy.decode(String.self, forKey: .firstLine), bold: bold,
                                  italic: italic, underline: underline),
                    BasicTextLine(text: try legacy.decode(String.self, forKey: .secondLine), bold: bold,
                                  italic: italic, underline: underline)
                ]
            } else {
                basicLines = [BasicTextLine(text: try legacy.decode(String.self, forKey: .singleLine), bold: bold,
                                           italic: italic, underline: underline)]
            }
        }
        for index in basicLines.indices {
            if basicLines[index].storedBold == nil { basicLines[index].bold = bold }
            if basicLines[index].storedItalic == nil { basicLines[index].italic = italic }
            if basicLines[index].storedUnderline == nil { basicLines[index].underline = underline }
        }
        title = try values.decode(String.self, forKey: .title)
        detail = try values.decode(String.self, forKey: .detail)
        titleFontSize = try values.decodeIfPresent(Double.self, forKey: .titleFontSize)
        detailFontSize = try values.decodeIfPresent(Double.self, forKey: .detailFontSize)
        leftEndpoint = try values.decode(String.self, forKey: .leftEndpoint)
        rightEndpoint = try values.decode(String.self, forKey: .rightEndpoint)
        direction = try values.decode(LabelDirection.self, forKey: .direction)
        converterVerticalLayout = try values.decodeIfPresent(Bool.self, forKey: .converterVerticalLayout) ?? false
        converterArrowFontSize = try values.decodeIfPresent(Double.self, forKey: .converterArrowFontSize)
        converterArrowOffsetPoints = try values.decodeIfPresent(Double.self, forKey: .converterArrowOffsetPoints) ?? 0
        tapeWidth = try values.decode(TapeWidth.self, forKey: .tapeWidth)
        storedVerticalOffsetMillimeters = try values.decodeIfPresent(Double.self, forKey: .storedVerticalOffsetMillimeters)
        guard verticalOffsetMillimeters.isFinite, (-18...18).contains(verticalOffsetMillimeters) else {
            throw BrotherPrinterError("Vertical offset must be between -18 and 18 mm.")
        }
        typeface = try values.decode(LabelTypeface.self, forKey: .typeface)
        fontSize = try values.decode(Double.self, forKey: .fontSize)
        autoFontSize = try values.decode(Bool.self, forKey: .autoFontSize)
        lineSpacingPoints = try values.decodeIfPresent(Double.self, forKey: .lineSpacingPoints)
        letterSpacingPoints = try values.decodeIfPresent(Double.self, forKey: .letterSpacingPoints) ?? 0
        titleBold = try values.decodeIfPresent(Bool.self, forKey: .titleBold) ?? bold
        detailBold = try values.decodeIfPresent(Bool.self, forKey: .detailBold) ?? bold
        titleItalic = try values.decodeIfPresent(Bool.self, forKey: .titleItalic) ?? italic
        detailItalic = try values.decodeIfPresent(Bool.self, forKey: .detailItalic) ?? italic
        titleUnderline = try values.decodeIfPresent(Bool.self, forKey: .titleUnderline) ?? underline
        detailUnderline = try values.decodeIfPresent(Bool.self, forKey: .detailUnderline) ?? underline
        copies = try values.decode(Int.self, forKey: .copies)
        storedCutMode = try values.decodeIfPresent(LabelCutMode.self, forKey: .storedCutMode)
        horizontalPaddingMillimeters = try values.decodeIfPresent(Double.self, forKey: .horizontalPaddingMillimeters)
            ?? Self.defaultHorizontalPadding
        verticalPaddingMillimeters = try values.decodeIfPresent(Double.self, forKey: .verticalPaddingMillimeters)
            ?? Self.defaultVerticalPadding
        try validatePadding()
        try validateFontSizeOverrides()
        try validateTypographySpacing()
        try validateArrowOffset()
    }

    public func validateFontSizeOverrides() throws {
        for sizeOverride in basicLines.map(\.fontSize) + [titleFontSize, detailFontSize] {
            if let size = sizeOverride, !size.isFinite || !BasicTextLine.fontSizeRange.contains(size) {
                throw BrotherPrinterError("Row font sizes must be between 6 and 48 pt, or unset to use the default size.")
            }
        }
        if let size = converterArrowFontSize, !size.isFinite || !Self.arrowFontSizeRange.contains(size) {
            throw BrotherPrinterError("Arrow size must be between 6 and 72 pt, or unset to use 150% of the text size.")
        }
    }

    public func validateArrowOffset() throws {
        guard converterArrowOffsetPoints.isFinite, Self.arrowOffsetRange.contains(converterArrowOffsetPoints) else {
            throw BrotherPrinterError("Arrow offset must be between -72 and 72 pt.")
        }
    }

    public func validatePadding() throws {
        guard horizontalPaddingMillimeters.isFinite,
              Self.horizontalPaddingRange.contains(horizontalPaddingMillimeters) else {
            throw BrotherPrinterError("Horizontal padding must be between 0 and 500 mm per side.")
        }
        guard verticalPaddingMillimeters.isFinite,
              Self.verticalPaddingRange.contains(verticalPaddingMillimeters) else {
            throw BrotherPrinterError("Vertical padding must be between 0 and 18 mm per side.")
        }
    }

    public func validateTypographySpacing() throws {
        if let spacing = lineSpacingPoints, !spacing.isFinite || !Self.lineSpacingRange.contains(spacing) {
            throw BrotherPrinterError("Line spacing must be between 0 and 72 pt, or unset for automatic spacing.")
        }
        guard letterSpacingPoints.isFinite, Self.letterSpacingRange.contains(letterSpacingPoints) else {
            throw BrotherPrinterError("Letter spacing must be between -5 and 20 pt.")
        }
    }

    public var hasText: Bool {
        !lines.isEmpty
    }

    public var lines: [LabelLine] {
        let unfiltered: [LabelLine] = switch template {
        case .basicText:
            basicLines.map {
                LabelLine(text: $0.text, sizeFactor: 1, bold: $0.bold, fontSize: $0.fontSize,
                          italic: $0.italic, underline: $0.underline, letterSpacingPoints: letterSpacingPoints)
            }
        case .titleDetail:
            [
                LabelLine(text: title, sizeFactor: 1.3, bold: titleBold, fontSize: titleFontSize,
                          italic: titleItalic, underline: titleUnderline,
                          letterSpacingPoints: letterSpacingPoints),
                LabelLine(text: detail, sizeFactor: 0.72, bold: detailBold, fontSize: detailFontSize,
                          italic: detailItalic, underline: detailUnderline,
                          letterSpacingPoints: letterSpacingPoints)
            ]
        case .converter:
            if converterVerticalLayout {
                [
                    LabelLine(text: leftEndpoint, sizeFactor: 1, bold: bold, italic: italic, underline: underline,
                              letterSpacingPoints: letterSpacingPoints),
                    LabelLine(text: direction.verticalSymbol, sizeFactor: 1.5, bold: bold, fontSize: converterArrowFontSize,
                              arrowRange: NSRange(location: 0, length: direction.verticalSymbol.utf16.count),
                              arrowOffset: CGSize(width: 0, height: -converterArrowOffsetPoints)),
                    LabelLine(text: rightEndpoint, sizeFactor: 1, bold: bold, italic: italic, underline: underline,
                              letterSpacingPoints: letterSpacingPoints)
                ]
            } else {
                [LabelLine(text: "\(leftEndpoint) \(direction.rawValue) \(rightEndpoint)", sizeFactor: 1,
                           bold: bold, italic: italic, underline: underline, letterSpacingPoints: letterSpacingPoints,
                           arrowRange: NSRange(location: leftEndpoint.utf16.count + 1, length: direction.rawValue.utf16.count),
                           arrowOffset: CGSize(width: converterArrowOffsetPoints, height: 0))]
            }
        }
        return unfiltered.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    public mutating func swapEndpoints() {
        swap(&leftEndpoint, &rightEndpoint)
        direction = direction.reversed
    }
}

public struct LabelLine: Equatable {
    public let text: String
    public let sizeFactor: CGFloat
    public let bold: Bool
    public let fontSize: Double?
    public let italic: Bool
    public let underline: Bool
    public let letterSpacingPoints: Double
    public let arrowRange: NSRange?
    public let arrowOffset: CGSize

    public init(text: String, sizeFactor: CGFloat, bold: Bool, fontSize: Double? = nil,
                italic: Bool = false, underline: Bool = false, letterSpacingPoints: Double = 0,
                arrowRange: NSRange? = nil, arrowOffset: CGSize = .zero) {
        self.text = text
        self.sizeFactor = sizeFactor
        self.bold = bold
        self.fontSize = fontSize
        self.italic = italic
        self.underline = underline
        self.letterSpacingPoints = letterSpacingPoints
        self.arrowRange = arrowRange
        self.arrowOffset = arrowOffset
    }
}

public struct LabelLayout {
    public let pageWidthPoints: CGFloat
    public let pageHeightPoints: CGFloat
    public let printableHeightPoints: CGFloat
    public let baseFontSize: Double
    public let lengthMillimeters: Double
    public let lineSpacingPoints: CGFloat
    public let lines: [RenderedLabelLine]
    public let overflowsTape: Bool
    public var exceedsMaximumLength: Bool { lengthMillimeters > 1_000 }

    public var dimensionsDescription: String {
        "\(lengthMillimeters.formatted(.number.precision(.fractionLength(1)))) × \(pageHeightPoints.mmValue.formatted(.number.precision(.fractionLength(1)))) mm"
    }
}

public struct RenderedLabelLine {
    private static let arrowAttribute = NSAttributedString.Key("QuickLabelConverterArrow")
    public let text: String
    public let font: NSFont
    public var underline = false
    public var letterSpacingPoints = 0.0
    public var arrowRange: NSRange?
    public var arrowOffset: CGSize = .zero
    public var widthPoints: CGFloat { attributedText.size().width }

    var decorationThickness: CGFloat { max(0.2, font.underlineThickness) }
    var decorationPositions: [CGFloat] {
        underline ? [font.underlinePosition] : []
    }
    var inkBounds: CGRect {
        let line = coreTextLine
        let bounds: CGRect
        if arrowOffset == .zero {
            bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        } else {
            bounds = drawingRuns(for: line).reduce(CGRect.null) { bounds, item in
                bounds.union(CTRunGetImageBounds(item.run, nil, CFRange())
                    .offsetBy(dx: item.offset.width, dy: item.offset.height))
            }
        }
        return addingDecorationBounds(to: bounds, line: line)
    }

    var unshiftedInkBounds: CGRect {
        let line = coreTextLine
        return addingDecorationBounds(to: CTLineGetBoundsWithOptions(line, .useGlyphPathBounds), line: line)
    }

    var offsetArrowInkBounds: CGRect? {
        guard arrowOffset != .zero, arrowRange != nil else { return nil }
        let line = coreTextLine
        return withExtendedLifetime(line) {
            drawingRuns(for: line).filter { $0.offset != .zero }.reduce(CGRect.null) { bounds, item in
                bounds.union(CTRunGetImageBounds(item.run, nil, CFRange())
                    .offsetBy(dx: item.offset.width, dy: item.offset.height))
            }
        }
    }

    private func addingDecorationBounds(to bounds: CGRect, line: CTLine) -> CGRect {
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        return decorationPositions.reduce(bounds) { bounds, y in
            bounds.union(CGRect(x: 0, y: y - decorationThickness / 2, width: width, height: decorationThickness))
        }
    }

    func draw(_ line: CTLine, in context: CGContext) {
        guard arrowOffset != .zero else {
            CTLineDraw(line, context)
            return
        }
        let origin = context.textPosition
        let originalMatrix = context.textMatrix
        for item in drawingRuns(for: line) {
            // Unlike CTLineDraw, CTRunDraw needs the run's font matrix installed explicitly.
            var matrix = CTRunGetTextMatrix(item.run)
            matrix.tx = origin.x + item.offset.width
            matrix.ty = origin.y + item.offset.height
            context.textMatrix = matrix
            CTRunDraw(item.run, context, CFRange())
        }
        context.textMatrix = originalMatrix
    }

    private func drawingRuns(for line: CTLine) -> [(run: CTRun, offset: CGSize)] {
        let runs = CTLineGetGlyphRuns(line) as! [CTRun]
        return runs.map { run in
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let isArrow = attributes[Self.arrowAttribute.rawValue] as? Bool == true
            return (run, isArrow ? arrowOffset : .zero)
        }
    }

    var coreTextLine: CTLine {
        CTLineCreateWithAttributedString(attributedText)
    }

    private var attributedText: NSAttributedString {
        // Keep the selected font object: recreating private system fonts loses their design.
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): NSColor.black.cgColor
        ]
        let attributed = NSMutableAttributedString(string: text, attributes: attributes)
        if let arrowRange, arrowOffset != .zero {
            attributed.addAttribute(Self.arrowAttribute, value: true, range: arrowRange)
        }
        if letterSpacingPoints != 0, attributed.length > 0 {
            // Track between composed characters, without extra space after the last one.
            let lastCharacterStart = (text as NSString).rangeOfComposedCharacterSequence(at: attributed.length - 1).location
            if lastCharacterStart > 0 {
                attributed.addAttribute(NSAttributedString.Key(kCTKernAttributeName as String),
                                        value: letterSpacingPoints, range: NSRange(location: 0, length: lastCharacterStart))
            }
        }
        return attributed
    }
}

public enum LabelLayoutEngine {
    private static let pointsPerMillimeter = 72.0 / 25.4
    private static let lineSpacingPoints: CGFloat = 1.5

    public static func layout(for draft: LabelDraft) -> LabelLayout {
        let tapeHeight = CGFloat(draft.tapeWidth.millimeters) * pointsPerMillimeter
        let printableHeight = CGFloat(draft.tapeWidth.printableDots) * 72 / 360
        let availableHeight = max(0, min(
            tapeHeight - 2 * CGFloat(draft.verticalPaddingMillimeters) * pointsPerMillimeter,
            printableHeight
        ))
        let lineSpacing: CGFloat = draft.lineSpacingPoints.map { CGFloat($0) } ?? min(lineSpacingPoints, availableHeight * 0.1)
        let lines = draft.lines
        let baseSize: CGFloat
        if draft.autoFontSize, lines.isEmpty || lines.contains(where: { $0.fontSize == nil }) {
            let verticalFactor = lines.filter { $0.fontSize == nil }.reduce(CGFloat.zero) { $0 + $1.sizeFactor }
            let fixedHeight = lines.reduce(CGFloat.zero) { height, line in
                guard let size = line.fontSize else { return height }
                let font = draft.typeface.font(size: CGFloat(size), bold: line.bold, italic: line.italic)
                return height + font.ascender - font.descender
            }
            let gaps = CGFloat(max(0, lines.count - 1)) * lineSpacing
            baseSize = min(48, max(1, (availableHeight - gaps - fixedHeight) / max(verticalFactor * 1.25, 1)))
        } else {
            baseSize = CGFloat(draft.fontSize)
        }

        let renderedLines = lines.map { line in
            let size = line.fontSize.map { CGFloat($0) } ?? baseSize * line.sizeFactor
            let font = draft.typeface.font(size: size, bold: line.bold, italic: line.italic)
            return RenderedLabelLine(text: line.text, font: font, underline: line.underline,
                                     letterSpacingPoints: line.letterSpacingPoints,
                                     arrowRange: line.arrowRange, arrowOffset: line.arrowOffset)
        }
        let textWidth = renderedLines.map(\.widthPoints).max() ?? 0
        let inkSpan = renderedLines.reduce(CGFloat.zero) { span, line in
            let text = line.coreTextLine
            let advance = CGFloat(CTLineGetTypographicBounds(text, nil, nil, nil))
            let ink = line.unshiftedInkBounds
            guard !ink.isNull else { return span }
            return max(span, 2 * max(advance / 2 - ink.minX, ink.maxX - advance / 2))
        }
        let dotsPerPoint: CGFloat = 360 / 72
        // Rasterized glyphs can extend one dot beyond vector bounds; protect that before rounding.
        let minimumInkWidth = (inkSpan * dotsPerPoint + 2 * (CGFloat(BrotherRasterPage.feedMarginDots) + 1))
            .rounded(.up) / dotsPerPoint
        let labelWidth = max(
            27 * pointsPerMillimeter,
            textWidth + 2 * CGFloat(draft.horizontalPaddingMillimeters) * pointsPerMillimeter,
            minimumInkWidth
        )
        let labelLengthMillimeters = labelWidth / pointsPerMillimeter
        let stackHeight = renderedLines.reduce(CGFloat.zero) { partial, line in
            partial + line.font.ascender - line.font.descender
        } + CGFloat(max(0, renderedLines.count - 1)) * lineSpacing

        return LabelLayout(
            pageWidthPoints: labelWidth,
            pageHeightPoints: tapeHeight,
            printableHeightPoints: printableHeight,
            baseFontSize: Double(baseSize),
            lengthMillimeters: labelLengthMillimeters,
            lineSpacingPoints: lineSpacing,
            lines: renderedLines,
            overflowsTape: stackHeight > availableHeight
        )
    }
}

private extension CGFloat {
    var mmValue: Double { Double(self * 25.4 / 72) }
}
