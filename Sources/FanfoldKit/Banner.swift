import CoreGraphics
import Foundation

/// A banner is one long page, printed in pieces on sheets that lie end to end. Printers leave the paper's edges blank, so each sheet repeats the
/// end of the one before it: cut that sheet's edge at its marks and tape it over the one before.
extension Project {
    public static let longest = 20
    /// More than laser and inkjet printers leave blank.
    static let blank: CGFloat = 18
    /// What two neighboring sheets both show.
    static let overlap: CGFloat = 36

    /// Wide banners go across, tall ones down; both along the paper's long side.
    private var isAcross: Bool { orientation == .wide }
    private var step: CGFloat { paper.size.height - 2 * Self.blank - Self.overlap }

    var bannerSize: CGSize {
        let along = step * CGFloat(length ?? 1) + Self.overlap, across = paper.size.width - 2 * Self.blank
        return isAcross ? CGSize(width: along, height: across) : CGSize(width: across, height: along)
    }

    var bannerSheets: [[Placement]] {
        let room = CGRect(origin: .zero, size: sheetSize).insetBy(dx: Self.blank, dy: Self.blank)
        return (0..<(length ?? 1)).map { sheet in
            let start = step * CGFloat(sheet)
            let origin = CGPoint(x: room.minX - (isAcross ? start : 0), y: room.minY - (isAcross ? 0 : start))
            return [Placement(panel: .front, frame: CGRect(origin: origin, size: bannerSize), clip: room)]
        }
    }

    /// Where the sheets are joined, along the banner from its start: the middle of what they both show.
    public var seams: [CGFloat] {
        guard kind == .banner, let length else { return [] }
        return (1..<max(length, 1)).map { step * CGFloat($0) + Self.overlap / 2 }
    }

    /// The length for these words at a natural width.
    static func length(for headline: Headline, paper: Paper, orientation: Orientation) -> Int {
        let shape = headline.naturalShape
        let page = Project(kind: .banner, paper: paper, orientation: orientation, length: 1), size = page.bannerSize
        let along = orientation == .wide ? size.height * shape : size.width / shape
        return min(max(Int(((along - overlap) / page.step).rounded()), 1), longest)
    }

    /// Words filling a banner, which is as long as they need unless a length is given.
    public static func banner(_ words: String, paper: Paper = .letter, orientation: Orientation = .wide, length: Int? = nil) -> Project {
        // Down a tall banner go the letters one by one, with a gap between words.
        let text = orientation == .wide ? words : words.map { $0 == " " ? "" : String($0) }.joined(separator: "\n")
        let headline = Headline(text: text, style: TextStyle(bold: true, color: .red, alignment: .center))
        var project = Project(kind: .banner, paper: paper, orientation: orientation,
                              length: length ?? self.length(for: headline, paper: paper, orientation: orientation))
        guard words.contains(where: { !$0.isWhitespace }) else { return project }
        let frame = CGRect(origin: .zero, size: project.bannerSize).insetBy(dx: project.margin, dy: project.margin)
        project.objects.append(PageObject(frame: frame, content: .headline(headline)))
        return project
    }
}
