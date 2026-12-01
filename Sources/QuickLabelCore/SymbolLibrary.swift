import AppKit
import CoreText
import Foundation

public struct LabelSymbol: Codable, Identifiable, Sendable {
    public let code: String
    public let setID: String
    public let name: String
    public let description: String
    public let glyph: String
    public let fontName: String?
    public var id: String { code }
    public var shorthand: String { ":\(code):" }

    public func matches(_ query: String) -> Bool {
        let haystack = "\(name) \(description) \(code)"
        return query.split(whereSeparator: \.isWhitespace).allSatisfy {
            haystack.localizedCaseInsensitiveContains(String($0))
        }
    }
}

public struct NounSymbolAsset: Codable, Sendable {
    public let id: String
    public let name: String
    public let attribution: String
    public let license: String
    public let png: Data

    public init(id: String, name: String, attribution: String, license: String, png: Data) {
        self.id = id
        self.name = name
        self.attribution = attribution
        self.license = license
        self.png = png
    }
}

public enum SymbolError: LocalizedError {
    case invalid(String)
    public var errorDescription: String? {
        switch self { case .invalid(let message): message }
    }
}

final class SymbolImageRun {
    let image: CGImage
    let height: CGFloat
    init(image: CGImage, height: CGFloat) {
        self.image = image
        self.height = height
    }
}

let symbolImageAttribute = NSAttributedString.Key("QuickLabelSymbolImage")

public final class SymbolLibrary: @unchecked Sendable {
    public static let shared: Result<SymbolLibrary, Error> = Result { try SymbolLibrary() }
    public static let sets: [(id: String, name: String)] = [
        ("unicode", "Basic Unicode"), ("fa", "Font Awesome Free Solid"),
        ("material", "Material Symbols Rounded"), ("bootstrap", "Bootstrap Icons"),
        ("tabler", "Tabler Icons"), ("phosphor", "Phosphor Regular"), ("noun", "Noun Project")
    ]
    public let symbols: [LabelSymbol]
    private let byCode: [String: LabelSymbol]
    private let cacheDirectory: URL
    private let lock = NSLock()
    private var nounAssets: [String: NounSymbolAsset] = [:]

    private init() throws {
        guard let url = Bundle.module.url(forResource: "catalog", withExtension: "json", subdirectory: "Symbols") else {
            throw SymbolError.invalid("The bundled symbol catalog is missing. Rebuild the app bundle.")
        }
        var entries = try JSONDecoder().decode([LabelSymbol].self, from: Data(contentsOf: url))
        for set in Self.sets where set.id != "unicode" && set.id != "noun" {
            guard let fontURL = Bundle.module.url(forResource: set.id, withExtension: "ttf", subdirectory: "Symbols") else {
                throw SymbolError.invalid("Missing font resource: \(set.name).")
            }
            var error: Unmanaged<CFError>?
            guard CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, &error) else {
                let detail = error?.takeRetainedValue().localizedDescription ?? "Font registration failed."
                throw SymbolError.invalid("\(set.name): \(detail)")
            }
        }
        let unicode: [(String, String, String)] = [
            ("smiley", "☺", "Smiley happy face"), ("heart", "♥", "Heart love"),
            ("star", "★", "Star favorite"), ("check", "✓", "Check mark yes correct"),
            ("cross", "✗", "Cross mark no wrong"), ("warning", "⚠", "Warning caution"),
            ("recycle", "♻", "Recycle reuse"), ("infinity", "∞", "Infinity unlimited"),
            ("arrow-left", "←", "Arrow left"), ("arrow-right", "→", "Arrow right"),
            ("arrow-up", "↑", "Arrow up"), ("arrow-down", "↓", "Arrow down"),
            ("arrow-both", "↔", "Arrow bidirectional"), ("sun", "☀", "Sun sunny light"),
            ("cloud", "☁", "Cloud weather"), ("umbrella", "☂", "Umbrella rain"),
            ("snowflake", "❄", "Snowflake cold"), ("phone", "☎", "Telephone phone"),
            ("scissors", "✂", "Scissors cut"), ("envelope", "✉", "Envelope mail letter"),
            ("peace", "☮", "Peace"), ("yin-yang", "☯", "Yin yang balance"),
            ("music", "♫", "Music notes"), ("anchor", "⚓", "Anchor nautical"),
            ("gear", "⚙", "Gear settings"), ("lightning", "ϟ", "Lightning electricity"),
            ("degree", "°", "Degree temperature"), ("plus-minus", "±", "Plus minus"),
            ("multiply", "×", "Multiply times"), ("divide", "÷", "Divide division"),
            ("not-equal", "≠", "Not equal"), ("approximately", "≈", "Approximately equal"),
            ("less-equal", "≤", "Less than or equal"), ("greater-equal", "≥", "Greater than or equal"),
            ("copyright", "©", "Copyright"), ("registered", "®", "Registered trademark"),
            ("trademark", "™", "Trademark"), ("bullet", "•", "Bullet dot"),
            ("square", "■", "Filled square"), ("circle", "●", "Filled circle"),
            ("triangle", "▲", "Filled triangle"), ("diamond", "◆", "Filled diamond")
        ]
        entries += unicode.map {
            LabelSymbol(code: $0.0, setID: "unicode", name: $0.0.replacingOccurrences(of: "-", with: " ").capitalized,
                        description: $0.2, glyph: $0.1, fontName: "AppleSymbols")
        }
        var index: [String: LabelSymbol] = [:]
        for item in entries {
            guard index.updateValue(item, forKey: item.code) == nil else {
                throw SymbolError.invalid("Duplicate symbol code: \(item.shorthand)")
            }
        }
        symbols = entries.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        byCode = index
        cacheDirectory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)
            .appendingPathComponent("Quick Label/Noun Symbols", isDirectory: true)
    }

    public func symbol(for code: String) -> LabelSymbol? { byCode[code] }

    public func store(_ asset: NounSymbolAsset) throws {
        guard Self.validNounID(asset.id), asset.png.count <= 8_000_000,
              let image = NSBitmapImageRep(data: asset.png)?.cgImage, image.width <= 1200, image.height <= 1200 else {
            throw SymbolError.invalid("The downloaded Noun Project icon is invalid or too large.")
        }
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(asset).write(to: cacheDirectory.appendingPathComponent("\(asset.id).json"), options: .atomic)
        lock.withLock { nounAssets[asset.id] = asset }
    }

    private static func validNounID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 20 && id.utf8.allSatisfy { (48...57).contains($0) }
    }

    private func nounAsset(_ id: String) throws -> NounSymbolAsset {
        guard Self.validNounID(id) else { throw SymbolError.invalid("Invalid Noun Project icon code.") }
        if let asset = lock.withLock({ nounAssets[id] }) { return asset }
        let url = cacheDirectory.appendingPathComponent("\(id).json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw SymbolError.invalid("Download :noun-\(id): from the Symbols menu before printing it.")
        }
        let asset = try JSONDecoder().decode(NounSymbolAsset.self, from: Data(contentsOf: url))
        guard asset.id == id else { throw SymbolError.invalid("The cached Noun Project icon does not match its code.") }
        lock.withLock { nounAssets[id] = asset }
        return asset
    }

    public func resolve(_ text: String, font: NSFont) throws -> NSAttributedString {
        let result = NSMutableAttributedString(string: "", attributes: [:])
        let expression = try NSRegularExpression(pattern: ":([a-z0-9][a-z0-9_-]*):")
        let source = text as NSString
        var start = 0
        let plainAttributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): NSColor.black.cgColor
        ]
        for match in expression.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            result.append(NSAttributedString(string: source.substring(with: NSRange(location: start, length: match.range.location - start)),
                                            attributes: plainAttributes))
            let code = source.substring(with: match.range(at: 1))
            if code.hasPrefix("noun-") {
                let asset = try nounAsset(String(code.dropFirst(5)))
                guard let image = NSBitmapImageRep(data: asset.png)?.cgImage else {
                    throw SymbolError.invalid("Could not read the downloaded icon :\(code):.")
                }
                let box = SymbolImageRun(image: image, height: font.capHeight)
                var callbacks = CTRunDelegateCallbacks(version: kCTRunDelegateCurrentVersion,
                    dealloc: { pointer in Unmanaged<SymbolImageRun>.fromOpaque(pointer).release() },
                    getAscent: { pointer in Unmanaged<SymbolImageRun>.fromOpaque(pointer).takeUnretainedValue().height },
                    getDescent: { _ in 0 },
                    getWidth: { pointer in Unmanaged<SymbolImageRun>.fromOpaque(pointer).takeUnretainedValue().height })
                let pointer = Unmanaged.passRetained(box).toOpaque()
                guard let delegate = CTRunDelegateCreate(&callbacks, pointer) else {
                    Unmanaged<SymbolImageRun>.fromOpaque(pointer).release()
                    throw SymbolError.invalid("Could not lay out the downloaded symbol.")
                }
                var attributes = plainAttributes
                attributes[NSAttributedString.Key(kCTRunDelegateAttributeName as String)] = delegate
                attributes[NSAttributedString.Key(kCTForegroundColorAttributeName as String)] = NSColor.clear.cgColor
                attributes[symbolImageAttribute] = box
                result.append(NSAttributedString(string: "\u{FFFC}", attributes: attributes))
            } else {
                guard let symbol = byCode[code] else {
                    throw SymbolError.invalid("Unknown symbol :\(code):. Choose a code from the Symbols menu.")
                }
                result.append(try attributedSymbol(symbol, fontSize: font.capHeight))
            }
            start = NSMaxRange(match.range)
        }
        result.append(NSAttributedString(string: source.substring(from: start), attributes: plainAttributes))
        return result
    }

    public func attributedSymbol(_ symbol: LabelSymbol, fontSize: CGFloat) throws -> NSAttributedString {
        guard let name = symbol.fontName, let original = NSFont(name: name, size: fontSize) else {
            throw SymbolError.invalid("Could not load the font for \(symbol.shorthand).")
        }
        let key = NSAttributedString.Key(kCTFontAttributeName as String)
        let measured = CTLineCreateWithAttributedString(NSAttributedString(string: symbol.glyph, attributes: [key: original]))
        let bounds = CTLineGetBoundsWithOptions(measured, .useGlyphPathBounds)
        guard bounds.height > 0, bounds.height.isFinite,
              let resized = NSFont(name: name, size: fontSize * fontSize / bounds.height) else {
            throw SymbolError.invalid("The font has no visible glyph for \(symbol.shorthand).")
        }
        return NSAttributedString(string: symbol.glyph, attributes: [
            key: resized,
            .baselineOffset: -bounds.minY * fontSize / bounds.height,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): NSColor.black.cgColor
        ])
    }
}

public enum SymbolInsertion {
    public static func replacing(_ text: String, selection: NSRange, shorthand: String) throws -> (text: String, caret: Int) {
        guard let range = Range(selection, in: text) else {
            throw SymbolError.invalid("The text selection is no longer valid. Select the label field again.")
        }
        var updated = text
        updated.replaceSubrange(range, with: shorthand)
        return (updated, selection.location + shorthand.utf16.count)
    }
}
