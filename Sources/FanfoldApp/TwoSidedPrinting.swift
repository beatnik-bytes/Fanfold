import AppKit
import FanfoldKit

/// A card on both sides of one sheet. Few home printers turn the paper over; for the others the user does, between two print jobs.
@MainActor
enum TwoSidedPrinting {
    enum Choice { case oneAtATime, together, cancel }

    private static let togetherKey = "PrintsBothSidesTogether", turnedKey = "TurnsSecondSide"

    /// Whether the inside is printed the other way up. It has to be when the same end of the paper goes in first both times, as people load it.
    static func turnsInside(_ defaults: UserDefaults = .standard) -> Bool { defaults.object(forKey: turnedKey) as? Bool ?? true }

    static func ask() -> Choice {
        let alert = NSAlert()
        alert.messageText = "Can your printer print on both sides by itself?"
        alert.informativeText = "This card is one sheet, printed on both sides. If you aren't sure, print one side at a time: "
            + "Fanfold tells you when to turn the paper over."
        // The last answer comes first.
        let choices: [Choice] = UserDefaults.standard.bool(forKey: togetherKey) ? [.together, .oneAtATime] : [.oneAtATime, .together]
        for choice in choices { alert.addButton(withTitle: choice == .together ? "Both Sides at Once" : "One Side at a Time") }
        alert.addButton(withTitle: "Cancel")
        let index = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        guard choices.indices.contains(index) else { return .cancel }
        UserDefaults.standard.set(choices[index] == .together, forKey: togetherKey)
        return choices[index]
    }

    static func printOneAtATime(_ package: ProjectPackage, title: String) {
        let outside = Printing.operation(for: package, title: "\(title) (outside)", side: 0)
        guard outside.run() else { return }

        let alert = NSAlert()
        alert.messageText = "Now turn the paper over"
        alert.informativeText = "Wait for the outside to print. Put the sheet back so that the blank side is printed, "
            + "with the same end going in first as before. Then print the inside."
        alert.addButton(withTitle: "Print Inside")
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Turn the inside around (change this if it came out upside down)"
        alert.suppressionButton?.state = turnsInside() ? .on : .off
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let isTurned = alert.suppressionButton?.state == .on
        UserDefaults.standard.set(isTurned, forKey: turnedKey)

        // To the same printer, with the same choices.
        let inside = Printing.operation(for: package, title: "\(title) (inside)", info: outside.printInfo, side: 1, isTurned: isTurned)
        inside.showsPrintPanel = false
        inside.run()
    }
}
