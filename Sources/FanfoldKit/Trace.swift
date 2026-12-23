import Foundation

/// Diagnostic lines by topic, off unless named in FANFOLD_TRACE ("document,render", or "all"). They go to stderr.
public enum Trace: String, CaseIterable, Sendable {
    case document, render, edit, print, art, importing = "import"

    private static let enabled = topics(in: ProcessInfo.processInfo.environment["FANFOLD_TRACE"])

    static func topics(in list: String?) -> Set<Trace> {
        let names = (list ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return names.contains("all") ? Set(allCases) : Set(names.compactMap(Trace.init(rawValue:)))
    }

    public func log(_ message: @autoclosure () -> String) {
        guard Self.enabled.contains(self) else { return }
        FileHandle.standardError.write(Data("[\(rawValue)] \(message())\n".utf8))
    }
}
