import AppKit
import CoreText
import Foundation

public enum LabelPDFRenderer {
    public enum RenderError: LocalizedError {
        case couldNotCreatePDF

        public var errorDescription: String? {
            "The PDF renderer could not create a label document."
        }
    }

    public static func render(_ layout: LabelLayout) throws -> Data {
        try validateArrowOffset(for: layout)
        return try makePDF(layout, verticalOffsetPoints: 0)
    }

    public static func renderForPrinting(_ layout: LabelLayout, verticalOffsetMillimeters: Double) throws -> Data {
        let offset = try validatedPrintOffsetPoints(verticalOffsetMillimeters, for: layout)
        return try makePDF(layout, verticalOffsetPoints: offset)
    }

    public static func validatedPrintOffsetPoints(_ millimeters: Double, for layout: LabelLayout) throws -> CGFloat {
        try validateArrowOffset(for: layout)
        guard millimeters.isFinite else {
            throw BrotherPrinterError("Enter a finite vertical correction in millimeters.")
        }
        let dots = (millimeters * 360 / 25.4).rounded()
        let offset = CGFloat(dots * 72 / 360)
        guard offset.isFinite else {
            throw BrotherPrinterError("The vertical correction is too large.")
        }
        let bounds = positionedLines(layout).reduce(CGRect.null) { bounds, line in
            bounds.union(line.source.inkBounds
                .offsetBy(dx: line.origin.x, dy: line.origin.y + offset))
        }
        let feedMargin = CGFloat(BrotherRasterPage.feedMarginDots) * 72 / 360
        let rasterWidth = (layout.pageWidthPoints * 5).rounded() / 5
        guard !bounds.isNull, bounds.minX >= feedMargin - 0.0001,
              bounds.maxX <= rasterWidth - feedMargin + 0.0001 else {
            throw BrotherPrinterError("Text extends into the printer's feed margins. Increase horizontal padding.")
        }
        let bottom = (layout.pageHeightPoints - layout.printableHeightPoints) / 2
        let top = bottom + layout.printableHeightPoints
        guard !bounds.isNull, bounds.minY >= bottom, bounds.maxY <= top else {
            throw BrotherPrinterError("The vertical correction moves text outside the printable tape area. Reduce the correction or font size.")
        }
        return offset
    }

    public static func validateArrowOffset(for layout: LabelLayout) throws {
        guard layout.lines.contains(where: { $0.arrowOffset != .zero }) else { return }
        let feedMargin = CGFloat(BrotherRasterPage.feedMarginDots) * 72 / 360
        let rasterWidth = (layout.pageWidthPoints * 5).rounded() / 5
        let bottom = (layout.pageHeightPoints - layout.printableHeightPoints) / 2
        for line in positionedLines(layout) {
            guard let arrow = line.source.offsetArrowInkBounds else { continue }
            guard !arrow.isNull else {
                throw BrotherPrinterError("Could not determine the arrow's position.")
            }
            // Match the layout's one-dot allowance for rasterized glyph overhang.
            let dot: CGFloat = 72 / 360
            let bounds = arrow.offsetBy(dx: line.origin.x, dy: line.origin.y).insetBy(dx: -dot, dy: -dot)
            guard bounds.minX >= feedMargin - 0.0001, bounds.maxX <= rasterWidth - feedMargin + 0.0001,
                  bounds.minY >= bottom, bounds.maxY <= bottom + layout.printableHeightPoints else {
                throw BrotherPrinterError("Arrow offset moves the arrow outside the printable label. Reduce the arrow offset or size.")
            }
        }
    }

    private static func makePDF(_ layout: LabelLayout, verticalOffsetPoints: CGFloat) throws -> Data {
        let data = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: layout.pageWidthPoints, height: layout.pageHeightPoints)
        guard
            let consumer = CGDataConsumer(data: data as CFMutableData),
            let context = CGContext(
                consumer: consumer,
                mediaBox: &mediaBox,
                nil
            )
        else {
            throw RenderError.couldNotCreatePDF
        }

        context.beginPDFPage(nil)
        draw(layout, in: context, verticalOffsetPoints: verticalOffsetPoints)
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    public static func draw(_ layout: LabelLayout, in context: CGContext, verticalOffsetPoints: CGFloat = 0) {
        let mediaBox = CGRect(x: 0, y: 0, width: layout.pageWidthPoints, height: layout.pageHeightPoints)
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: mediaBox)
        context.setFillColor(NSColor.white.cgColor)
        context.fill(mediaBox)
        context.setFillColor(NSColor.black.cgColor)

        for line in positionedLines(layout) {
            context.textPosition = CGPoint(x: line.origin.x, y: line.origin.y + verticalOffsetPoints)
            line.source.draw(line.text, in: context)
            context.setStrokeColor(NSColor.black.cgColor)
            context.setLineWidth(line.source.decorationThickness)
            let width = CGFloat(CTLineGetTypographicBounds(line.text, nil, nil, nil))
            for y in line.source.decorationPositions {
                let baseline = line.origin.y + verticalOffsetPoints + y
                context.move(to: CGPoint(x: line.origin.x, y: baseline))
                context.addLine(to: CGPoint(x: line.origin.x + width, y: baseline))
                context.strokePath()
            }
        }
    }

    private static func positionedLines(_ layout: LabelLayout) -> [(source: RenderedLabelLine, text: CTLine, origin: CGPoint)] {
        let totalHeight = layout.lines.reduce(CGFloat.zero) { partial, line in
            partial + line.font.ascender - line.font.descender
        } + CGFloat(max(0, layout.lines.count - 1)) * layout.lineSpacingPoints
        var cursor = (layout.pageHeightPoints + totalHeight) / 2

        return layout.lines.map { line in
            let attributedLine = line.coreTextLine
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            let measuredWidth = CGFloat(CTLineGetTypographicBounds(attributedLine, &ascent, &descent, nil))
            let baseline = cursor - ascent
            let origin = CGPoint(
                x: (layout.pageWidthPoints - measuredWidth) / 2,
                y: baseline
            )
            cursor = baseline - descent - layout.lineSpacingPoints
            return (line, attributedLine, origin)
        }
    }
}
