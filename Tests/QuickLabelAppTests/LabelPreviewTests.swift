import AppKit
import QuickLabelCore
import Testing
@testable import QuickLabelApp

@MainActor
struct LabelPreviewTests {
    @Test
    func paddingGuidesAreTemporaryAndPreserveTextInk() throws {
        var draft = LabelDraft()
        draft.autoFontSize = false
        draft.fontSize = 12
        let view = LabelPreviewView(frame: NSRect(x: 0, y: 0, width: 500, height: 140))
        view.appearance = NSAppearance(named: .aqua)
        view.labelLayout = LabelLayoutEngine.layout(for: draft)
        let original = try pixels(view)
        view.paddingGuides = LabelPaddingGuides(horizontalMillimeters: 2, verticalMillimeters: 1, offsetMillimeters: -0.6)
        let guided = try pixels(view)
        #expect(!original.elementsEqual(guided))
        for index in stride(from: 0, to: original.count, by: 4)
            where original[index] < 64 && original[index + 1] < 64 && original[index + 2] < 64 {
            #expect(original[index..<index + 4].elementsEqual(guided[index..<index + 4]))
        }
        view.paddingGuides = nil
        #expect(try pixels(view).elementsEqual(original))
    }

    @Test
    func previewNormalizesAndRestoresIncomingTextMatrix() throws {
        let view = LabelPreviewView(frame: NSRect(x: 0, y: 0, width: 500, height: 140))
        view.labelLayout = LabelLayoutEngine.layout(for: LabelDraft())
        let upright = try pixels(view)
        let inheritedMatrix = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 40, ty: 80)
        #expect(try pixels(view, textMatrix: inheritedMatrix).elementsEqual(upright))
    }

    @Test
    func guidesRespectSafeMarginsAndMatchQuantizedPrintOffset() throws {
        var draft = LabelDraft()
        draft.autoFontSize = false
        draft.fontSize = 12
        let layout = LabelLayoutEngine.layout(for: draft)
        for offset in [-0.6, 0, 0.6] {
            let guides = LabelPaddingGuides(horizontalMillimeters: 0, verticalMillimeters: 0, offsetMillimeters: offset)
            let rect = guides.contentRect(for: layout)
            #expect(rect.minX >= CGFloat(BrotherRasterPage.feedMarginDots) / 5)
            #expect(rect.height == layout.printableHeightPoints)
            let printOffset = try LabelPDFRenderer.validatedPrintOffsetPoints(offset, for: layout)
            #expect(abs(guides.offsetMarkerY(for: layout) - layout.pageHeightPoints / 2 - printOffset) < 0.0001)
        }
        let excessive = LabelPaddingGuides(horizontalMillimeters: 500, verticalMillimeters: 18, offsetMillimeters: 0)
        let collapsed = excessive.contentRect(for: layout)
        #expect(collapsed.width == 0 && collapsed.height == 0)
        #expect(collapsed.midX == layout.pageWidthPoints / 2 && collapsed.midY == layout.pageHeightPoints / 2)
    }

    private func pixels(_ view: LabelPreviewView, textMatrix: CGAffineTransform = .identity) throws -> [UInt8] {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width), pixelsHigh: Int(view.bounds.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: Int(view.bounds.width) * 4, bitsPerPixel: 32
        ))
        let graphics = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = graphics
        graphics.cgContext.setFillColor(NSColor.white.cgColor)
        graphics.cgContext.fill(view.bounds)
        graphics.cgContext.textMatrix = textMatrix
        view.draw(view.bounds)
        #expect(graphics.cgContext.textMatrix == textMatrix)
        return Array(UnsafeBufferPointer(start: try #require(bitmap.bitmapData),
                                         count: bitmap.bytesPerRow * bitmap.pixelsHigh))
    }
}
