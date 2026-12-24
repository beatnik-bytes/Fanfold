import AppKit
import ApplicationServices

/// Prints a page at its real size: never scaled to the printer's margins, which would throw off folds and tiles later.
@MainActor
public enum Printing {
    /// `side` prints one side only, for printers that can't turn the paper over; `isTurned` prints it the other way up.
    public static func operation(for package: ProjectPackage, title: String, info base: NSPrintInfo = .shared, side: Int? = nil,
                                 isTurned: Bool = false) -> NSPrintOperation {
        // A copy keeps what the user chose for the first side: the printer, the copies, the kind of paper.
        let info = base.copy() as? NSPrintInfo ?? NSPrintInfo()
        info.orientation = .portrait
        info.paperSize = package.project.paper.size
        let sheet = package.project.sheetSize, pages = side.map { [$0] } ?? Array(package.project.sheets.indices)
        info.orientation = sheet.width > sheet.height ? .landscape : .portrait
        (info.topMargin, info.bottomMargin, info.leftMargin, info.rightMargin) = (0, 0, 0, 0)
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.horizontalPagination = .clip
        info.verticalPagination = .clip
        info.scalingFactor = 1
        // Only a card has two sides: a banner's sheets are taped side by side. Printers that print one side ignore this, and use a sheet for each.
        let isTwoSided = package.project.isTwoSided && side == nil
        PMSetDuplex(PMPrintSettings(info.pmPrintSettings()), PMDuplexMode(isTwoSided ? kPMDuplexTumble : kPMDuplexNone))
        info.updateFromPMPrintSettings()
        let operation = NSPrintOperation(view: PrintedPage(package, pages: pages, isTurned: isTurned), printInfo: info)
        operation.jobTitle = title
        operation.printPanel.options = pages.count > 1 ? [.showsCopies, .showsPreview, .showsPageRange] : [.showsCopies, .showsPreview]
        Trace.print.log("\(title): paper \(info.paperSize), \(info.orientation == .landscape ? "landscape" : "portrait"), sheets \(pages)\(isTwoSided ? ", two-sided" : "")\(isTurned ? ", turned" : "")")
        return operation
    }

    /// The sides to print, one under the other.
    private final class PrintedPage: NSView {
        let renderer: PageRenderer
        let pages: [Int]
        let isTurned: Bool

        init(_ package: ProjectPackage, pages: [Int], isTurned: Bool) {
            self.pages = pages
            self.isTurned = isTurned
            renderer = PageRenderer(package)
            let sheet = package.project.sheetSize
            super.init(frame: CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height * Double(pages.count)))
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }

        override func knowsPageRange(_ range: NSRangePointer) -> Bool {
            range.pointee = NSRange(location: 1, length: pages.count)
            return true
        }

        override func rectForPage(_ page: Int) -> NSRect {
            let sheet = renderer.package.project.sheetSize
            return CGRect(x: 0, y: sheet.height * Double(page - 1), width: sheet.width, height: sheet.height)
        }

        /// At the paper's corner. AppKit would move the page into the area the printer can reach, a few points off.
        override func locationOfPrintRect(_ rect: NSRect) -> NSPoint { .zero }

        override func draw(_ dirtyRect: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            for (index, sheet) in pages.enumerated() {
                let place = rectForPage(index + 1)
                guard place.intersects(dirtyRect) else { continue }
                context.saveGState()
                context.clip(to: place)
                context.translateBy(x: 0, y: place.minY)
                if isTurned {
                    context.translateBy(x: place.width, y: place.height)
                    context.rotate(by: .pi)
                }
                renderer.drawSheet(sheet, in: context)
                context.restoreGState()
            }
        }
    }
}
