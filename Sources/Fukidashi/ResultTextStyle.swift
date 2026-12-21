import AppKit

/// Typeface family for the text of a result popup.
enum ResultFontDesign: String, CaseIterable {
    case system
    case serif

    var displayName: String {
        switch self {
        case .system: return L10n.string("Sans-serif")
        case .serif: return L10n.string("Serif")
        }
    }
}

/// Body text size of a result popup. Larger sizes also widen the popup so a
/// line keeps a comfortable number of characters.
enum ResultTextSize: String, CaseIterable {
    case small
    case medium
    case large
    case extraLarge

    var displayName: String {
        switch self {
        case .small: return L10n.string("Small")
        case .medium: return L10n.string("Medium")
        case .large: return L10n.string("Large")
        case .extraLarge: return L10n.string("Extra Large")
        }
    }

    var pointSize: CGFloat {
        switch self {
        case .small: return 13
        case .medium: return 15
        case .large: return 17
        case .extraLarge: return 20
        }
    }

    /// Outer size the popup may grow to, used both for its frame and for
    /// reserving room when choosing which side of the caret to open on.
    var panelFootprint: NSSize {
        switch self {
        case .small: return NSSize(width: 380, height: 460)
        case .medium: return NSSize(width: 420, height: 500)
        case .large: return NSSize(width: 460, height: 540)
        case .extraLarge: return NSSize(width: 520, height: 600)
        }
    }
}

/// Line height of a result popup's text, as a multiple of the font's natural
/// line height.
enum ResultLineSpacing: String, CaseIterable {
    case compact
    case normal
    case relaxed

    var displayName: String {
        switch self {
        case .compact: return L10n.string("Compact")
        case .normal: return L10n.string("Normal")
        case .relaxed: return L10n.string("Relaxed")
        }
    }

    var lineHeightMultiple: CGFloat {
        switch self {
        case .compact: return 1.0
        case .normal: return 1.2
        case .relaxed: return 1.45
        }
    }
}

struct ResultTextStyle: Equatable {
    var fontDesign: ResultFontDesign = .system
    var textSize: ResultTextSize = .small
    var lineSpacing: ResultLineSpacing = .compact

    var pointSize: CGFloat { textSize.pointSize }

    func font(weight: NSFont.Weight = .regular) -> NSFont {
        let base = NSFont.systemFont(ofSize: pointSize, weight: weight)
        guard fontDesign == .serif,
              let serif = base.fontDescriptor.withDesign(.serif)
        else { return base }

        // The system serif (New York) has no CJK glyphs, and the default
        // fallback for them is a sans-serif Hiragino. Cascade to Mincho so mixed
        // Japanese text stays serif throughout.
        let mincho = NSFontDescriptor(
            name: weight >= .semibold ? "HiraMinProN-W6" : "HiraMinProN-W3",
            size: pointSize
        )
        let descriptor = serif.addingAttributes([.cascadeList: [mincho]])
        return NSFont(descriptor: descriptor, size: pointSize) ?? base
    }

    func monospacedFont(weight: NSFont.Weight = .regular) -> NSFont {
        .monospacedSystemFont(ofSize: pointSize - 0.5, weight: weight)
    }

    func paragraphStyle() -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = lineSpacing.lineHeightMultiple
        style.lineSpacing = lineSpacing == .compact ? 2 : 0
        style.paragraphSpacing = 2
        style.lineBreakMode = .byWordWrapping
        return style
    }
}
