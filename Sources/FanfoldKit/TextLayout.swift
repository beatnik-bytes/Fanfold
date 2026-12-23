import AppKit

/// Turning styled text into something to draw or edit. The page and the in-place editor both use this, so text doesn't move
/// when it is clicked.
public enum TextLayout {
    public static func font(_ style: TextStyle, scale: Double = 1) -> NSFont {
        var traits: NSFontDescriptor.SymbolicTraits = []
        if style.bold { traits.insert(.bold) }
        if style.italic { traits.insert(.italic) }
        let size = style.size * scale
        let plain = NSFontDescriptor(fontAttributes: [.family: style.family])
        // A family may have no bold or italic: then its plain face; and a Mac may not have the family at all.
        return NSFont(descriptor: plain.withSymbolicTraits(traits), size: size) ?? NSFont(descriptor: plain, size: size)
            ?? .systemFont(ofSize: size)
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

    public static func size(_ text: String, _ style: TextStyle, scale: Double = 1, width: CGFloat) -> CGSize {
        NSAttributedString(string: text, attributes: attributes(style, scale: scale))
            .boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: options).size
    }

    /// The largest scale, down to `smallest`, at which the text fits without breaking a word.
    static func fit(_ text: String, _ style: TextStyle, in size: CGSize, smallest: Double) -> (scale: Double, fits: Bool) {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var scale = 1.0
        while true {
            let widest = words.map { ceil(self.size($0, style, scale: scale, width: .greatestFiniteMagnitude).width) }.max() ?? 0
            let fits = widest <= size.width && self.size(text, style, scale: scale, width: size.width).height <= size.height + 0.5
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
