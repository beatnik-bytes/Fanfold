import Foundation

/// A stretch of text with a look of its own. Its length counts UTF-16 units, as AppKit does.
public struct StyleRun: Codable, Equatable, Sendable {
    public var length: Int
    public var style: TextStyle

    public init(length: Int, style: TextStyle) {
        self.length = length
        self.style = style
    }
}

/// Text ready to be laid out. Most text has one look; `runs` is empty then, and otherwise covers all of the text.
public struct StyledText: Equatable, Sendable {
    public var text: String
    public var style: TextStyle
    public var runs: [StyleRun]

    public init(_ text: String, _ style: TextStyle, runs: [StyleRun] = []) {
        self.text = text
        self.style = style
        self.runs = runs.reduce(0) { $0 + $1.length } == text.utf16.count ? runs : []
    }

    /// From pieces, each with its look; pieces that look the same become one.
    public init(pieces: [(text: String, style: TextStyle)], otherwise: TextStyle = TextStyle()) {
        let text = pieces.map(\.text).joined()
        let runs = StyledText.joined(pieces.map { StyleRun(length: $0.text.utf16.count, style: $0.style) })
        self.init(text, runs.first?.style ?? otherwise, runs: runs.count > 1 ? runs : [])
    }

    /// The text after one edit; the parts that weren't edited keep their looks. Several edits must come one at a time: what lies between
    /// two of them can't be told from what was replaced.
    public func edited(to new: String) -> StyledText {
        StyledText(new, style, runs: Self.runs(runs, from: text, to: new))
    }

    private static func joined(_ runs: [StyleRun]) -> [StyleRun] {
        runs.reduce(into: []) { result, run in
            guard run.length > 0 else { return }
            if result.last?.style == run.style { result[result.count - 1].length += run.length } else { result.append(run) }
        }
    }

    /// The runs after an edit. What was typed takes the look of what is before it, or after it at the start.
    static func runs(_ runs: [StyleRun], from old: String, to new: String) -> [StyleRun] {
        guard !runs.isEmpty, old != new else { return runs }
        let (a, b) = (Array(old.utf16), Array(new.utf16))
        var start = 0
        while start < min(a.count, b.count), a[start] == b[start] { start += 1 }
        var end = 0
        while end < min(a.count, b.count) - start, a[a.count - 1 - end] == b[b.count - 1 - end] { end += 1 }
        var looks = runs.flatMap { Array(repeating: $0.style, count: $0.length) }
        guard looks.count == a.count, !b.isEmpty else { return [] }
        let look = looks[max(start - 1, 0)]
        looks.replaceSubrange(start..<(a.count - end), with: Array(repeating: look, count: b.count - end - start))
        return joined(looks.map { StyleRun(length: 1, style: $0) })
    }

    /// The runs after the look of the whole text was changed: only what was changed changes in each run, and sizes keep their
    /// proportions.
    static func runs(_ runs: [StyleRun], restyledFrom old: TextStyle, to new: TextStyle) -> [StyleRun] {
        guard !runs.isEmpty, old != new else { return runs }
        return joined(runs.map { run in
            var run = run
            if old.family != new.family { run.style.family = new.family }
            if old.size != new.size { run.style.size *= new.size / old.size }
            if old.bold != new.bold { run.style.bold = new.bold }
            if old.italic != new.italic { run.style.italic = new.italic }
            if old.color != new.color { run.style.color = new.color }
            if old.alignment != new.alignment { run.style.alignment = new.alignment }
            return run
        })
    }
}
