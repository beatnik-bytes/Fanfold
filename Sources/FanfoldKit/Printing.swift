import AppKit
import ApplicationServices

/// Prints a page at its real size: never scaled to the printer's margins, which would throw off folds and tiles later.
@MainActor
public enum Printing {
    public static func operation(for package: ProjectPackage, title: String, info base: NSPrintInfo = .shared) -> NSPrintOperation {
        let info = NSPrintInfo(dictionary: base.dictionary() as? [NSPrintInfo.AttributeKey: Any] ?? [:])
        info.orientation = .portrait
        info.paperSize = package.project.paper.size
        let sheet = package.project.sheetSize, sides = package.project.sheets.count
        info.orientation = sheet.width > sheet.height ? .landscape : .portrait
        (info.topMargin, info.bottomMargin, info.leftMargin, info.rightMargin) = (0, 0, 0, 0)
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.horizontalPagination = .clip
        info.verticalPagination = .clip
        info.scalingFactor = 1
        if sides > 1 {
            // A choice the user can change; printers that print one side ignore it, and then the pages go through one after the other.
            PMSetDuplex(PMPrintSettings(info.pmPrintSettings()), PMDuplexMode(kPMDuplexTumble))
            info.updateFromPMPrintSettings()
        }
        let operation = NSPrintOperation(view: PrintedPage(package), printInfo: info)
        operation.jobTitle = title
        operation.printPanel.options = sides > 1 ? [.showsCopies, .showsPreview, .showsPageRange] : [.showsCopies, .showsPreview]
        Trace.print.log("\(title): paper \(info.paperSize), \(info.orientation == .landscape ? "landscape" : "portrait"), \(sides) sides")
        return operation
    }

    /// The sides to print, one under the other.
    private final class PrintedPage: NSView {
        let renderer: PageRenderer

        init(_ package: ProjectPackage) {
            renderer = PageRenderer(package)
            let sheet = package.project.sheetSize
            super.init(frame: CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height * Double(package.project.sheets.count)))
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }

        override func knowsPageRange(_ range: NSRangePointer) -> Bool {
            range.pointee = NSRange(location: 1, length: renderer.package.project.sheets.count)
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
            for sheet in renderer.package.project.sheets.indices {
                let place = rectForPage(sheet + 1)
                guard place.intersects(dirtyRect) else { continue }
                context.saveGState()
                context.clip(to: place)
                context.translateBy(x: 0, y: place.minY)
                renderer.drawSheet(sheet, in: context)
                context.restoreGState()
            }
        }
    }
}
