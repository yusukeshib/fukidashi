import AppKit
import Foundation

@MainActor
enum FeedbackMarkdown {
    static func render(_ markdown: String, style: ResultTextStyle) -> NSAttributedString {
        let source = normalizeListMarkers(in: markdown)
        guard let parsed = try? AttributedString(
            markdown: source,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) else {
            return plainText(markdown, style: style)
        }

        let result = NSMutableAttributedString(
            attributedString: NSAttributedString(parsed)
        )
        apply(style, to: result)
        return result
    }

    private static func apply(_ style: ResultTextStyle, to result: NSMutableAttributedString) {
        let fullRange = NSRange(location: 0, length: result.length)
        guard fullRange.length > 0 else { return }

        result.addAttributes(
            [
                .font: style.font(),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: style.paragraphStyle()
            ],
            range: fullRange
        )

        result.enumerateAttribute(
            .inlinePresentationIntent,
            in: fullRange
        ) { value, range, _ in
            guard let number = value as? NSNumber else { return }
            let intent = InlinePresentationIntent(rawValue: number.uintValue)
            let isStrong = intent.contains(.stronglyEmphasized)
            let isCode = intent.contains(.code)

            let weight: NSFont.Weight = isStrong ? .semibold : .regular
            var font = isCode
                ? style.monospacedFont(weight: weight)
                : style.font(weight: weight)
            if intent.contains(.emphasized) {
                font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            }
            result.addAttribute(.font, value: font, range: range)

            if isCode {
                result.addAttribute(
                    .backgroundColor,
                    value: NSColor.separatorColor.withAlphaComponent(0.3),
                    range: range
                )
            }
        }

        result.removeAttribute(.inlinePresentationIntent, range: fullRange)
        result.removeAttribute(.link, range: fullRange)
    }

    static func plainText(
        _ value: String,
        style: ResultTextStyle,
        weight: NSFont.Weight = .regular
    ) -> NSAttributedString {
        NSAttributedString(
            string: value,
            attributes: [
                .font: style.font(weight: weight),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: style.paragraphStyle()
            ]
        )
    }

    private static func normalizeListMarkers(in markdown: String) -> String {
        markdown
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                let value = String(line)
                let indentation = value.prefix { $0 == " " || $0 == "\t" }
                let content = value.dropFirst(indentation.count)
                guard content.hasPrefix("- ") else { return value }
                return "\(indentation)• \(content.dropFirst(2))"
            }
            .joined(separator: "\n")
    }
}
