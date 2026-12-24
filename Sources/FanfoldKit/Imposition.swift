import CoreGraphics

/// What is edited as one page. Everything but a card has only a front.
public enum Panel: String, Codable, CodingKeyRepresentable, CaseIterable, Sendable {
    /// The inside is one page across the fold, so that a picture or words can cross it.
    case front, inside, back
}

public enum Fold: String, Codable, CaseIterable, Sendable {
    /// One side of a sheet, folded twice.
    case quarter
    /// Both sides of a sheet, folded once.
    case half
}

/// Where a panel is on a sheet, in points from the sheet's top left corner.
public struct Placement: Equatable, Sendable {
    public var panel: Panel
    public var frame: CGRect
    /// Printed upside down, for the fold to turn it upright.
    public var isTurned = false
    /// The part of the sheet it may use, if not all of its frame.
    public var clip: CGRect?
}

extension Project {
    public var panels: [Panel] { kind == .card ? Panel.allCases : [.front] }

    /// Whether its sheets are the two sides of one piece of paper.
    public var isTwoSided: Bool { kind == .card && fold == .half }

    /// The space to design in.
    public func size(of panel: Panel) -> CGSize {
        if kind == .banner { return bannerSize }
        guard kind == .card else { return sheetSize }
        let sheet = paper.size
        var size = fold == .quarter ? CGSize(width: sheet.width / 2, height: sheet.height / 2) : CGSize(width: sheet.height / 2, height: sheet.width)
        // A wide card is the same card lying down, with its fold at the top.
        if orientation == .wide { size = CGSize(width: size.height, height: size.width) }
        guard panel == .inside else { return size }
        return orientation == .tall ? CGSize(width: size.width * 2, height: size.height) : CGSize(width: size.width, height: size.height * 2)
    }

    /// One sheet as it lies in front of you, in points.
    public var sheetSize: CGSize {
        let tall = paper.size, wide = CGSize(width: tall.height, height: tall.width)
        // A half-fold card is half as wide as its sheet, so a tall card needs a wide sheet.
        return (orientation == .tall) == (fold != .half) ? tall : wide
    }

    /// The panels on each side to be printed, the outside first. The second side is turned over along the paper's short edge.
    public var sheets: [[Placement]] {
        let sheet = CGRect(origin: .zero, size: sheetSize)
        if kind == .banner { return bannerSheets }
        guard kind == .card else { return [[Placement(panel: .front, frame: sheet)]] }
        let (left, right) = sheet.divided(atDistance: sheet.width / 2, from: .minXEdge)
        let (top, bottom) = sheet.divided(atDistance: sheet.height / 2, from: .minYEdge)
        let isTall = orientation == .tall
        // A tall card is turned like a page to see its back, so the back is upright beside the front. A wide one's back is above the front, over
        // the fold, and turning the card sideways would show it upside down.
        switch fold {
        case .half:
            return [[Placement(panel: .front, frame: isTall ? right : bottom), Placement(panel: .back, frame: isTall ? left : top, isTurned: !isTall)],
                    [Placement(panel: .inside, frame: sheet)]]
        default:
            // Folding the half with the inside behind the other turns it over.
            return [[Placement(panel: .front, frame: right.intersection(bottom)),
                     Placement(panel: .back, frame: isTall ? left.intersection(bottom) : right.intersection(top), isTurned: !isTall),
                     Placement(panel: .inside, frame: isTall ? top : left, isTurned: true)]]
        }
    }

    /// Where the paper is folded, in the order to fold it.
    public var folds: [(from: CGPoint, to: CGPoint)] {
        guard kind == .card else { return [] }
        let size = sheetSize
        let across = (from: CGPoint(x: 0, y: size.height / 2), to: CGPoint(x: size.width, y: size.height / 2))
        let down = (from: CGPoint(x: size.width / 2, y: 0), to: CGPoint(x: size.width / 2, y: size.height))
        switch (fold, orientation) {
        case (.half, .tall): return [down]
        case (.half, .wide): return [across]
        case (_, .tall): return [across, down]
        case (_, .wide): return [down, across]
        }
    }

    /// Space to leave at a page's edge. Cards are small, and only some of their edges are the paper's.
    public var margin: CGFloat {
        switch kind {
        case .card: 24
        // All of a banner's page is inside what the printer can reach.
        case .banner: 12
        default: Self.margin
        }
    }

    /// Where new things go: the middle, or inside a card the middle of its second half, not on the fold.
    public func middle(of panel: Panel) -> CGPoint {
        let size = size(of: panel)
        guard panel == .inside else { return CGPoint(x: size.width / 2, y: size.height / 2) }
        return orientation == .tall ? CGPoint(x: size.width * 0.75, y: size.height / 2) : CGPoint(x: size.width / 2, y: size.height * 0.75)
    }

    /// The width that is not across a fold.
    func room(on panel: Panel) -> CGFloat { panel == .inside && orientation == .tall ? size(of: panel).width / 2 : size(of: panel).width }
}

/// Words to start a card with.
public enum Greeting: String, CaseIterable, Sendable {
    case blank, birthday, thanks, holidays, congratulations, getWell, thinkingOfYou

    public var words: (front: String, inside: String) {
        switch self {
        case .blank: ("", "")
        case .birthday: ("Happy\nBirthday!", "Wishing you a day\nas special as you are.")
        case .thanks: ("Thank You", "Your kindness\nmeans so much.")
        case .holidays: ("Happy\nHolidays", "Warm wishes for the season\nand the new year.")
        case .congratulations: ("Hooray!", "Congratulations!\nYou did it.")
        case .getWell: ("Get Well\nSoon", "Hoping you feel better\nvery soon.")
        case .thinkingOfYou: ("Thinking\nof You", "Just a note to say\nyou are on my mind.")
        }
    }
}

extension Project {
    public static func card(_ fold: Fold = .quarter, paper: Paper = .letter, orientation: Orientation = .tall, greeting: Greeting = .blank) -> Project {
        var project = Project(kind: .card, paper: paper, orientation: orientation, fold: fold)
        let words = greeting.words, front = project.size(of: .front), margin = project.margin
        guard !words.front.isEmpty else { return project }
        let height = words.front.contains("\n") ? 0.36 : 0.24
        let headline = Headline(text: words.front, style: TextStyle(bold: true, color: .red, alignment: .center), shape: .arch)
        project.objects.append(PageObject(frame: CGRect(x: margin, y: margin * 1.5, width: front.width - 2 * margin, height: front.height * height),
                                          content: .headline(headline)))
        let width = project.room(on: .inside) - 2 * margin
        let box = TextBox(text: words.inside, style: TextStyle(size: fold == .quarter ? 18 : 24, alignment: .center), vertical: .middle)
        project.objects.append(PageObject(panel: .inside, frame: CGRect(center: project.middle(of: .inside), size: CGSize(width: width, height: 120)),
                                          content: .text(box)))
        return project
    }
}
