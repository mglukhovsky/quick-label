import AppKit
import CoreText
import PDFKit
import Testing
@testable import QuickLabelCore

struct LabelDraftTests {
    @Test
    func swappingConverterEndpointsReversesOnlyOneWayDirections() {
        var draft = LabelDraft()
        draft.leftEndpoint = "USB-A"
        draft.rightEndpoint = "USB-C"
        draft.direction = .right
        draft.swapEndpoints()
        #expect(draft.leftEndpoint == "USB-C")
        #expect(draft.rightEndpoint == "USB-A")
        #expect(draft.direction == .left)

        draft.direction = .both
        draft.swapEndpoints()
        #expect(draft.direction == .both)
    }

    @Test(arguments: LabelDirection.allCases)
    func verticalConverterKeepsTextHorizontalAndPreservesDirectionWhenSwapped(direction: LabelDirection) throws {
        let symbols: [LabelDirection: String] = [.both: "↕", .right: "↓", .left: "↑"]
        let swappedSymbols: [LabelDirection: String] = [.both: "↕", .right: "↑", .left: "↓"]
        var draft = LabelDraft()
        draft.converterVerticalLayout = true
        draft.direction = direction
        draft.tapeWidth = .mm36
        draft.autoFontSize = false
        draft.fontSize = 12
        draft.italic = true
        draft.underline = true
        let layout = LabelLayoutEngine.layout(for: draft)
        #expect(layout.lines.map(\.text) == ["USB-A", try #require(symbols[direction]), "USB-C"])
        #expect(layout.lines.map(\.font.pointSize) == [12, 18, 12])
        #expect(layout.lines.map(\.underline) == [true, false, true])
        #expect(layout.lines.map {
            NSFontManager.shared.traits(of: $0.font).contains(.italicFontMask)
        } == [true, false, true])
        #expect(try !pdfInkBounds(LabelPDFRenderer.render(layout)).rows.isEmpty)
        #expect(try JSONDecoder().decode(LabelDraft.self, from: JSONEncoder().encode(draft)) == draft)

        draft.swapEndpoints()
        #expect(LabelLayoutEngine.layout(for: draft).lines.map(\.text)
                == ["USB-C", try #require(swappedSymbols[direction]), "USB-A"])
        draft.swapEndpoints()
        draft.converterVerticalLayout = false
        let horizontal = LabelLayoutEngine.layout(for: draft)
        #expect(horizontal.lines.map(\.text) == ["USB-A \(direction.rawValue) USB-C"])
        #expect(layout.lengthMillimeters < horizontal.lengthMillimeters)

        draft.converterVerticalLayout = true
        draft.tapeWidth = .mm6
        #expect(LabelLayoutEngine.layout(for: draft).overflowsTape)
        #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
    }

    @Test(arguments: TapeWidth.allCases, LabelTypeface.allCases)
    func verticalConverterFitsPrintableBoundsWithAutomaticSizing(width: TapeWidth, typeface: LabelTypeface) throws {
        var draft = LabelDraft()
        draft.converterVerticalLayout = true
        draft.tapeWidth = width
        draft.typeface = typeface
        if LabelLayoutEngine.layout(for: draft).overflowsTape {
            #expect(width == .mm3_5)
            #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
            draft.verticalPaddingMillimeters = 0
        }
        #expect(!LabelLayoutEngine.layout(for: draft).overflowsTape)
        let fonts = LabelLayoutEngine.layout(for: draft).lines.map(\.font.pointSize)
        #expect(abs(fonts[1] - fonts[0] * 1.5) < 0.0001)
        #expect(fonts[0] == fonts[2])
        let raster = try BrotherRasterRenderer.render(draft, verticalOffsetMillimeters: draft.verticalOffsetMillimeters)
        #expect(!rasterInk(raster).isEmpty)
    }

    @Test(arguments: [true, false])
    func verticalArrowSizeOverrideStaysFixedAndCanReturnToAutomatic(autoSize: Bool) throws {
        var draft = LabelDraft()
        draft.converterVerticalLayout = true
        draft.tapeWidth = .mm36
        draft.autoFontSize = autoSize
        draft.fontSize = 12
        let original = try BrotherRasterRenderer.render(draft)
        draft.converterArrowFontSize = 20.5
        let restored = try JSONDecoder().decode(LabelDraft.self, from: JSONEncoder().encode(draft))
        #expect(restored == draft)
        #expect(LabelLayoutEngine.layout(for: restored).lines[1].font.pointSize == 20.5)
        #expect(try BrotherRasterRenderer.render(restored).rasterLines != original.rasterLines)
        #expect(try !pdfInkBounds(LabelPDFRenderer.render(LabelLayoutEngine.layout(for: restored))).rows.isEmpty)

        draft.fontSize = 9
        draft.tapeWidth = .mm24
        let overridden = LabelLayoutEngine.layout(for: draft)
        #expect(overridden.lines[1].font.pointSize == 20.5)
        #expect(!overridden.overflowsTape)
        #expect(try !BrotherRasterRenderer.render(draft).rasterLines.isEmpty)
        draft.converterArrowFontSize = nil
        let automatic = LabelLayoutEngine.layout(for: draft)
        #expect(abs(automatic.lines[1].font.pointSize - automatic.lines[0].font.pointSize * 1.5) < 0.0001)
    }

    @Test
    func oversizedFixedArrowBlocksVerticalOutputButDoesNotAffectHorizontalLabels() throws {
        var draft = LabelDraft()
        draft.tapeWidth = .mm6
        let original = try BrotherRasterRenderer.render(draft)
        draft.converterArrowFontSize = 72
        #expect(try BrotherRasterRenderer.render(draft).rasterLines == original.rasterLines)
        draft.converterVerticalLayout = true
        #expect(LabelLayoutEngine.layout(for: draft).overflowsTape)
        #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
    }

    @Test(arguments: [0.0, 5.9, 72.1, Double.infinity, Double.nan])
    func invalidArrowSizesCannotBeLoadedOrPrinted(size: Double) throws {
        var draft = LabelDraft()
        draft.basicLines = []
        draft.converterVerticalLayout = true
        draft.converterArrowFontSize = size
        #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
        if size.isFinite {
            let data = try JSONEncoder().encode(draft)
            #expect(throws: BrotherPrinterError.self) { try JSONDecoder().decode(LabelDraft.self, from: data) }
        }
    }

    @Test(arguments: [false, true], [-1.0, 1.0])
    func arrowOffsetMovesOnlyConnectorInkInPDFAndRaster(vertical: Bool, offset: Double) throws {
        for typeface in LabelTypeface.allCases {
            var draft = LabelDraft()
            draft.converterVerticalLayout = vertical
            draft.leftEndpoint = "e\u{301}↔OO       "
            draft.rightEndpoint = "       e\u{301}↔OO"
            draft.tapeWidth = .mm36
            draft.typeface = typeface
            draft.autoFontSize = false
            draft.fontSize = 12
            draft.italic = true
            draft.letterSpacingPoints = -0.25
            draft.lineSpacingPoints = 8
            let originalLayout = LabelLayoutEngine.layout(for: draft)
            let originalRaster = try BrotherRasterRenderer.render(draft)
            let originalPDF = try pdfInk(LabelPDFRenderer.render(originalLayout))
            draft.converterArrowOffsetPoints = offset
            let shiftedLayout = LabelLayoutEngine.layout(for: draft)
            #expect(shiftedLayout.pageWidthPoints == originalLayout.pageWidthPoints)
            #expect(shiftedLayout.baseFontSize == originalLayout.baseFontSize)
            #expect(try JSONDecoder().decode(LabelDraft.self, from: JSONEncoder().encode(draft)) == draft)

            let arrowFont = originalLayout.lines[vertical ? 1 : 0].font.pointSize
            let halfBand = Int(ceil(arrowFont * 5 * (vertical ? 0.7 : 1)))
            let baseRasterInk = rasterInk(originalRaster)
            let arrowRasterInk = baseRasterInk.filter {
                vertical ? abs($0 % 560 - 272) < halfBand
                    : abs($0 / 560 - originalRaster.rasterCount / 2) < halfBand
            }
            #expect(!arrowRasterInk.isEmpty)
            #expect(arrowRasterInk.count < baseRasterInk.count)
            let rasterDelta = Int(offset * 5) * (vertical ? 1 : 560)
            let expectedRaster = baseRasterInk.subtracting(arrowRasterInk)
                .union(arrowRasterInk.map { $0 + rasterDelta })
            let shiftedRaster = try BrotherRasterRenderer.render(draft)
            #expect(shiftedRaster.rasterCount == originalRaster.rasterCount)
            #expect(rasterInk(shiftedRaster).symmetricDifference(expectedRaster).count == 0)

            let arrowPDFInk = originalPDF.pixels.filter {
                vertical ? abs($0 / originalPDF.width - originalPDF.height / 2) < halfBand
                    : abs($0 % originalPDF.width - originalPDF.width / 2) < halfBand
            }
            #expect(!arrowPDFInk.isEmpty)
            #expect(arrowPDFInk.count < originalPDF.pixels.count)
            let pdfDelta = Int(offset * 5) * (vertical ? originalPDF.width : 1)
            let expectedPDF = originalPDF.pixels.subtracting(arrowPDFInk)
                .union(arrowPDFInk.map { $0 + pdfDelta })
            let shiftedPDF = try pdfInk(LabelPDFRenderer.render(shiftedLayout))
            #expect(shiftedPDF.width == originalPDF.width)
            #expect(shiftedPDF.height == originalPDF.height)
            #expect(shiftedPDF.pixels.symmetricDifference(expectedPDF).count == 0)

            draft.underline = true
            let shiftedUnderline = rasterInk(try BrotherRasterRenderer.render(draft))
                .subtracting(rasterInk(shiftedRaster))
            draft.converterArrowOffsetPoints = 0
            let originalUnderline = rasterInk(try BrotherRasterRenderer.render(draft)).subtracting(baseRasterInk)
            #expect(!originalUnderline.isEmpty)
            #expect(shiftedUnderline == originalUnderline)
            draft.underline = false
            #expect(try BrotherRasterRenderer.render(draft).rasterLines == originalRaster.rasterLines)
        }
    }

    @Test(arguments: [false, true], [false, true])
    func verticalArrowOffsetKeepsCustomSizeAndHandlesBlankEndpoints(leftBlank: Bool, rightBlank: Bool) throws {
        var draft = LabelDraft()
        draft.converterVerticalLayout = true
        draft.leftEndpoint = leftBlank ? "" : "TOP"
        draft.rightEndpoint = rightBlank ? "" : "END"
        draft.tapeWidth = .mm36
        draft.converterArrowFontSize = 18
        draft.lineSpacingPoints = 12
        let original = try BrotherRasterRenderer.render(draft)
        let originalInk = rasterInk(original)
        let rows = Set(originalInk.map { $0 % 560 }).sorted()
        var bands: [ClosedRange<Int>] = []
        for row in rows {
            if let last = bands.last, last.upperBound + 1 == row {
                bands[bands.count - 1] = last.lowerBound...row
            } else {
                bands.append(row...row)
            }
        }
        #expect(bands.count == 1 + (leftBlank ? 0 : 1) + (rightBlank ? 0 : 1))
        let arrowRows = try #require(bands.dropFirst(leftBlank ? 0 : 1).first)
        let arrowInk = originalInk.filter { arrowRows.contains($0 % 560) }
        draft.converterArrowOffsetPoints = 2
        let shifted = try BrotherRasterRenderer.render(draft)
        #expect(shifted.rasterCount == original.rasterCount)
        let expected = originalInk.subtracting(arrowInk).union(arrowInk.map { $0 + 10 })
        #expect(rasterInk(shifted).symmetricDifference(expected).count == 0)
    }

    @Test(arguments: [false, true], [-72.0, 72.0])
    func arrowOffsetOutsidePrintableBoundsBlocksExportAndPrint(vertical: Bool, offset: Double) throws {
        var draft = LabelDraft()
        draft.autoFontSize = false
        draft.fontSize = 6
        draft.converterVerticalLayout = vertical
        let original = LabelLayoutEngine.layout(for: draft)
        draft.converterArrowOffsetPoints = offset
        let shifted = LabelLayoutEngine.layout(for: draft)
        #expect(shifted.pageWidthPoints == original.pageWidthPoints)
        #expect(throws: BrotherPrinterError.self) { try LabelPDFRenderer.render(shifted) }
        #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }

        draft.template = .basicText
        #expect(try !BrotherRasterRenderer.render(draft).rasterLines.isEmpty)
    }

    @Test(arguments: [-72.1, 72.1, Double.infinity, Double.nan])
    func invalidArrowOffsetsCannotBeLoadedOrPrinted(offset: Double) throws {
        var draft = LabelDraft()
        draft.converterArrowOffsetPoints = offset
        #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
        if offset.isFinite {
            let data = try JSONEncoder().encode(draft)
            #expect(throws: BrotherPrinterError.self) { try JSONDecoder().decode(LabelDraft.self, from: data) }
        }
    }

    @Test
    func arrowOffsetReservesOneRasterDotAtFeedBoundary() throws {
        var draft = LabelDraft()
        draft.leftEndpoint = ""
        draft.rightEndpoint = ""
        draft.autoFontSize = false
        draft.fontSize = 12
        draft.converterArrowOffsetPoints = 1
        let layout = LabelLayoutEngine.layout(for: draft)
        let line = try #require(layout.lines.first)
        let arrow = try #require(line.offsetArrowInkBounds)
        let originX = (layout.pageWidthPoints - CGFloat(CTLineGetTypographicBounds(line.coreTextLine, nil, nil, nil))) / 2
        let feedMargin = CGFloat(BrotherRasterPage.feedMarginDots) / 5
        let printableRight = (layout.pageWidthPoints * 5).rounded() / 5 - feedMargin
        draft.converterArrowOffsetPoints += Double(printableRight - originX - arrow.maxX)
        #expect(throws: BrotherPrinterError.self) {
            try LabelPDFRenderer.render(LabelLayoutEngine.layout(for: draft))
        }
        #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }

        draft.converterArrowOffsetPoints -= 0.201
        let page = try BrotherRasterRenderer.render(draft)
        #expect(try #require(rasterInk(page).map { $0 / 560 }.max()) < page.rasterCount - 1)
        #expect(try !LabelPDFRenderer.render(LabelLayoutEngine.layout(for: draft)).isEmpty)
    }

    @Test
    func lineSpacingChangesPrintedGapAndAutomaticSizingAndPersists() throws {
        var draft = LabelDraft()
        draft.template = .basicText
        draft.basicLines = [BasicTextLine(text: "LINE ONE"), BasicTextLine(text: "LINE TWO")]
        draft.tapeWidth = .mm36
        draft.autoFontSize = false
        draft.fontSize = 10
        draft.lineSpacingPoints = 0
        let compact = LabelLayoutEngine.layout(for: draft)
        let compactBounds = try pdfInkBounds(LabelPDFRenderer.render(compact))
        let compactRaster = try BrotherRasterRenderer.render(draft)
        draft.lineSpacingPoints = 6
        let expanded = LabelLayoutEngine.layout(for: draft)
        let expandedBounds = try pdfInkBounds(LabelPDFRenderer.render(expanded))
        #expect(expandedBounds.rows.count - compactBounds.rows.count == 30)
        #expect(expanded.lines.map(\.font.pointSize) == compact.lines.map(\.font.pointSize))
        #expect(try BrotherRasterRenderer.render(draft).rasterLines != compactRaster.rasterLines)
        draft.letterSpacingPoints = -0.5
        #expect(try JSONDecoder().decode(LabelDraft.self, from: JSONEncoder().encode(draft)) == draft)

        draft.autoFontSize = true
        let spacedFont = LabelLayoutEngine.layout(for: draft).baseFontSize
        draft.lineSpacingPoints = 0
        #expect(LabelLayoutEngine.layout(for: draft).baseFontSize > spacedFont)
        draft.lineSpacingPoints = nil
        #expect(LabelLayoutEngine.layout(for: draft).lineSpacingPoints == 1.5)
        draft.lineSpacingPoints = 72
        draft.tapeWidth = .mm6
        #expect(LabelLayoutEngine.layout(for: draft).overflowsTape)
        #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
    }

    @Test
    func trackingNarrowsTextWithoutScalingGlyphsOrAddingTrailingSpace() throws {
        var draft = LabelDraft()
        draft.template = .basicText
        draft.basicLines = [BasicTextLine(text: "TRACKING-WIDTH", bold: false)]
        draft.tapeWidth = .mm24
        draft.typeface = .monospaced
        draft.autoFontSize = false
        draft.fontSize = 18
        let original = LabelLayoutEngine.layout(for: draft)
        let originalRaster = try BrotherRasterRenderer.render(draft)
        draft.letterSpacingPoints = -0.5
        let tracked = LabelLayoutEngine.layout(for: draft)
        let originalAdvance = CTLineGetTypographicBounds(original.lines[0].coreTextLine, nil, nil, nil)
        let trackedAdvance = CTLineGetTypographicBounds(tracked.lines[0].coreTextLine, nil, nil, nil)
        #expect(abs(originalAdvance - trackedAdvance - 6.5) < 0.001)
        #expect(original.lines[0].font == tracked.lines[0].font)
        #expect(tracked.lengthMillimeters < original.lengthMillimeters)
        #expect(try BrotherRasterRenderer.render(draft).rasterLines != originalRaster.rasterLines)
        let originalBounds = try pdfInkBounds(LabelPDFRenderer.render(original))
        let trackedBounds = try pdfInkBounds(LabelPDFRenderer.render(tracked))
        #expect(trackedBounds.columns.count < originalBounds.columns.count)
        draft.letterSpacingPoints = 0
        #expect(try BrotherRasterRenderer.render(draft).rasterLines == originalRaster.rasterLines)

        draft.basicLines[0].text = "e\u{301}"
        let singleCharacter = try BrotherRasterRenderer.render(draft)
        draft.letterSpacingPoints = -0.5
        #expect(try BrotherRasterRenderer.render(draft).rasterLines == singleCharacter.rasterLines)

        draft.template = .converter
        draft.converterVerticalLayout = true
        let trackedArrow = LabelLayoutEngine.layout(for: draft).lines[1]
        draft.letterSpacingPoints = 0
        let originalArrow = LabelLayoutEngine.layout(for: draft).lines[1]
        #expect(trackedArrow.widthPoints == originalArrow.widthPoints)
    }

    @Test
    func invalidTypographySpacingCannotBeLoadedOrPrinted() throws {
        let invalid: [(Double?, Double)] = [
            (-0.1, 0), (72.1, 0), (.infinity, 0), (.nan, 0),
            (nil, -5.1), (nil, 20.1), (nil, .infinity), (nil, .nan)
        ]
        for (lineSpacing, letterSpacing) in invalid {
            var draft = LabelDraft()
            draft.lineSpacingPoints = lineSpacing
            draft.letterSpacingPoints = letterSpacing
            #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
            if (lineSpacing?.isFinite ?? true) && letterSpacing.isFinite {
                let data = try JSONEncoder().encode(draft)
                #expect(throws: BrotherPrinterError.self) { try JSONDecoder().decode(LabelDraft.self, from: data) }
            }
        }
    }

    @Test
    func automaticLayoutUsesTapeWidthAndFitsTheTextAcrossIt() {
        var draft = LabelDraft()
        draft.template = .basicText
        draft.basicLines = [BasicTextLine(text: "MONOLITH")]
        draft.tapeWidth = .mm12
        draft.autoFontSize = true

        let layout = LabelLayoutEngine.layout(for: draft)

        #expect(layout.pageHeightPoints > 0)
        #expect(layout.lengthMillimeters > 4)
        #expect(!layout.overflowsTape)
    }

    @Test
    func automaticSizingFitsEveryTemplateOnEverySupportedTapeWidth() {
        var draft = LabelDraft()
        draft.autoFontSize = true

        for width in TapeWidth.allCases {
            draft.tapeWidth = width
            let expectedHeight = CGFloat(width.millimeters * 72 / 25.4)
            #expect(abs(LabelLayoutEngine.layout(for: draft).pageHeightPoints - expectedHeight) < 0.001)
            for template in LabelTemplate.allCases {
                draft.template = template
                #expect(!LabelLayoutEngine.layout(for: draft).overflowsTape)
            }
        }
    }

    @Test
    func oversizedExplicitFontIsFlaggedForNarrowTape() {
        var draft = LabelDraft()
        draft.template = .basicText
        draft.basicLines = [BasicTextLine(text: "FIRST LINE"), BasicTextLine(text: "SECOND LINE")]
        draft.tapeWidth = .mm3_5
        draft.autoFontSize = false
        draft.fontSize = 48

        #expect(LabelLayoutEngine.layout(for: draft).overflowsTape)
    }

    @Test
    func exportedPDFUsesTheCalculatedActualSize() throws {
        let layout = LabelLayoutEngine.layout(for: LabelDraft())
        let data = try LabelPDFRenderer.render(layout)
        let document = try #require(PDFDocument(data: data))
        let page = try #require(document.page(at: 0))
        let bounds = page.bounds(for: .mediaBox)

        #expect(abs(bounds.width - layout.pageWidthPoints) < 0.1)
        #expect(abs(bounds.height - layout.pageHeightPoints) < 0.1)
    }

    @Test(arguments: TapeWidth.allCases, LabelTypeface.allCases)
    func rasterFitsTheHeadForEveryTapeAndTemplate(width: TapeWidth, typeface: LabelTypeface) throws {
        var draft = LabelDraft()
        draft.basicLines = ["First line", "Second line"].map { BasicTextLine(text: $0) }
        draft.tapeWidth = width
        draft.typeface = typeface
        for template in LabelTemplate.allCases {
            draft.template = template
            let page = try BrotherRasterRenderer.render(draft)
            let layout = LabelLayoutEngine.layout(for: draft)
            #expect(layout.lengthMillimeters >= 27)
            #expect(page.rasterCount + 28 == Int((layout.pageWidthPoints * 5).rounded()))
            #expect(page.rasterLines.count == page.rasterCount * 73)
            let bytes = [UInt8](page.rasterLines)
            var ink = 0
            var pinsFit = true
            for row in 0..<page.rasterCount {
                let offset = row * 73
                #expect(Array(bytes[offset..<(offset + 3)]) == [0x47, 70, 0])
                for pin in 0..<560 where bytes[offset + 3 + pin / 8] & UInt8(1 << (7 - pin % 8)) != 0 {
                    ink += 1
                    pinsFit = pinsFit && (width.printHeadOffset..<(width.printHeadOffset + width.printableDots)).contains(pin)
                }
            }
            #expect(pinsFit)
            #expect(ink > 0)
        }
    }

    @Test
    func rasterCommandsDescribeCopiesAndCuttingWithoutDuplicatingRasterData() throws {
        var draft = LabelDraft()
        draft.tapeWidth = .mm3_5
        let raster = try BrotherRasterRenderer.render(draft)
        let single = try raster.commands(copyIndex: 0, copies: 1, cutMode: .individual)
        let first = try raster.commands(copyIndex: 0, copies: 3, cutMode: .peelStrip)
        let middle = try raster.commands(copyIndex: 1, copies: 3, cutMode: .peelStrip)
        let last = try raster.commands(copyIndex: 2, copies: 3, cutMode: .peelStrip)
        #expect(single.data[13] == 4)
        #expect(Int(single.data[15]) + Int(single.data[16]) * 256 == raster.rasterCount)
        #expect(single.data[19] == 2)
        #expect(first.data[19] == 0)
        #expect(middle.data[19] == 1)
        #expect(last.data[19] == 2)
        #expect(single.data[32] == 0x08)
        #expect(first.data[32] == 0x04)
        #expect(last.data[32] == 0x0C)
        #expect(first.printCommand == 0x0C)
        #expect(single.printCommand == 0x1A)
        #expect(last.printCommand == 0x1A)
        #expect(single.data.count == 40 + raster.rasterCount * 73)
        #expect(throws: BrotherPrinterError.self) {
            try raster.commands(copyIndex: 0, copies: 0, cutMode: .individual)
        }
        draft.basicLines = [BasicTextLine(text: String(repeating: "W", count: 10_000))]
        draft.template = .basicText
        #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
    }

    @Test
    func statusFramingAndMediaValidationFailClosed() throws {
        var decoder = BrotherStatusDecoder()
        let packet = statusPacket()
        #expect(try decoder.append(Data(packet.prefix(7))).isEmpty)
        let statuses = try decoder.append(Data(packet.dropFirst(7)) + packet)
        #expect(statuses.count == 2)
        try statuses[0].validateMedia(expected: .mm12)
        #expect(throws: BrotherPrinterError.self) { try statuses[0].validateMedia(expected: .mm24) }
        #expect(throws: BrotherPrinterError.self) {
            try BrotherStatus(packet: statusPacket(width: 0, media: 0)).validateMedia()
        }
        #expect(throws: BrotherPrinterError.self) {
            try BrotherStatus(packet: statusPacket(media: 3)).validateMedia()
        }
        #expect(try BrotherStatus(packet: statusPacket(width: 4)).tapeWidth == .mm3_5)
        #expect(try BrotherStatus(packet: statusPacket(width: 3)).tapeWidth == nil)
        var invalid = packet
        invalid[4] = 0x71
        #expect(throws: BrotherPrinterError.self) { try decoder.append(invalid) }
    }

    @Test
    func completionRequiresPrintingAndAcknowledgmentNotJustSuccessfulWrites() throws {
        var completion = BrotherPageCompletion()
        let printed = try BrotherStatus(packet: statusPacket(type: 1, phase: 1))
        try completion.accept(printed)
        completion.didSubmitPrintCommand()
        completion.didFinishSending()
        #expect(!completion.isComplete)
        try completion.accept(printed)
        #expect(!completion.isComplete)
        try completion.accept(BrotherStatus(packet: statusPacket(type: 6, phase: 1)))
        try completion.accept(printed)
        #expect(completion.isComplete)
        #expect(!completion.canSendNextPage)
        try completion.accept(BrotherStatus(packet: statusPacket(type: 6)))
        #expect(completion.canSendNextPage)
        #expect(throws: BrotherPrinterError.self) {
            try completion.accept(BrotherStatus(packet: statusPacket(type: 1, error: 4)))
        }

        var earlyAcknowledgment = BrotherPageCompletion()
        earlyAcknowledgment.didSubmitPrintCommand()
        try earlyAcknowledgment.accept(BrotherStatus(packet: statusPacket(type: 6, phase: 1)))
        try earlyAcknowledgment.accept(printed)
        #expect(!earlyAcknowledgment.isComplete)
        earlyAcknowledgment.didFinishSending()
        #expect(earlyAcknowledgment.isComplete)
    }

    @Test
    func oldDraftsDefaultToIndividualCutsAndNewCuttingSettingsRoundTrip() throws {
        var draft = LabelDraft()
        let oldData = try JSONEncoder().encode(draft)
        #expect(!String(decoding: oldData, as: UTF8.self).contains("storedCutMode"))
        #expect(try JSONDecoder().decode(LabelDraft.self, from: oldData).cutMode == .individual)
        draft.cutMode = .peelStrip
        let data = try JSONEncoder().encode(draft)
        #expect(try JSONDecoder().decode(LabelDraft.self, from: data).cutMode == .peelStrip)
    }

    @Test
    func perLabelOffsetsPersistAndChangingTapeLoadsThatWidthsDefault() throws {
        var draft = LabelDraft()
        #expect(draft.verticalOffsetMillimeters == -0.6)
        draft.verticalOffsetMillimeters = -0.7
        let restored = try JSONDecoder().decode(LabelDraft.self, from: JSONEncoder().encode(draft))
        #expect(restored.verticalOffsetMillimeters == -0.7)
        #expect(LabelDraft().verticalOffsetMillimeters == -0.6)
        draft.tapeWidth = .mm12
        #expect(draft.verticalOffsetMillimeters == -0.7)
        for width in TapeWidth.allCases where width != .mm12 {
            draft.tapeWidth = width
            #expect(draft.verticalOffsetMillimeters == 0)
            draft.verticalOffsetMillimeters = -0.7
        }
        draft.tapeWidth = .mm12
        #expect(draft.verticalOffsetMillimeters == -0.6)
    }

    @Test
    func decorationsPersistAndChangePrintedInk() throws {
        var draft = LabelDraft()
        draft.template = .basicText
        draft.basicLines = [BasicTextLine(text: "Decorations")]
        draft.autoFontSize = false
        draft.fontSize = 12
        let original = try BrotherRasterRenderer.render(draft).rasterLines
        for decoration in [\BasicTextLine.italic, \BasicTextLine.underline] {
            draft.basicLines[0][keyPath: decoration] = true
            let restored = try JSONDecoder().decode(LabelDraft.self, from: JSONEncoder().encode(draft))
            #expect(restored.basicLines[0][keyPath: decoration])
            #expect(try BrotherRasterRenderer.render(restored).rasterLines != original)
            let line = try #require(LabelLayoutEngine.layout(for: restored).lines.first)
            #expect(!line.inkBounds.isNull)
            if decoration == \BasicTextLine.italic {
                #expect(NSFontManager.shared.traits(of: line.font).contains(.italicFontMask))
            }
            draft.basicLines[0][keyPath: decoration] = false
        }
    }

    @Test(arguments: [LabelTemplate.basicText, .titleDetail], LabelTypeface.allCases)
    func rowDecorationsRemainIndependentInSavedLabelsAndRendering(template: LabelTemplate, typeface: LabelTypeface) throws {
        var draft = LabelDraft()
        draft.template = template
        draft.typeface = typeface
        draft.tapeWidth = .mm24
        draft.autoFontSize = false
        draft.fontSize = 12
        draft.italic = true
        draft.underline = true
        draft.basicLines = [
            BasicTextLine(text: "First", fontSize: 10, italic: true),
            BasicTextLine(text: "Second", underline: true)
        ]
        draft.titleItalic = true
        draft.detailUnderline = true
        let restored = try JSONDecoder().decode(LabelDraft.self, from: JSONEncoder().encode(draft))
        #expect(restored == draft)
        let layout = LabelLayoutEngine.layout(for: restored)
        #expect(layout.lines.map {
            NSFontManager.shared.traits(of: $0.font).contains(.italicFontMask) || CTFontGetMatrix($0.font).c != 0
        } == [true, false])
        #expect(layout.lines.map(\.underline) == [false, true])
        let original = try BrotherRasterRenderer.render(restored)
        #expect(try !pdfInkBounds(LabelPDFRenderer.render(layout)).rows.isEmpty)
        draft.basicLines[0].italic = false
        draft.titleItalic = false
        #expect(try BrotherRasterRenderer.render(draft).rasterLines != original.rasterLines)
        draft.basicLines[1].underline = false
        draft.detailUnderline = false
        #expect(LabelLayoutEngine.layout(for: draft).lines.allSatisfy { !$0.underline })
    }

    @Test(arguments: ["Single line", "Two lines", "Basic text", "Title + detail", "Converter"], [true, false])
    func legacyDraftsMigrateWithoutChangingTextOrWeight(template: String, bold: Bool) throws {
        let decorations = bold ? #""italic": true, "underline": true,"# : ""
        let basicRows = template == "Basic text" ? """
            "basicLines": [
                {"id": "00000000-0000-0000-0000-000000000001", "text": "First"},
                {"id": "00000000-0000-0000-0000-000000000002", "text": "Second"}
            ],
        """ : ""
        let data = Data("""
        {
            "template": "\(template)",
            \(basicRows)
            "singleLine": "Solo", "firstLine": "First", "secondLine": "Second",
            "title": "Heading", "detail": "Details",
            "leftEndpoint": "USB-A", "rightEndpoint": "USB-C", "direction": "↔",
            "tapeWidth": 12, "typeface": "System", "fontSize": 18,
            "autoFontSize": true, "bold": \(bold), "copies": 2,
            \(decorations)
            "strikethrough": true
        }
        """.utf8)
        let draft = try JSONDecoder().decode(LabelDraft.self, from: data)
        let expectedText: [String]
        switch template {
        case "Single line": expectedText = ["Solo"]
        case "Two lines", "Basic text": expectedText = ["First", "Second"]
        case "Title + detail": expectedText = ["Heading", "Details"]
        default: expectedText = ["USB-A ↔ USB-C"]
        }
        if template == "Single line" || template == "Two lines" || template == "Basic text" {
            #expect(draft.template == .basicText)
            #expect(draft.basicLines.map(\.text) == expectedText)
            #expect(draft.basicLines.allSatisfy { $0.fontSize == nil })
        }
        #expect(draft.lines.map(\.text) == expectedText)
        #expect(!draft.converterVerticalLayout)
        #expect(draft.converterArrowFontSize == nil)
        #expect(draft.converterArrowOffsetPoints == 0)
        #expect(draft.titleFontSize == nil && draft.detailFontSize == nil)
        #expect(draft.lineSpacingPoints == nil && draft.letterSpacingPoints == 0)
        let layout = LabelLayoutEngine.layout(for: draft)
        #expect(layout.lines.allSatisfy { NSFontManager.shared.traits(of: $0.font).contains(.boldFontMask) == bold })
        #expect(layout.lines.allSatisfy { NSFontManager.shared.traits(of: $0.font).contains(.italicFontMask) == bold })
        #expect(layout.lines.allSatisfy { $0.underline == bold })
        #expect(draft.cutMode == .individual)
        #expect(draft.horizontalPaddingMillimeters == 2)
        #expect(draft.verticalPaddingMillimeters == 1)
        #expect(draft.verticalOffsetMillimeters == -0.6)
        #expect(draft.italic == bold && draft.underline == bold)
        #expect(!String(decoding: try JSONEncoder().encode(draft), as: UTF8.self).contains("strikethrough"))
        #expect(try JSONDecoder().decode(LabelDraft.self, from: JSONEncoder().encode(draft)) == draft)
    }

    @Test(arguments: [true, false])
    func basicTextRowWeightsAreIndependent(firstBold: Bool) throws {
        var draft = LabelDraft()
        draft.template = .basicText
        draft.bold = firstBold
        draft.basicLines = [
            BasicTextLine(text: "First", bold: firstBold),
            BasicTextLine(text: "", bold: firstBold),
            BasicTextLine(text: "Second", bold: !firstBold)
        ]
        let layout = LabelLayoutEngine.layout(for: draft)
        #expect(layout.lines.map(\.text) == ["First", "Second"])
        #expect(NSFontManager.shared.traits(of: layout.lines[0].font).contains(.boldFontMask) == firstBold)
        #expect(NSFontManager.shared.traits(of: layout.lines[1].font).contains(.boldFontMask) == !firstBold)
        #expect(try JSONDecoder().decode(LabelDraft.self, from: JSONEncoder().encode(draft)) == draft)
        let original = try BrotherRasterRenderer.render(draft)
        draft.basicLines[0].bold.toggle()
        #expect(try BrotherRasterRenderer.render(draft).rasterLines != original.rasterLines)
    }

    @Test(arguments: [true, false])
    func basicTextFontOverridesStayFixedWhileOtherRowsInherit(autoSize: Bool) throws {
        var draft = LabelDraft()
        draft.template = .basicText
        draft.tapeWidth = .mm36
        draft.autoFontSize = autoSize
        draft.fontSize = 12
        draft.basicLines = [
            BasicTextLine(text: "Small", bold: false, fontSize: 9),
            BasicTextLine(text: "Inherited"),
            BasicTextLine(text: "Large", fontSize: 16),
            BasicTextLine(text: "  ", fontSize: 48)
        ]
        let layout = LabelLayoutEngine.layout(for: draft)
        #expect(layout.lines.map(\.font.pointSize) == [9, CGFloat(layout.baseFontSize), 16])
        #expect(!layout.overflowsTape)
        if autoSize { #expect(layout.baseFontSize > 12) }
        else { #expect(layout.baseFontSize == 12) }
        let original = try BrotherRasterRenderer.render(draft)
        #expect(try !pdfInkBounds(LabelPDFRenderer.render(layout)).rows.isEmpty)
        let restored = try JSONDecoder().decode(LabelDraft.self, from: JSONEncoder().encode(draft))
        #expect(restored == draft)

        draft.fontSize = 18
        let resized = LabelLayoutEngine.layout(for: draft)
        #expect(resized.lines[0].font.pointSize == 9)
        #expect(resized.lines[2].font.pointSize == 16)
        #expect(resized.lines[1].font.pointSize == CGFloat(autoSize ? layout.baseFontSize : 18))
        draft.basicLines[0].fontSize = nil
        let inherited = LabelLayoutEngine.layout(for: draft)
        #expect(inherited.lines[0].font.pointSize == CGFloat(inherited.baseFontSize))
        #expect(try BrotherRasterRenderer.render(draft).rasterLines != original.rasterLines)
    }

    @Test
    func titleDetailFontOverridesPersistAndStayFixed() throws {
        var draft = LabelDraft()
        draft.template = .titleDetail
        draft.tapeWidth = .mm24
        draft.titleFontSize = 18
        draft.detailFontSize = 9
        let original = try BrotherRasterRenderer.render(draft)
        #expect(LabelLayoutEngine.layout(for: draft).lines.map(\.font.pointSize) == [18, 9])
        #expect(try !pdfInkBounds(LabelPDFRenderer.render(LabelLayoutEngine.layout(for: draft))).rows.isEmpty)
        #expect(try JSONDecoder().decode(LabelDraft.self, from: JSONEncoder().encode(draft)) == draft)

        draft.autoFontSize = false
        draft.fontSize = 20
        #expect(try BrotherRasterRenderer.render(draft).rasterLines == original.rasterLines)
        draft.titleFontSize = nil
        draft.detailFontSize = nil
        let inherited = LabelLayoutEngine.layout(for: draft)
        #expect(abs(inherited.lines[0].font.pointSize - 26) < 0.001)
        #expect(abs(inherited.lines[1].font.pointSize - 14.4) < 0.001)
        #expect(try BrotherRasterRenderer.render(draft).rasterLines != original.rasterLines)

        draft.titleFontSize = 48
        draft.detailFontSize = 48
        draft.autoFontSize = true
        #expect(LabelLayoutEngine.layout(for: draft).overflowsTape)
        #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
    }

    @Test(arguments: [true, false])
    func titleDetailMixedFontSizesScaleOnlyTheUnspecifiedRow(titleIsFixed: Bool) throws {
        var draft = LabelDraft()
        draft.template = .titleDetail
        draft.tapeWidth = .mm24
        let automatic = LabelLayoutEngine.layout(for: draft)
        draft.titleFontSize = titleIsFixed ? 18 : nil
        draft.detailFontSize = titleIsFixed ? nil : 18
        let layout = LabelLayoutEngine.layout(for: draft)
        let fixedIndex = titleIsFixed ? 0 : 1
        let inheritedIndex = titleIsFixed ? 1 : 0
        #expect(layout.lines[fixedIndex].font.pointSize == 18)
        let inheritedSize = CGFloat(layout.baseFontSize) * (titleIsFixed ? 0.72 : 1.3)
        #expect(abs(layout.lines[inheritedIndex].font.pointSize - inheritedSize) < 0.001)
        #expect(layout.baseFontSize != automatic.baseFontSize)
        #expect(!layout.overflowsTape)
        #expect(try !BrotherRasterRenderer.render(draft).rasterLines.isEmpty)
    }

    @Test(arguments: [5.9, 48.1, Double.infinity, Double.nan])
    func invalidTitleDetailFontOverridesCannotLoadOrPrint(size: Double) throws {
        for key in [\LabelDraft.titleFontSize, \LabelDraft.detailFontSize] {
            var draft = LabelDraft()
            draft.template = .titleDetail
            draft.basicLines = []
            draft[keyPath: key] = size
            #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
            if size.isFinite {
                let data = try JSONEncoder().encode(draft)
                #expect(throws: BrotherPrinterError.self) { try JSONDecoder().decode(LabelDraft.self, from: data) }
            }
        }
    }

    @Test
    func allFixedRowsIgnoreGlobalSizingAndOversizedRowsCannotPrint() throws {
        var draft = LabelDraft()
        draft.template = .basicText
        draft.tapeWidth = .mm24
        draft.basicLines = [
            BasicTextLine(text: "First", fontSize: 10),
            BasicTextLine(text: "Second", fontSize: 15)
        ]
        let original = try BrotherRasterRenderer.render(draft)
        draft.autoFontSize = false
        draft.fontSize = 48
        #expect(try BrotherRasterRenderer.render(draft).rasterLines == original.rasterLines)
        draft.autoFontSize = true
        draft.tapeWidth = .mm3_5
        #expect(LabelLayoutEngine.layout(for: draft).lines.map(\.font.pointSize) == [10, 15])
        #expect(LabelLayoutEngine.layout(for: draft).overflowsTape)
        #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
    }

    @Test(arguments: [0.0, 5.9, 48.1, Double.infinity, Double.nan])
    func invalidRowFontOverridesCannotBeLoadedOrPrinted(size: Double) throws {
        var draft = LabelDraft()
        draft.template = .basicText
        draft.basicLines = [BasicTextLine(text: "Invalid size", fontSize: size)]
        #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
        if size.isFinite {
            let data = try JSONEncoder().encode(draft)
            #expect(throws: BrotherPrinterError.self) { try JSONDecoder().decode(LabelDraft.self, from: data) }
        }
    }

    @Test
    func basicTextSupportsMultipleLinesAndRejectsAnOverfullTape() throws {
        var draft = LabelDraft()
        draft.template = .basicText
        draft.basicLines = ["First", "", "Second", "   ", "Third"].map { BasicTextLine(text: $0) }
        let layout = LabelLayoutEngine.layout(for: draft)
        #expect(layout.lines.map(\.text) == ["First", "Second", "Third"])
        #expect(!layout.overflowsTape)
        #expect(Set(layout.lines.map(\.font.pointSize)).count == 1)
        let raster = try BrotherRasterRenderer.render(draft)
        #expect(!rasterInk(raster).isEmpty)
        #expect(try JSONDecoder().decode(LabelDraft.self, from: JSONEncoder().encode(draft)) == draft)

        draft.basicLines = (1...40).map { BasicTextLine(text: "Line \($0)") }
        #expect(LabelLayoutEngine.layout(for: draft).overflowsTape)
        #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
        draft.basicLines = [BasicTextLine(text: "  ")]
        #expect(!draft.hasText)
    }

    @Test(arguments: [true, false])
    func titleAndDetailWeightsAreIndependent(titleBold: Bool) throws {
        var draft = LabelDraft()
        draft.template = .titleDetail
        draft.titleBold = titleBold
        draft.detailBold = !titleBold
        let layout = LabelLayoutEngine.layout(for: draft)
        #expect(NSFontManager.shared.traits(of: layout.lines[0].font).contains(.boldFontMask) == titleBold)
        #expect(NSFontManager.shared.traits(of: layout.lines[1].font).contains(.boldFontMask) == !titleBold)
        #expect(try JSONDecoder().decode(LabelDraft.self, from: JSONEncoder().encode(draft)) == draft)
        #expect(try !BrotherRasterRenderer.render(draft).rasterLines.isEmpty)

        draft.title = ""
        let detailOnly = try #require(LabelLayoutEngine.layout(for: draft).lines.first)
        #expect(NSFontManager.shared.traits(of: detailOnly.font).contains(.boldFontMask) == !titleBold)
    }

    @Test(arguments: [-10, 1, 10])
    func printerCalibrationMovesInkButNotExportedLayout(dots: Int) throws {
        var draft = LabelDraft()
        draft.template = .basicText
        draft.basicLines = [BasicTextLine(text: "Calibration")]
        draft.autoFontSize = false
        draft.fontSize = 8.5
        let layout = LabelLayoutEngine.layout(for: draft)
        let offset = dots == 1 ? 0.1 : Double(dots) * 25.4 / 360
        let original = try BrotherRasterRenderer.render(draft)
        let shifted = try BrotherRasterRenderer.render(draft, verticalOffsetMillimeters: offset)
        #expect(original.rasterCount == shifted.rasterCount)
        let originalInk = rasterInk(original)
        let expectedInk = Set(originalInk.map { $0 - dots })
        #expect(rasterInk(shifted) == expectedInk)

        let export = try LabelPDFRenderer.render(layout)
        let printedPDF = try LabelPDFRenderer.renderForPrinting(layout, verticalOffsetMillimeters: offset)
        let exportedRows = try pdfInkBounds(export).rows
        let printedRows = try pdfInkBounds(printedPDF).rows
        #expect(printedRows.lowerBound == exportedRows.lowerBound - dots)
        #expect(printedRows.upperBound == exportedRows.upperBound - dots)
        #expect(try pdfInkBounds(LabelPDFRenderer.render(layout)).rows == exportedRows)
    }

    @Test
    func paddingAdjustsLengthAndAutomaticSizeAndPersists() throws {
        var draft = LabelDraft()
        draft.template = .basicText
        draft.basicLines = [BasicTextLine(text: "A longer label to measure padding")]
        draft.autoFontSize = false
        draft.fontSize = 18
        let original = LabelLayoutEngine.layout(for: draft)
        draft.horizontalPaddingMillimeters = 1.5
        let narrower = LabelLayoutEngine.layout(for: draft)
        #expect(abs(original.lengthMillimeters - narrower.lengthMillimeters - 1) < 0.0001)
        #expect(original.baseFontSize == narrower.baseFontSize)

        draft.autoFontSize = true
        let paddedSize = LabelLayoutEngine.layout(for: draft).baseFontSize
        draft.verticalPaddingMillimeters = 0
        let tighter = LabelLayoutEngine.layout(for: draft)
        #expect(tighter.baseFontSize > paddedSize)
        #expect(!tighter.overflowsTape)
        #expect(try JSONDecoder().decode(LabelDraft.self, from: JSONEncoder().encode(draft)) == draft)

        draft.verticalPaddingMillimeters = 6
        #expect(LabelLayoutEngine.layout(for: draft).overflowsTape)
        #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
    }

    @Test(arguments: TapeWidth.allCases, LabelTypeface.allCases)
    func zeroPaddingKeepsInkInsideFeedMargins(width: TapeWidth, typeface: LabelTypeface) throws {
        var draft = LabelDraft()
        draft.template = .basicText
        draft.basicLines = [BasicTextLine(text: "jffffWWWffff")]
        draft.tapeWidth = width
        draft.typeface = typeface
        draft.horizontalPaddingMillimeters = 0
        draft.verticalPaddingMillimeters = 0
        let layout = LabelLayoutEngine.layout(for: draft)
        let raster = try BrotherRasterRenderer.render(draft)
        let ink = try pdfInkBounds(LabelPDFRenderer.render(layout))
        #expect(layout.lengthMillimeters >= 27)
        #expect(!layout.overflowsTape)
        #expect(ink.columns.lowerBound >= BrotherRasterPage.feedMarginDots)
        #expect(ink.columns.upperBound < raster.rasterCount + BrotherRasterPage.feedMarginDots)
    }

    @Test
    func invalidPaddingCannotBeLoadedOrPrinted() throws {
        let invalid: [(Double, Double)] = [
            (-0.1, 1), (2, -0.1), (.nan, 1), (.infinity, 1), (2, .infinity), (501, 1), (2, 19)
        ]
        for (horizontal, vertical) in invalid {
            var draft = LabelDraft()
            draft.horizontalPaddingMillimeters = horizontal
            draft.verticalPaddingMillimeters = vertical
            #expect(throws: BrotherPrinterError.self) { try BrotherRasterRenderer.render(draft) }
            if horizontal.isFinite && vertical.isFinite {
                let data = try JSONEncoder().encode(draft)
                #expect(throws: BrotherPrinterError.self) { try JSONDecoder().decode(LabelDraft.self, from: data) }
            }
        }
    }

    @Test
    func invalidOrClippingCalibrationPreventsPrinting() throws {
        var draft = LabelDraft()
        draft.template = .basicText
        draft.basicLines = [BasicTextLine(text: "Test")]
        let layout = LabelLayoutEngine.layout(for: draft)
        for offset in [Double.nan, .infinity, -.infinity, 20, -20] {
            #expect(throws: BrotherPrinterError.self) {
                try BrotherRasterRenderer.render(draft, verticalOffsetMillimeters: offset)
            }
            #expect(throws: BrotherPrinterError.self) {
                try LabelPDFRenderer.renderForPrinting(layout, verticalOffsetMillimeters: offset)
            }
        }
        #expect(try !LabelPDFRenderer.render(layout).isEmpty)
    }

    private func rasterInk(_ page: BrotherRasterPage) -> Set<Int> {
        let bytes = [UInt8](page.rasterLines)
        var ink: Set<Int> = []
        for row in 0..<page.rasterCount {
            for pin in 0..<560 where bytes[row * 73 + 3 + pin / 8] & UInt8(1 << (7 - pin % 8)) != 0 {
                ink.insert(row * 560 + pin)
            }
        }
        return ink
    }

    private func pdfInkBounds(_ data: Data) throws -> (columns: ClosedRange<Int>, rows: ClosedRange<Int>) {
        let image = try pdfInk(data)
        let columns = image.pixels.map { $0 % image.width }
        let rows = image.pixels.map { $0 / image.width }
        return (
            try #require(columns.min())...#require(columns.max()),
            try #require(rows.min())...#require(rows.max())
        )
    }

    private func pdfInk(_ data: Data) throws -> (width: Int, height: Int, pixels: Set<Int>) {
        let provider = try #require(CGDataProvider(data: data as CFData))
        let document = try #require(CGPDFDocument(provider))
        let page = try #require(document.page(at: 1))
        let size = page.getBoxRect(.mediaBox).size
        let width = Int(ceil(size.width * 5))
        let height = Int(ceil(size.height * 5))
        var pixels = [UInt8](repeating: 255, count: width * height)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ))
            context.scaleBy(x: 5, y: 5)
            context.drawPDFPage(page)
        }
        return (width, height, Set(pixels.indices.filter { pixels[$0] < 128 }))
    }

    private func statusPacket(width: UInt8 = 12, media: UInt8 = 1, type: UInt8 = 0,
                              phase: UInt8 = 0, error: UInt8 = 0) -> Data {
        var bytes = [UInt8](repeating: 0, count: 32)
        bytes.replaceSubrange(0..<5, with: [0x80, 0x20, 0x42, 0x30, 0x78])
        bytes[8] = error
        bytes[10] = width
        bytes[11] = media
        bytes[18] = type
        bytes[19] = phase
        return Data(bytes)
    }
}
