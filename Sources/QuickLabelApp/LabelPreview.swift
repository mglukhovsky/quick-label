import AppKit
import QuickLabelCore
import SwiftUI

struct LabelPaddingGuides: Equatable {
    let horizontalMillimeters: Double
    let verticalMillimeters: Double
    let offsetMillimeters: Double

    func contentRect(for layout: LabelLayout) -> CGRect {
        let feedInset = CGFloat(BrotherRasterPage.feedMarginDots + 1) / 5
        let headInset = (layout.pageHeightPoints - layout.printableHeightPoints) / 2
        let horizontal = min(layout.pageWidthPoints / 2, max(feedInset, CGFloat(horizontalMillimeters * 72 / 25.4)))
        let vertical = min(layout.pageHeightPoints / 2, max(headInset, CGFloat(verticalMillimeters * 72 / 25.4)))
        return CGRect(x: horizontal, y: vertical,
                      width: max(0, layout.pageWidthPoints - 2 * horizontal),
                      height: max(0, layout.pageHeightPoints - 2 * vertical))
    }

    func offsetMarkerY(for layout: LabelLayout) -> CGFloat {
        layout.pageHeightPoints / 2 + CGFloat((offsetMillimeters * 360 / 25.4).rounded() / 5)
    }
}

struct LabelPreview: NSViewRepresentable {
    let layout: LabelLayout
    let paddingGuides: LabelPaddingGuides?

    func makeNSView(context: Context) -> LabelPreviewView {
        let view = LabelPreviewView()
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: LabelPreviewView, context: Context) {
        view.labelLayout = layout
        view.paddingGuides = paddingGuides
    }
}

final class LabelPreviewView: NSView {
    var labelLayout: LabelLayout? {
        didSet { needsDisplay = true }
    }
    var paddingGuides: LabelPaddingGuides? {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let layout = labelLayout, let context = NSGraphicsContext.current?.cgContext else { return }
        let available = bounds.insetBy(dx: 10, dy: 10)
        guard available.width > 0, available.height > 0,
              layout.pageWidthPoints.isFinite, layout.pageWidthPoints > 0,
              layout.pageHeightPoints.isFinite, layout.pageHeightPoints > 0 else { return }
        let scale = min(available.width / layout.pageWidthPoints, available.height / layout.pageHeightPoints)
        let originalTextMatrix = context.textMatrix
        context.saveGState()
        defer {
            context.restoreGState()
            context.textMatrix = originalTextMatrix
        }
        // AppKit can supply a flipped text matrix; CoreText draws in label coordinates.
        context.textMatrix = .identity
        context.translateBy(
            x: bounds.midX - layout.pageWidthPoints * scale / 2,
            y: bounds.midY - layout.pageHeightPoints * scale / 2
        )
        context.scaleBy(x: scale, y: scale)
        LabelPDFRenderer.draw(layout, in: context)
        context.setStrokeColor(NSColor.separatorColor.cgColor)
        context.setLineWidth(1 / scale)
        context.stroke(CGRect(x: 0, y: 0, width: layout.pageWidthPoints, height: layout.pageHeightPoints))

        if let paddingGuides {
            draw(paddingGuides, for: layout, in: context, scale: scale)
        }
    }

    private func draw(_ guides: LabelPaddingGuides, for layout: LabelLayout, in context: CGContext, scale: CGFloat) {
        let accent = NSColor.controlAccentColor.cgColor
        context.setStrokeColor(accent)
        context.setLineWidth(1 / scale)
        context.setLineCap(.round)
        context.setLineDash(phase: 0, lengths: [1 / scale, 3 / scale])
        context.stroke(guides.contentRect(for: layout))
        context.setLineDash(phase: 0, lengths: [])

        let x = layout.pageWidthPoints - 4 / scale
        let center = layout.pageHeightPoints / 2
        let target = guides.offsetMarkerY(for: layout)
        let markerSize = 4 / scale
        context.move(to: CGPoint(x: x, y: center))
        context.addLine(to: CGPoint(x: x, y: target))
        context.strokePath()
        context.setStrokeColor(NSColor.secondaryLabelColor.cgColor)
        context.move(to: CGPoint(x: x - markerSize, y: center))
        context.addLine(to: CGPoint(x: x + markerSize, y: center))
        context.strokePath()
        context.setFillColor(accent)
        context.move(to: CGPoint(x: x - markerSize, y: target))
        context.addLine(to: CGPoint(x: x + markerSize, y: target + markerSize))
        context.addLine(to: CGPoint(x: x + markerSize, y: target - markerSize))
        context.closePath()
        context.fillPath()
    }
}
