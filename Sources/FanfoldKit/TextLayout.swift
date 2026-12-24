import AppKit
import os

/// Turning styled text into something to draw or edit. The page and the in-place editor both use this, so text doesn't move
/// when it is clicked.
public enum TextLayout {
    private struct Face: Hashable {
        var family: String
        var bold: Bool
        var italic: Bool
    }

    /// Faces already found. The lock is also held while looking one up: when several threads ask macOS for a bold or italic face at the same
    /// moment, its font service sometimes never answers any of them, or says that a font isn't there. So whatever looks for fonts does it here.
    private static let faces = OSAllocatedUnfairLock(uncheckedState: [Face: NSFont]())

    static func withFonts<Result>(_ body: () throws -> Result) rethrows -> Result { try faces.withLockUnchecked { _ in try body() } }

    /// Whether this Mac has a font family. A busy Mac sometimes gives another font for one it has, so the list of all fonts is asked too.
    static func hasFamily(_ name: String) -> Bool { withFonts { isInstalled(name) } }

    private static func isInstalled(_ name: String) -> Bool {
        if NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: name]), size: 12)?.familyName == name { return true }
        return (CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []).contains(name)
    }

    public static func font(_ style: TextStyle, scale: Double = 1) -> NSFont {
        let size = style.size * scale
        let face = Face(family: style.family, bold: style.bold, italic: style.italic)
        return faces.withLockUnchecked { faces in
            if let found = faces[face] { return found.withSize(size) }
            var traits: NSFontDescriptor.SymbolicTraits = []
            if style.bold { traits.insert(.bold) }
            if style.italic { traits.insert(.italic) }
            let plain = NSFontDescriptor(fontAttributes: [.family: style.family])
            // A family may have no bold or italic: then its plain face; and a Mac may not have the family at all.
            guard let font = NSFont(descriptor: plain.withSymbolicTraits(traits), size: size) ?? NSFont(descriptor: plain, size: size)
            else { return .systemFont(ofSize: size) }
            // Not remembered if it is another font by mistake, so that the next look can be right.
            if font.familyName == style.family || !isInstalled(style.family) { faces[face] = font }
            return font
        }
    }

    public static func attributes(_ style: TextStyle, scale: Double = 1) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = switch style.alignment {
        case .left: .left
        case .center: .center
        case .right: .right
        }
        return [.font: font(style, scale: scale), .paragraphStyle: paragraph,
                .foregroundColor: NSColor(cgColor: style.color.cgColor) ?? .black]
    }

    static let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    public static func attributed(_ text: StyledText, scale: Double = 1) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text.text, attributes: attributes(text.style, scale: scale))
        var start = 0
        for run in text.runs {
            result.setAttributes(attributes(run.style, scale: scale), range: NSRange(location: start, length: run.length))
            start += run.length
        }
        return result
    }

    public static func size(_ text: String, _ style: TextStyle, scale: Double = 1, width: CGFloat) -> CGSize {
        size(attributed(StyledText(text, style), scale: scale), width: width)
    }

    public static func size(_ text: StyledText, scale: Double = 1, width: CGFloat) -> CGSize {
        size(attributed(text, scale: scale), width: width)
    }

    private static func size(_ text: NSAttributedString, width: CGFloat) -> CGSize {
        text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: options).size
    }

    /// The largest scale, down to `smallest`, at which the text fits without breaking a word.
    static func fit(_ text: StyledText, in size: CGSize, smallest: Double) -> (scale: Double, fits: Bool) {
        let words = text.text.split(whereSeparator: \.isWhitespace).map { NSRange($0.startIndex..<$0.endIndex, in: text.text) }
        var scale = 1.0
        while true {
            let all = attributed(text, scale: scale)
            let widest = words.map { ceil(self.size(all.attributedSubstring(from: $0), width: .greatestFiniteMagnitude).width) }.max() ?? 0
            let fits = widest <= size.width && self.size(all, width: size.width).height <= size.height + 0.5
            if fits || scale <= smallest { return (scale, fits) }
            scale = max(scale - 0.05, smallest)
        }
    }

    /// Where text of this height starts in a box.
    public static func top(of height: CGFloat, in frame: CGRect, _ vertical: TextBox.Vertical) -> CGFloat {
        switch vertical {
        case .top: frame.minY
        case .middle: frame.minY + max(0, (frame.height - height) / 2)
        case .bottom: frame.minY + max(0, frame.height - height)
        }
    }
}
