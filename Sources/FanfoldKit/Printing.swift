import AppKit

/// Prints a page at its real size: never scaled to the printer's margins, which would throw off folds and tiles later.
@MainActor
public enum Printing {
    public static func operation(for package: ProjectPackage, title: String, info base: NSPrintInfo = .shared) -> NSPrintOperation {
        let info = NSPrintInfo(dictionary: base.dictionary() as? [NSPrintInfo.AttributeKey: Any] ?? [:])
        info.orientation = .portrait
        info.paperSize = package.project.paper.size
        info.orientation = package.project.orientation == .wide ? .landscape : .portrait
        (info.topMargin, info.bottomMargin, info.leftMargin, info.rightMargin) = (0, 0, 0, 0)
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.horizontalPagination = .clip
        info.verticalPagination = .clip
        info.scalingFactor = 1
        let operation = NSPrintOperation(view: PrintedPage(package), printInfo: info)
        operation.jobTitle = title
        operation.printPanel.options = [.showsCopies, .showsPreview]
        Trace.print.log("\(title): paper \(info.paperSize), \(info.orientation == .landscape ? "landscape" : "portrait")")
        return operation
    }

    private final class PrintedPage: NSView {
        let renderer: PageRenderer

        init(_ package: ProjectPackage) {
            renderer = PageRenderer(package)
            super.init(frame: CGRect(origin: .zero, size: package.project.sheetSize))
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }

        override func knowsPageRange(_ range: NSRangePointer) -> Bool {
            range.pointee = NSRange(location: 1, length: 1)
            return true
        }

        override func rectForPage(_ page: Int) -> NSRect { bounds }

        /// At the paper's corner. AppKit would move the page into the area the printer can reach, a few points off.
        override func locationOfPrintRect(_ rect: NSRect) -> NSPoint { .zero }

        override func draw(_ dirtyRect: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            renderer.draw(in: context)
        }
    }
}
