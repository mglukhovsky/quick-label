import AppKit
import PDFKit
import SwiftUI
import QuickLabelCore

private struct SavedPreset: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var draft: LabelDraft
}

private struct RecentLabel: Codable, Equatable, Identifiable {
    var id: UUID
    var title: String
    var draft: LabelDraft
}

struct ContentView: View {
    private enum PaddingField: Hashable { case horizontal, vertical, offset }

    @Environment(BluetoothPrinter.self) private var bluetooth
    @State private var draft = Self.loadDraft()
    @State private var presets = Self.load([SavedPreset].self, from: "savedPresets") ?? []
    @State private var recents = Self.load([RecentLabel].self, from: "recentLabels") ?? []
    @State private var isFontSizeEntryValid = true
    @State private var isTitleFontSizeEntryValid = true
    @State private var isDetailFontSizeEntryValid = true
    @State private var isArrowFontSizeEntryValid = true
    @State private var isArrowOffsetEntryValid = true
    @State private var isLineSpacingEntryValid = true
    @State private var isLetterSpacingEntryValid = true
    @State private var invalidRowFontSizeIDs: Set<UUID> = []
    @State private var isVerticalOffsetEntryValid = true
    @State private var isHorizontalPaddingEntryValid = true
    @State private var isVerticalPaddingEntryValid = true
    @State private var paddingResetID = UUID()
    @State private var calibrationResetID = UUID()
    @State private var isPaddingHovered = false
    @State private var queues: [PrinterQueue] = []
    @State private var selectedPrinterID = ""
    @State private var outcomeMessage: String?
    @State private var isPrinterMessageError = false
    @State private var showingSavePreset = false
    @State private var showingTapeConfirmation = false
    @State private var showingConnectionReset = false
    @State private var presetName = ""
    @State private var isRefreshing = false
    @State private var isPreparingPrint = false
    @State private var areRecentsExpanded = true
    @FocusState private var focusedBasicLineID: UUID?
    @FocusState private var focusedPaddingField: PaddingField?

    init(errorMessage: String? = nil) {
        _outcomeMessage = State(initialValue: errorMessage)
        _isPrinterMessageError = State(initialValue: errorMessage != nil)
    }

    private var layout: LabelLayout { LabelLayoutEngine.layout(for: draft) }
    private var paddingGuides: LabelPaddingGuides? {
        guard isPaddingHovered || focusedPaddingField != nil else { return nil }
        return LabelPaddingGuides(horizontalMillimeters: draft.horizontalPaddingMillimeters,
                                  verticalMillimeters: draft.verticalPaddingMillimeters,
                                  offsetMillimeters: verticalOffset)
    }
    private var ptpQueues: [PrinterQueue] {
        queues.filter { $0.isPTP910BT && $0.connection != .bluetooth }
    }
    private var availablePrinters: [PrinterChoice] {
        let usb = ptpQueues.filter { $0.connection == .usb }.map(PrinterChoice.queue)
        let paired = bluetooth.devices.map(PrinterChoice.bluetooth)
        return usb + paired + ptpQueues.filter { $0.connection != .usb }.map(PrinterChoice.queue)
    }
    private var printerSelection: PrinterChoice? {
        availablePrinters.first { $0.id == selectedPrinterID }
    }
    private var isPrinting: Bool { isPreparingPrint || bluetooth.isBusy }
    private var isDirectBluetooth: Bool {
        if case .bluetooth = printerSelection { return true }
        return false
    }
    private var canPrint: Bool {
        draft.hasText && !layout.overflowsTape && !layout.exceedsMaximumLength
            && printerSelection != nil && !isPrinting && fontSizeEntriesAreValid
            && paddingEntriesAreValid && spacingEntriesAreValid && arrowOffsetError == nil && calibrationError == nil
    }
    private var paddingEntriesAreValid: Bool { isHorizontalPaddingEntryValid && isVerticalPaddingEntryValid }
    private var spacingEntriesAreValid: Bool { isLineSpacingEntryValid && isLetterSpacingEntryValid }
    private var rowFontSizeEntriesAreValid: Bool {
        switch draft.template {
        case .basicText:
            draft.basicLines.allSatisfy { !invalidRowFontSizeIDs.contains($0.id) }
        case .titleDetail:
            isTitleFontSizeEntryValid && isDetailFontSizeEntryValid
        case .converter:
            true
        }
    }
    private var fontSizeEntriesAreValid: Bool {
        (draft.autoFontSize || isFontSizeEntryValid) && rowFontSizeEntriesAreValid
            && (draft.template != .converter || !draft.converterVerticalLayout || isArrowFontSizeEntryValid)
    }
    private var fontSizeEntry: Binding<Double> {
        Binding(
            get: { draft.autoFontSize ? layout.baseFontSize : draft.fontSize },
            set: { if !draft.autoFontSize { draft.fontSize = $0 } }
        )
    }
    private var verticalOffset: Double { draft.verticalOffsetMillimeters }
    private var arrowOffsetError: String? {
        guard draft.template == .converter else { return nil }
        guard isArrowOffsetEntryValid else { return "Enter an arrow offset from -72 to 72 pt." }
        guard draft.converterArrowOffsetPoints != 0 else { return nil }
        do {
            try LabelPDFRenderer.validateArrowOffset(for: layout)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
    private var calibrationError: String? {
        guard arrowOffsetError == nil else { return nil }
        guard isVerticalOffsetEntryValid else { return "Enter a valid vertical correction in millimeters." }
        guard draft.hasText else { return nil }
        do {
            _ = try LabelPDFRenderer.validatedPrintOffsetPoints(verticalOffset, for: layout)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
    private var tapeConfirmationMessage: String {
        let width = draft.tapeWidth.title
        return "macOS does not report the PT-P910BT's loaded tape width. Confirm that \(width) TZe tape is loaded. The generic driver may not report when the physical print is complete."
    }
    private var printerHeading: String {
        if case .bluetooth(let device) = printerSelection,
           bluetooth.lastStatusDeviceID == device.id,
           let width = bluetooth.lastStatus?.tapeWidth {
            return "PT-P910BT • \(width.title) TZe"
        }
        return "PT-P910BT"
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 205, ideal: 225, max: 260)
        } detail: {
            editor
        }
        .onChange(of: draft) { _, value in save(value, to: "labelDraft") }
        .onChange(of: presets) { _, value in save(value, to: "savedPresets") }
        .onChange(of: recents) { _, value in save(value, to: "recentLabels") }
        .onChange(of: draft.tapeWidth) { _, _ in
            isVerticalOffsetEntryValid = true
            calibrationResetID = UUID()
        }
        .onChange(of: bluetooth.devices) { _, _ in
            if !isRefreshing { selectPreferredPrinter() }
        }
        .onAppear {
            if queues.isEmpty && bluetooth.devices.isEmpty {
                refreshPrinters()
            }
        }
    }

    private var sidebar: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                savedLabelsList
                    .frame(minHeight: 0, maxHeight: .infinity)
                if isPrinterMessageError, let outcomeMessage {
                    SidebarErrorPane(message: outcomeMessage, maximumHeight: geometry.size.height * 0.35) {
                        self.outcomeMessage = nil
                        isPrinterMessageError = false
                    }
                }
                printerPanel
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .bottom)
        }
        .navigationTitle("Quick Label")
    }

    private var savedLabelsList: some View {
        List {
            Section("Templates") {
                ForEach(LabelTemplate.allCases) { template in
                    Button {
                        draft.template = template
                    } label: {
                        Label(template.rawValue, systemImage: templateIcon(template))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(draft.template == template ? Color.accentColor : Color.primary)
                }
            }

            Section {
                if presets.isEmpty {
                    Text("No saved presets")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(presets) { preset in
                        HStack {
                            Button(preset.name) { draft = preset.draft }
                                .buttonStyle(.plain)
                            Spacer(minLength: 4)
                            Button {
                                presets.removeAll { $0.id == preset.id }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Delete preset")
                        }
                    }
                }
            } header: {
                Text("Presets")
            }

            Section {
                HStack(spacing: 4) {
                    Text("Recent labels")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    if !recents.isEmpty {
                        Button("Clear all") { recents.removeAll() }
                            .buttonStyle(.borderless)
                            .font(.caption)
                            .fixedSize()
                            .help("Remove all recent labels")
                    }
                    Button {
                        areRecentsExpanded.toggle()
                    } label: {
                        Image(systemName: "chevron.right")
                            .rotationEffect(.degrees(areRecentsExpanded ? 90 : 0))
                            .font(.caption.weight(.semibold))
                            .frame(width: 16, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(areRecentsExpanded ? "Collapse recent labels" : "Expand recent labels")
                }
                if areRecentsExpanded {
                    if recents.isEmpty {
                        Text("Printed labels appear here")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(recents) { recent in
                            HStack {
                                Button(recent.title) { draft = recent.draft }
                                    .buttonStyle(.plain)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Button {
                                    recents.removeAll { $0.id == recent.id }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("Remove recent label")
                                .accessibilityLabel("Remove \(recent.title) from recent labels")
                            }
                        }
                    }
                }
            }

        }
        .listStyle(.sidebar)
    }

    private var printerPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(printerSelection == nil ? "Printer" : printerHeading, systemImage: "printer")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Picker("Printer", selection: Binding(
                    get: { printerSelection?.id ?? "" },
                    set: { selectedPrinterID = $0 }
                )) {
                    Text(availablePrinters.isEmpty ? "No printers found" : "Select printer").tag("")
                    ForEach(availablePrinters) { printer in
                        Text(printer.displayName).tag(printer.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .disabled(isPrinting || isRefreshing)

                Menu {
                    Button("Refresh list", systemImage: "arrow.clockwise", action: refreshPrinters)
                        .disabled(isRefreshing)
                    Button("Bluetooth settings…", systemImage: "gearshape") {
                        guard let url = URL(string: "x-apple.systempreferences:com.apple.Bluetooth"),
                              NSWorkspace.shared.open(url) else {
                            showOutcome("Could not open Bluetooth Settings. Open it from System Settings.", isError: true)
                            return
                        }
                    }
                } label: {
                    Label("Printer actions", systemImage: "ellipsis")
                        .labelStyle(.iconOnly)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Refresh the printer list or open Bluetooth settings.")
                .disabled(isPrinting)
            }
            printerDetails
            Divider()
            Text("Tape settings")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            tapeSettings
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.05).background(Color(nsColor: .controlBackgroundColor)))
        .overlay(alignment: .top) { Divider() }
    }

    private var editor: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(draft.template.rawValue)
                        .font(.title2.weight(.semibold))
                    Text("Create a label sized for your tape.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Save preset", systemImage: "bookmark") {
                    presetName = ""
                    showingSavePreset = true
                }
                .buttonStyle(.bordered)
                .alert("Save preset", isPresented: $showingSavePreset) {
                    TextField("Preset name", text: $presetName)
                    Button("Cancel", role: .cancel) {}
                    Button("Save") { savePreset() }
                        .disabled(presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } message: {
                    Text("Save the current template and settings for reuse.")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    templateFields
                    Divider()
                    previewCard
                    Divider()
                    HStack(alignment: .top, spacing: 12) {
                        typographySettings
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
                        Divider()
                        paddingSettings
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
            .groupBoxStyle(SettingsSectionStyle())

            Divider()
            HStack {
                if bluetooth.isBusy {
                    ProgressView().controlSize(.small)
                    Text(bluetooth.activityMessage).font(.caption)
                    Button("Stop sending") { bluetooth.cancel() }
                } else if isPreparingPrint {
                    ProgressView().controlSize(.small)
                    Text("Preparing label…").font(.caption)
                } else if let outcomeMessage, !isPrinterMessageError {
                    Text(outcomeMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                } else if printerSelection == nil {
                    Text("Choose a printer to get started.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Button("Export PDF", systemImage: "doc.richtext", action: exportPDF)
                    .disabled(!draft.hasText || layout.overflowsTape || layout.exceedsMaximumLength
                              || !fontSizeEntriesAreValid || !paddingEntriesAreValid || !spacingEntriesAreValid
                              || arrowOffsetError != nil)
                Button("Print label", systemImage: "printer", action: requestPrint)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("p", modifiers: .command)
                    .disabled(!canPrint)
                    .alert("Confirm loaded tape", isPresented: $showingTapeConfirmation) {
                        Button("Cancel", role: .cancel) {}
                        Button("Continue to Print", action: printLabel)
                    } message: {
                        Text(tapeConfirmationMessage)
                    }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private var templateFields: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                switch draft.template {
                case .basicText:
                    ForEach($draft.basicLines) { $line in
                        let lineID = line.id
                        HStack(spacing: 8) {
                            TextField("Label text", text: $line.text)
                                .textFieldStyle(.roundedBorder)
                                .focused($focusedBasicLineID, equals: lineID)
                            rowFormatting(bold: $line.bold, italic: $line.italic, underline: $line.underline)
                            rowFontSizeControl("Text row font size override", value: $line.fontSize,
                                               isValid: rowFontSizeValidity(for: lineID))
                            Button {
                                draft.basicLines.removeAll { $0.id == lineID }
                                invalidRowFontSizeIDs.remove(lineID)
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .disabled(draft.basicLines.count == 1)
                            .help("Remove line")
                            .accessibilityLabel("Remove text line")
                        }
                    }
                    if !rowFontSizeEntriesAreValid {
                        Text("Enter row font sizes from 6–48 pt, or clear a size to use the default.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    Button {
                        let previous = draft.basicLines.last
                        let line = BasicTextLine(text: "", bold: previous?.bold ?? draft.bold,
                                                 italic: previous?.italic ?? false,
                                                 underline: previous?.underline ?? false)
                        draft.basicLines.append(line)
                        focusedBasicLineID = line.id
                    } label: {
                        Label("Add line", systemImage: "plus")
                    }
                    .buttonStyle(.borderless)
                case .titleDetail:
                    labeledField("Title", text: $draft.title, bold: $draft.titleBold,
                                 italic: $draft.titleItalic, underline: $draft.titleUnderline,
                                 fontSize: $draft.titleFontSize, isFontSizeValid: $isTitleFontSizeEntryValid)
                    labeledField("Detail", text: $draft.detail, bold: $draft.detailBold,
                                 italic: $draft.detailItalic, underline: $draft.detailUnderline,
                                 fontSize: $draft.detailFontSize, isFontSizeValid: $isDetailFontSizeEntryValid)
                    if !rowFontSizeEntriesAreValid {
                        Text("Enter row font sizes from 6–48 pt, or clear a size to use the default.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                case .converter:
                    HStack {
                        Toggle("Vertical layout", isOn: $draft.converterVerticalLayout)
                            .toggleStyle(.checkbox)
                            .help("Stack the endpoints with an up/down arrow between them.")
                        Spacer()
                        Button(action: { draft.swapEndpoints() }) {
                            Label("Swap endpoints", systemImage: draft.converterVerticalLayout
                                  ? "arrow.up.arrow.down" : "arrow.left.arrow.right")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(.bordered)
                        .help("Swap endpoints")
                    }
                    HStack(spacing: 8) {
                        if draft.converterVerticalLayout {
                            Text("Arrow size").font(.caption)
                            ValidatedNumberField("Auto", value: $draft.converterArrowFontSize,
                                                 isValid: $isArrowFontSizeEntryValid, range: LabelDraft.arrowFontSizeRange)
                                .frame(width: 64)
                                .accessibilityLabel("Vertical arrow size")
                                .help("Leave blank for 150% of the text size. A custom point size stays fixed with Scale to fit.")
                            Text("pt").font(.caption).foregroundStyle(.secondary)
                            Spacer(minLength: 12)
                        }
                        Text(draft.converterVerticalLayout ? "Arrow offset (top)" : "Arrow offset (left)").font(.caption)
                        ValidatedNumberField("Arrow offset", value: $draft.converterArrowOffsetPoints,
                                             isValid: $isArrowOffsetEntryValid, range: LabelDraft.arrowOffsetRange)
                            .frame(width: 64)
                            .help(draft.converterVerticalLayout
                                  ? "Positive moves only the arrow down; negative moves it up. Zero resets its position."
                                  : "Positive moves only the arrow right; negative moves it left. Zero resets its position.")
                        Text("pt").font(.caption).foregroundStyle(.secondary)
                    }
                    if draft.converterVerticalLayout && !isArrowFontSizeEntryValid {
                        Text("Enter an arrow size from 6–72 pt, or clear it for 150% of the text size.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    if let arrowOffsetError {
                        Text(arrowOffsetError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    if draft.converterVerticalLayout {
                        labeledField("Top end", text: $draft.leftEndpoint)
                        labeledField("Bottom end", text: $draft.rightEndpoint)
                    } else {
                        HStack(alignment: .bottom, spacing: 10) {
                            labeledField("Left end", text: $draft.leftEndpoint)
                            labeledField("Right end", text: $draft.rightEndpoint)
                        }
                    }
                    HStack(spacing: 12) {
                        Picker("Direction", selection: $draft.direction) {
                            ForEach(LabelDirection.allCases) { direction in
                                Text(draft.converterVerticalLayout ? direction.verticalSymbol : direction.rawValue)
                                    .tag(direction)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        rowFormatting(bold: $draft.bold, italic: $draft.italic, underline: $draft.underline)
                    }
                }
            }
        } label: {
            Text("Label content")
                .font(.headline)
        }
    }

    private func rowFontSizeValidity(for id: UUID) -> Binding<Bool> {
        Binding(get: { !invalidRowFontSizeIDs.contains(id) }, set: { valid in
            if valid { invalidRowFontSizeIDs.remove(id) }
            else { invalidRowFontSizeIDs.insert(id) }
        })
    }

    private var previewCard: some View {
        GroupBox {
            VStack(spacing: 8) {
                LabelPreview(layout: layout, paddingGuides: paddingGuides)
                    .frame(height: 124)
                    .frame(maxWidth: .infinity)
                    .background(Color(nsColor: .controlBackgroundColor))

                HStack {
                    Label("Actual size", systemImage: "ruler")
                    Spacer()
                    Text(layout.dimensionsDescription)
                        .monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if !draft.hasText {
                    Label("Enter some text to preview and print.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if layout.overflowsTape {
                    Label("Text does not fit across \(draft.tapeWidth.title) tape. Use less padding, fewer lines, smaller text or arrow sizes, or wider tape. Scale to fit does not shrink fixed sizes.", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if layout.exceedsMaximumLength {
                    Label("The label exceeds the printer's 1,000 mm maximum length.", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Text("Minimum cut label length: 27 mm. The cutter may also produce a leading offcut.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } label: {
            HStack {
                Text("Label preview")
                    .font(.headline)
                Spacer()
                Text(paddingGuides == nil ? "Scaled to fit"
                     : "Padding / print offset \(verticalOffset.formatted(.number.precision(.fractionLength(0...2)))) mm")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var tapeSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Width", selection: $draft.tapeWidth) {
                ForEach(TapeWidth.allCases) { width in
                    Text(width.titleWithInches).tag(width)
                }
            }
            .accessibilityLabel("Tape width")
            Stepper("Copies: \(draft.copies)", value: $draft.copies, in: 1...99)
            Picker("Cutting", selection: $draft.cutMode) {
                ForEach(LabelCutMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .disabled(!isDirectBluetooth)
            .help(isDirectBluetooth ? "Cut each label or make a peel-off strip." : "USB cutting is controlled by the Brother print dialog.")
        }
        .pickerStyle(.menu)
        .controlSize(.small)
    }

    private var verticalOffsetControl: some View {
        HStack(spacing: 6) {
            ValidatedNumberField("Vertical offset", value: $draft.verticalOffsetMillimeters,
                                 isValid: $isVerticalOffsetEntryValid, range: -18...18)
                .id(calibrationResetID)
                .frame(width: 64)
                .focused($focusedPaddingField, equals: .offset)
            Text("mm").font(.caption).foregroundStyle(.secondary)
            Stepper("Vertical offset", value: $draft.verticalOffsetMillimeters, in: -18...18, step: 0.1)
                .labelsHidden()
        }
        .help("Print-only correction: positive moves text up, negative moves it down.")
        .contextMenu {
            Button("Reset to tape default") {
                draft.verticalOffsetMillimeters = draft.tapeWidth.defaultVerticalOffsetMillimeters
                isVerticalOffsetEntryValid = true
                calibrationResetID = UUID()
            }
        }
    }

    private var typographySettings: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Typeface").font(.caption)
                            Picker("Typeface", selection: $draft.typeface) {
                                ForEach(LabelTypeface.allCases) { face in
                                    Text(face.rawValue).tag(face)
                                }
                            }
                            .labelsHidden()
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Default font size").font(.caption)
                            HStack(spacing: 6) {
                                ValidatedNumberField("Default font size", value: fontSizeEntry,
                                                     isValid: $isFontSizeEntryValid, range: 6...48)
                                    .id(draft.autoFontSize)
                                    .frame(width: 64)
                                    .disabled(draft.autoFontSize)
                                Text("pt").font(.caption).foregroundStyle(.secondary)
                                Stepper("Default font size", value: $draft.fontSize, in: 6...48, step: 0.5)
                                    .labelsHidden()
                                    .disabled(draft.autoFontSize)
                            }
                        }
                    }
                    GridRow {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Line spacing").font(.caption)
                            HStack(spacing: 6) {
                                ValidatedNumberField("Auto", value: $draft.lineSpacingPoints,
                                                     isValid: $isLineSpacingEntryValid, range: LabelDraft.lineSpacingRange)
                                    .frame(width: 64)
                                    .accessibilityLabel("Line spacing")
                                    .help("Extra gap between rows in points. Zero removes the gap; leave blank for automatic spacing.")
                                Text("pt").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Letter spacing").font(.caption)
                            HStack(spacing: 6) {
                                ValidatedNumberField("Letter spacing", value: $draft.letterSpacingPoints,
                                                     isValid: $isLetterSpacingEntryValid, range: LabelDraft.letterSpacingRange)
                                    .frame(width: 64)
                                    .help("Negative values tighten character gaps without squeezing glyphs. Zero uses normal spacing.")
                                Text("pt").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if !draft.autoFontSize && !isFontSizeEntryValid {
                    Text("Enter a default font size between 6 and 48 pt.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                if !spacingEntriesAreValid {
                    Text("Line spacing: 0–72 pt, or blank for Auto. Letter spacing: −5–20 pt.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        } label: {
            HStack {
                Text("Typography").font(.headline)
                Spacer(minLength: 8)
                Toggle("Scale to fit", isOn: $draft.autoFontSize)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }
        }
        .controlSize(.small)
    }

    private var printerDetails: some View {
        VStack(alignment: .leading, spacing: 6) {
            if case .bluetooth(let device) = printerSelection {
                Button("Check printer") { checkBluetoothPrinter(device) }
                    .buttonStyle(.bordered)
                    .help("Connect to the printer and read its current tape.")
                    .disabled(isPrinting || isRefreshing)
            } else if case .queue = printerSelection {
                Text("Confirm tape before printing. macOS reports submission only.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if printerSelection == nil || isDirectBluetooth, !bluetooth.availabilityMessage.isEmpty {
                Text(bluetooth.availabilityMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if bluetooth.needsConnectionReset {
                Button("Reset connection", systemImage: "arrow.counterclockwise") {
                    showingConnectionReset = true
                }
                .buttonStyle(.bordered)
                .help("Disconnect this printer's Bluetooth link. This does not resend a label.")
                .confirmationDialog("Reset printer connection?", isPresented: $showingConnectionReset) {
                    Button("Reset connection", role: .destructive) {
                        bluetooth.resetConnection { result in
                            switch result {
                            case .success:
                                showOutcome("Bluetooth connection reset. Check whether the previous label printed before retrying.", isError: false)
                            case .failure(let error):
                                showOutcome(error.localizedDescription, isError: true)
                            }
                        }
                    }
                } message: {
                    Text("This disconnects the printer from Bluetooth, including other apps. No label will be resent.")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .controlSize(.small)
    }

    private var paddingSettings: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                    paddingControl("Horizontal", value: $draft.horizontalPaddingMillimeters,
                                   isValid: $isHorizontalPaddingEntryValid, range: LabelDraft.horizontalPaddingRange,
                                   focus: .horizontal)
                    paddingControl("Vertical", value: $draft.verticalPaddingMillimeters,
                                   isValid: $isVerticalPaddingEntryValid, range: LabelDraft.verticalPaddingRange,
                                   focus: .vertical)
                    GridRow {
                        Text("Vertical offset").font(.caption)
                        verticalOffsetControl
                    }
                }
                if !paddingEntriesAreValid {
                    Text("Enter padding from 0–500 mm horizontally and 0–18 mm vertically.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                if let calibrationError {
                    Text(calibrationError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } label: {
            HStack {
                Text("Padding").font(.headline)
                Spacer()
                Button("Reset padding") {
                    draft.horizontalPaddingMillimeters = LabelDraft.defaultHorizontalPadding
                    draft.verticalPaddingMillimeters = LabelDraft.defaultVerticalPadding
                    isHorizontalPaddingEntryValid = true
                    isVerticalPaddingEntryValid = true
                    paddingResetID = UUID()
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .help("Reset horizontal and vertical padding without changing the vertical offset.")
            }
        }
        .controlSize(.small)
        .onHover { isPaddingHovered = $0 }
    }

    private func paddingControl(_ title: String, value: Binding<Double>, isValid: Binding<Bool>,
                                range: ClosedRange<Double>, focus: PaddingField) -> some View {
        GridRow {
            Text(title).font(.caption)
            HStack(spacing: 6) {
                ValidatedNumberField("\(title) padding", value: value, isValid: isValid, range: range)
                    .id("\(title)-\(paddingResetID)")
                    .frame(width: 64)
                    .focused($focusedPaddingField, equals: focus)
                Text("mm").font(.caption).foregroundStyle(.secondary)
                Stepper("\(title) padding", value: value, in: range, step: 0.1)
                    .labelsHidden()
            }
        }
    }

    private func labeledField(_ title: String, text: Binding<String>, bold: Binding<Bool>? = nil,
                              italic: Binding<Bool>? = nil, underline: Binding<Bool>? = nil,
                              fontSize: Binding<Double?>? = nil, isFontSizeValid: Binding<Bool>? = nil) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                TextField(title, text: text)
                    .textFieldStyle(.roundedBorder)
                if let bold, let italic, let underline {
                    rowFormatting(bold: bold, italic: italic, underline: underline)
                }
                if let fontSize, let isFontSizeValid {
                    rowFontSizeControl("\(title) font size override", value: fontSize, isValid: isFontSizeValid)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func rowFontSizeControl(_ title: String, value: Binding<Double?>, isValid: Binding<Bool>) -> some View {
        HStack(spacing: 6) {
            ValidatedNumberField("Default", value: value, isValid: isValid, range: BasicTextLine.fontSizeRange)
                .frame(width: 64)
                .accessibilityLabel(title)
                .help("Fixed size in points, even with Scale to fit. Clear to inherit the template's default sizing.")
            Text("pt").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func rowFormatting(bold: Binding<Bool>, italic: Binding<Bool>, underline: Binding<Bool>) -> some View {
        ControlGroup {
            Toggle("Bold", systemImage: "bold", isOn: bold).help("Bold")
            Toggle("Italic", systemImage: "italic", isOn: italic).help("Italic")
            Toggle("Underline", systemImage: "underline", isOn: underline).help("Underline")
        }
        .toggleStyle(.button)
        .labelStyle(.iconOnly)
        .controlSize(.small)
        .fixedSize()
    }

    private func templateIcon(_ template: LabelTemplate) -> String {
        switch template {
        case .basicText: "text.alignleft"
        case .titleDetail: "textformat.size"
        case .converter: "arrow.left.arrow.right"
        }
    }

    private func refreshPrinters() {
        guard !isPrinting, !isRefreshing else { return }
        isRefreshing = true
        bluetooth.refresh()
        Task {
            do {
                queues = try await Task.detached { try PrinterService.discover() }.value
                selectPreferredPrinter()
                isPrinterMessageError = false
                outcomeMessage = nil
            } catch {
                showOutcome(error.localizedDescription, isError: true)
            }
            isRefreshing = false
        }
    }

    private func selectPreferredPrinter() {
        guard !isPrinting else { return }
        if !availablePrinters.contains(where: { $0.id == selectedPrinterID }) {
            selectedPrinterID = availablePrinters.first?.id ?? ""
        }
    }

    private func requestPrint() {
        guard canPrint else {
            showOutcome("Select a printer and resolve label fit warnings before printing.", isError: true)
            return
        }
        if case .bluetooth(let device) = printerSelection {
            printBluetoothLabel(device)
        } else {
            showingTapeConfirmation = true
        }
    }

    private func checkBluetoothPrinter(_ device: BluetoothPrinterDevice) {
        outcomeMessage = nil
        bluetooth.check(device) { result in
            switch result {
            case .success(.checked):
                showOutcome("Printer checked.", isError: false)
            case .success(.printed):
                showOutcome("Unexpected print result during a tape check.", isError: true)
            case .failure(let error):
                showOutcome(error.localizedDescription, isError: true)
            }
        }
    }

    private func printBluetoothLabel(_ device: BluetoothPrinterDevice) {
        let snapshot = draft
        let offset = verticalOffset
        isPreparingPrint = true
        outcomeMessage = nil
        Task {
            do {
                let page = try await Task.detached {
                    try BrotherRasterRenderer.render(snapshot, verticalOffsetMillimeters: offset)
                }.value
                isPreparingPrint = false
                bluetooth.printLabel(page, copies: snapshot.copies, cutMode: snapshot.cutMode, device: device) { result in
                    switch result {
                    case .success(.printed(let copies)):
                        recordRecent(snapshot)
                        showOutcome("Printer confirmed \(copies) label\(copies == 1 ? "" : "s") printed.", isError: false)
                    case .success(.checked):
                        showOutcome("The printer was checked but did not acknowledge a printed label.", isError: true)
                    case .failure(let error):
                        showOutcome(error.localizedDescription, isError: true)
                    }
                }
            } catch {
                isPreparingPrint = false
                showOutcome("Could not prepare the label: \(error.localizedDescription)", isError: true)
            }
        }
    }

    private func printLabel() {
        guard case .queue(let queue) = printerSelection else {
            showOutcome("Select an available printer queue before printing.", isError: true)
            return
        }
        let snapshot = draft
        let layout = LabelLayoutEngine.layout(for: snapshot)
        let data: Data
        do {
            data = try LabelPDFRenderer.renderForPrinting(layout, verticalOffsetMillimeters: verticalOffset)
        } catch {
            showOutcome("Could not prepare the label: \(error.localizedDescription)", isError: true)
            return
        }
        guard let document = PDFDocument(data: data), let page = document.page(at: 0) else {
            showOutcome("Could not create a printable label.", isError: true)
            return
        }
        guard let printer = NSPrinter(name: queue.name) else {
            showOutcome("The selected queue is no longer available. Use Refresh list in the printer menu and try again.", isError: true)
            return
        }

        guard let info = NSPrintInfo.shared.copy() as? NSPrintInfo else {
            showOutcome("Could not initialize macOS print settings.", isError: true)
            return
        }
        info.printer = printer
        info.paperSize = NSSize(width: layout.pageWidthPoints, height: layout.pageHeightPoints)
        info.orientation = .landscape
        info.leftMargin = 0
        info.rightMargin = 0
        info.topMargin = 0
        info.bottomMargin = 0
        info.scalingFactor = 1
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true
        info.dictionary()["NSPrintCopies"] = snapshot.copies

        let printView = PDFPagePrintView(page: page, frame: NSRect(
            x: 0,
            y: 0,
            width: layout.pageWidthPoints,
            height: layout.pageHeightPoints
        ))
        let operation = NSPrintOperation(view: printView, printInfo: info)
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        if operation.run() {
            recordRecent(snapshot)
            showOutcome("Job sent to macOS. Check the Brother printer for completion.", isError: false)
        } else {
            showOutcome("The print operation was canceled or could not be submitted. Check the macOS print queue before retrying.", isError: true)
        }
    }

    private func recordRecent(_ printedDraft: LabelDraft) {
        let title = printedDraft.lines.map(\.text).joined(separator: " / ")
        recents.removeAll { $0.title == title }
        recents.insert(RecentLabel(id: UUID(), title: title, draft: printedDraft), at: 0)
        recents = Array(recents.prefix(10))
    }

    private func exportPDF() {
        do {
            let data = try LabelPDFRenderer.render(layout)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.pdf]
            panel.nameFieldStringValue = "label.pdf"
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try data.write(to: url, options: .atomic)
            showOutcome("Actual-size PDF exported.", isError: false)
        } catch {
            showOutcome("Could not export PDF: \(error.localizedDescription)", isError: true)
        }
    }

    private func savePreset() {
        let name = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        presets.removeAll { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        presets.insert(SavedPreset(id: UUID(), name: name, draft: draft), at: 0)
        showingSavePreset = false
    }

    private func showOutcome(_ message: String, isError: Bool) {
        outcomeMessage = message
        isPrinterMessageError = isError
    }

    private static func loadDraft() -> LabelDraft {
        load(LabelDraft.self, from: "labelDraft") ?? LabelDraft()
    }

    private static func load<T: Decodable>(_ type: T.Type, from key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            NSLog("Quick Label could not load saved data for %@: %@", key, error.localizedDescription)
            return nil
        }
    }

    private func save<T: Encodable>(_ value: T, to key: String) {
        do {
            UserDefaults.standard.set(try JSONEncoder().encode(value), forKey: key)
        } catch {
            NSLog("Quick Label could not save data for %@: %@", key, error.localizedDescription)
        }
    }
}

private struct SidebarErrorPane: View {
    let message: String
    let maximumHeight: CGFloat
    let dismiss: () -> Void
    @State private var messageHeight: CGFloat = 0
    @State private var headerHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Error", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
                Spacer(minLength: 4)
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Dismiss error")
                .accessibilityIdentifier("dismiss-error")
                .help("Dismiss error")
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
            ScrollView {
                errorText
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { messageHeight = $0 }
            }
            // Reserve the header, 8 pt gap, and 12 pt top/bottom insets.
            .frame(height: min(messageHeight, max(0, maximumHeight - headerHeight - 32)))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.06).background(Color(nsColor: .controlBackgroundColor)))
        .overlay(alignment: .top) { Divider() }
    }

    private var errorText: some View {
        Text(message)
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
    }
}

private struct SettingsSectionStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            configuration.label
            configuration.content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ValidatedNumberField: View {
    let title: String
    @Binding var value: Double?
    @Binding var isValid: Bool
    let range: ClosedRange<Double>?
    let allowsEmpty: Bool
    @State private var text = ""
    @State private var synchronizedText: String?

    init(_ title: String, value: Binding<Double>, isValid: Binding<Bool>, range: ClosedRange<Double>? = nil) {
        self.title = title
        _value = Binding(get: { value.wrappedValue }, set: { number in
            if let number { value.wrappedValue = number }
        })
        _isValid = isValid
        self.range = range
        allowsEmpty = false
    }

    init(_ title: String, value: Binding<Double?>, isValid: Binding<Bool>, range: ClosedRange<Double>? = nil) {
        self.title = title
        _value = value
        _isValid = isValid
        self.range = range
        allowsEmpty = true
    }

    var body: some View {
        TextField(title, text: $text)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .accessibilityLabel(title)
            .onAppear { synchronize(value) }
            .onChange(of: value) { _, newValue in
                if newValue == nil || parse(text) != newValue { synchronize(newValue) }
            }
            .onChange(of: text) { _, newText in
                if newText == synchronizedText {
                    synchronizedText = nil
                    return
                }
                synchronizedText = nil
                if allowsEmpty && newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    isValid = true
                    value = nil
                    return
                }
                guard let number = parse(newText), range?.contains(number) ?? true else {
                    isValid = false
                    return
                }
                isValid = true
                value = number
            }
    }

    private func synchronize(_ number: Double?) {
        let formatted = number.map(format) ?? ""
        synchronizedText = formatted
        text = formatted
        isValid = number.map { $0.isFinite && (range?.contains($0) ?? true) } ?? allowsEmpty
    }

    private func format(_ number: Double) -> String {
        number.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }

    private func parse(_ input: String) -> Double? {
        let input = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let separator = NSRegularExpression.escapedPattern(for: Locale.current.decimalSeparator ?? ".")
        // Foundation's numeric parser accepts prefixes such as "12junk"; require a complete number.
        let pattern = "^[+-]?(?:\\p{Nd}+(?:\(separator)\\p{Nd}*)?|\(separator)\\p{Nd}+)$"
        guard input.range(of: pattern, options: .regularExpression) != nil,
              let number = try? Double(input, format: .number, lenient: false), number.isFinite else { return nil }
        return number
    }
}

private final class PDFPagePrintView: NSView {
    private let page: PDFPage

    init(page: PDFPage, frame: NSRect) {
        self.page = page
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        page.draw(with: .mediaBox, to: context)
    }
}
