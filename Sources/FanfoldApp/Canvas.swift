import AppKit
import FanfoldKit
import SwiftUI

/// The page in its scroll view. Selection and the rest are passed as values too, so that a change of them updates the view.
struct Canvas: NSViewRepresentable {
    @Binding var package: ProjectPackage
    let editor: Editor
    let state: EditorState
    let panel: Panel
    let selection: UUID?
    let day: String?
    let editing: TextTarget?
    let zoom: Double?

    func makeNSView(context: Context) -> CanvasScrollView {
        CanvasScrollView(canvas: CanvasView(package: package, state: state) { change in change(&package) })
    }

    func updateNSView(_ view: CanvasScrollView, context: Context) {
        view.canvas.edit = { change in change(&package) }
        view.canvas.editor = editor
        view.canvas.package = package
        view.canvas.update()
        view.zoom = zoom
    }
}

final class CanvasScrollView: NSScrollView {
    let canvas: CanvasView
    /// nil keeps the whole page in view.
    var zoom: Double? { didSet { applyZoom() } }

    init(canvas: CanvasView) {
        self.canvas = canvas
        super.init(frame: .zero)
        contentView = CenteringClipView()
        documentView = canvas
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        allowsMagnification = true
        // A long banner is 200 inches.
        minMagnification = 0.02
        maxMagnification = 8
        backgroundColor = .underPageBackgroundColor
        NotificationCenter.default.addObserver(self, selector: #selector(pinched), name: NSScrollView.didEndLiveMagnifyNotification,
                                               object: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private func pinched() { canvas.state.zoom = magnification }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        applyZoom()
    }

    func applyZoom() {
        let page = canvas.frame.size
        guard frame.width > 0, frame.height > 0, page.width > 0 else { return }
        let new = zoom ?? min(contentSize.width / page.width, contentSize.height / page.height)
        if abs(magnification - new) > 0.0001 { magnification = new }
        canvas.state.shownZoom = magnification
        canvas.needsDisplay = true
    }
}

private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var bounds = super.constrainBoundsRect(proposed)
        guard let document = documentView?.frame else { return bounds }
        if bounds.width > document.width { bounds.origin.x = document.midX - bounds.width / 2 }
        if bounds.height > document.height { bounds.origin.y = document.midY - bounds.height / 2 }
        return bounds
    }
}

/// The page, edited directly. Its coordinates are the page's: points from the paper's top left corner.
final class CanvasView: NSView, NSTextViewDelegate, NSMenuItemValidation {
    static let desk: CGFloat = 28
    static let jpeg = NSPasteboard.PasteboardType("public.jpeg")
    static let objectType = NSPasteboard.PasteboardType("com.beatnik-bytes.fanfold.object")

    var package: ProjectPackage
    let state: EditorState
    var edit: ((inout ProjectPackage) -> Void) -> Void
    /// What the menus use while this page's window is in front.
    var editor: Editor?

    private enum Drag {
        case move(from: CGPoint, PageObject)
        case resize(Handle, PageObject)
    }

    private var drag: Drag?
    /// The dragged object as it is now; the project gets it when the mouse is released, as one step to undo.
    private(set) var draft: PageObject?
    private var guides: Snapping.Result?

    private(set) var textView: NSTextView?
    private var textTarget: TextTarget?
    private var savedText = ""
    /// What is in the text view, with its looks, followed edit by edit.
    private var typed: StyledText?
    private var monitor: Any?

    init(package: ProjectPackage, state: EditorState, edit: @escaping ((inout ProjectPackage) -> Void) -> Void) {
        self.package = package
        self.state = state
        self.edit = edit
        super.init(frame: .zero)
        registerForDraggedTypes([Self.objectType, .fileURL, .png, .tiff, .pdf, Self.jpeg])
        update()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private var page: CGSize { package.project.size(of: panel) }
    /// A card's front, if the project was a card and undo made it something else.
    private var panel: Panel { package.project.panels.contains(state.panel) ? state.panel : .front }
    private var selected: PageObject? { state.selection.flatMap { package[$0] } }
    private var points: CGFloat { 1 / max(enclosingScrollView?.magnification ?? 1, 0.01) }

    override func viewWillMove(toWindow new: NSWindow?) {
        let center = NotificationCenter.default
        if let window {
            for name in [NSWindow.didBecomeMainNotification, NSWindow.willCloseNotification] {
                center.removeObserver(self, name: name, object: window)
            }
            FrontPage.shared.windowLeft(self)
        }
        if let new {
            center.addObserver(self, selector: #selector(windowBecameMain), name: NSWindow.didBecomeMainNotification, object: new)
            center.addObserver(self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification, object: new)
            if new.isMainWindow { FrontPage.shared.windowBecameMain(self) }
        }
    }

    @objc private func windowBecameMain() { FrontPage.shared.windowBecameMain(self) }
    @objc private func windowWillClose() { FrontPage.shared.windowLeft(self) }

    /// Follows the project and the state after either has changed.
    func update() {
        let size = CGSize(width: page.width + 2 * Self.desk, height: page.height + 2 * Self.desk)
        if frame.size != size {
            setFrameSize(size)
            setBoundsOrigin(CGPoint(x: -Self.desk, y: -Self.desk))
            (enclosingScrollView as? CanvasScrollView)?.applyZoom()
        }
        if textTarget != state.editing {
            closeTextView()
            if let target = state.editing { openTextView(target) }
        } else if textTarget != nil {
            placeTextView()
        }
        needsDisplay = true
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let sheet = CGRect(origin: .zero, size: page)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -2), blur: 8, color: CGColor(gray: 0, alpha: 0.4))
        context.setFillColor(.white)
        context.fill(sheet)
        context.restoreGState()

        var shown = package
        if let draft { shown[draft.id] = draft }
        var renderer = PageRenderer(shown)
        renderer.pixel = convertFromBacking(NSSize(width: 1, height: 1)).width
        context.saveGState()
        context.clip(to: sheet)
        renderer.draw(panel, in: context, hidden: textTarget)
        context.restoreGState()
        drawFolds(context)
        for (target, frame) in renderer.overflows(on: panel) where target != textTarget { drawOverflowMark(in: frame, context) }
        if let object = draft ?? selected { drawSelection(of: object, context) }
        drawGuides(context)
    }

    /// Where the inside of a card is folded or a banner's sheets are joined; not printed.
    private func drawFolds(_ context: CGContext) {
        let isTall = package.project.orientation == .tall
        // A card's inside opens sideways if the card is tall; a tall banner's sheets lie one under the other.
        let across = package.project.kind == .banner ? isTall : !isTall
        let places = panel == .inside ? [(across ? page.height : page.width) / 2] : package.project.seams
        guard !places.isEmpty else { return }
        context.saveGState()
        context.setStrokeColor(CGColor(gray: 0.6, alpha: 1))
        context.setLineWidth(points)
        context.setLineDash(phase: 0, lengths: [6 * points, 4 * points])
        context.strokeLineSegments(between: places.flatMap {
            across ? [CGPoint(x: 0, y: $0), CGPoint(x: page.width, y: $0)] : [CGPoint(x: $0, y: 0), CGPoint(x: $0, y: page.height)]
        })
        context.restoreGState()
    }

    /// A red corner: some of this text will be missing on paper.
    private func drawOverflowMark(in frame: CGRect, _ context: CGContext) {
        let side = 10 * points
        context.setFillColor(NSColor.systemRed.cgColor)
        context.move(to: CGPoint(x: frame.maxX, y: frame.maxY))
        context.addLine(to: CGPoint(x: frame.maxX - side, y: frame.maxY))
        context.addLine(to: CGPoint(x: frame.maxX, y: frame.maxY - side))
        context.fillPath()
    }

    private func drawSelection(of object: PageObject, _ context: CGContext) {
        let corners = [Handle.topLeft, .topRight, .bottomRight, .bottomLeft].map { object.position(of: $0) }
        context.setStrokeColor(NSColor.controlAccentColor.cgColor)
        context.setLineWidth(1.5 * points)
        if case .calendar(let calendar) = object.content, let key = state.day,
           let day = CalendarLayout(calendar, in: object.frame).days.first(where: { $0.cell.key == key && $0.isWritable }) {
            context.saveGState()
            context.translateBy(x: object.frame.midX, y: object.frame.midY)
            context.rotate(by: object.rotation * .pi / 180)
            context.translateBy(x: -object.frame.midX, y: -object.frame.midY)
            context.setLineWidth(2.5 * points)
            context.stroke(day.frame)
            context.restoreGState()
        }
        context.addLines(between: corners)
        context.closePath()
        context.strokePath()
        guard textTarget == nil else { return }
        context.setFillColor(.white)
        for handle in Handle.allCases {
            let square = CGRect(center: object.position(of: handle), size: CGSize(width: 8 * points, height: 8 * points))
            context.fill(square)
            context.stroke(square)
        }
    }

    private func drawGuides(_ context: CGContext) {
        guard let guides else { return }
        context.setStrokeColor(NSColor.systemPink.cgColor)
        context.setLineWidth(points)
        if let x = guides.vertical { context.strokeLineSegments(between: [CGPoint(x: x, y: 0), CGPoint(x: x, y: page.height)]) }
        if let y = guides.horizontal { context.strokeLineSegments(between: [CGPoint(x: 0, y: y), CGPoint(x: page.width, y: y)]) }
    }

    // MARK: Mouse

    private func place(of event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    private func day(at point: CGPoint, in object: PageObject) -> String? {
        guard case .calendar(let calendar) = object.content else { return nil }
        return CalendarLayout(calendar, in: object.frame).day(at: object.unrotated(point))?.cell.key
    }

    override func mouseDown(with event: NSEvent) {
        stopEditing()
        window?.makeFirstResponder(self)
        let point = place(of: event)
        if let object = selected, let handle = Handle.allCases.first(where: {
            let position = object.position(of: $0)
            return hypot(position.x - point.x, position.y - point.y) <= 7 * points
        }) {
            drag = .resize(handle, object)
            return
        }
        guard let object = package.object(at: point, on: panel) else {
            state.select(nil)
            needsDisplay = true
            return
        }
        let day = day(at: point, in: object)
        state.select(object.id, day: day)
        if event.clickCount == 2 {
            editSelection()
        } else if day == nil {
            // A calendar moves by its title, not by its days, where a slip of the hand would shift the whole month.
            drag = .move(from: point, object)
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = place(of: event)
        switch drag {
        case .move(let start, let object):
            let offset = CGPoint(x: point.x - start.x, y: point.y - start.y)
            guard draft != nil || hypot(offset.x, offset.y) > 3 * points else { return }
            var moved = object
            moved.frame = object.frame.offsetBy(dx: offset.x, dy: offset.y)
            guides = nil
            if !event.modifierFlags.contains(.command), object.rotation == 0 {
                let others = package.objects(on: panel).filter { $0.id != object.id && $0.rotation == 0 }.map(\.frame)
                let snapped = Snapping(page: page, margin: package.project.margin, others: others + halves).snap(moved.frame, within: 5 * points)
                moved.frame = snapped.frame
                guides = snapped
            }
            draft = moved
        case .resize(let handle, let object):
            var keepsShape = event.modifierFlags.contains(.shift)
            if case .picture = object.content { keepsShape.toggle() }
            draft = object.resized(handle, to: point, keepingShape: keepsShape)
        case nil: return
        }
        autoscroll(with: event)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if let draft, draft != package[draft.id] {
            change("move or resize") { $0[draft.id] = draft }
        }
        (drag, draft, guides) = (nil, nil, nil)
        needsDisplay = true
    }

    /// Every change to the project from the canvas.
    private func change(_ name: String, _ body: (inout ProjectPackage) -> Void) {
        Trace.edit.log(name)
        body(&package)
        let new = package
        edit { $0 = new }
        update()
    }

    // MARK: Keys and menus

    override func keyDown(with event: NSEvent) {
        let step = event.modifierFlags.contains(.shift) ? 10.0 : 1.0
        switch event.specialKey {
        case .leftArrow: arrow(-step, 0, days: -1)
        case .rightArrow: arrow(step, 0, days: 1)
        case .upArrow: arrow(0, -step, days: -7)
        case .downArrow: arrow(0, step, days: 7)
        case .delete, .deleteForward, .backspace: delete(nil)
        case .carriageReturn, .enter: editSelection()
        case .tab: selectNext(1)
        case .backTab: selectNext(-1)
        default:
            if event.keyCode == 53 {
                if state.day != nil { state.day = nil } else { state.select(nil) }
                update()
            } else if state.day != nil, event.modifierFlags.isDisjoint(with: [.command, .control]),
                      let first = event.characters?.unicodeScalars.first, !CharacterSet.controlCharacters.contains(first) {
                // Typing with a day chosen writes in it.
                editSelection()
                textView?.keyDown(with: event)
            } else {
                super.keyDown(with: event)
            }
        }
    }

    /// Arrows go from day to day in a calendar, and otherwise nudge the object.
    private func arrow(_ x: Double, _ y: Double, days: Int) {
        guard let object = selected else { return }
        if case .calendar(let calendar) = object.content, let day = state.day {
            state.day = calendar.day(after: day, by: days) ?? day
            update()
        } else {
            change("nudge") { $0[object.id]?.frame = object.frame.offsetBy(dx: x, dy: y) }
        }
    }

    /// The halves of a card's inside, to center things in.
    private var halves: [CGRect] {
        guard panel == .inside else { return [] }
        let sheet = CGRect(origin: .zero, size: page), isTall = package.project.orientation == .tall
        let (a, b) = sheet.divided(atDistance: (isTall ? page.width : page.height) / 2, from: isTall ? .minXEdge : .minYEdge)
        return [a, b]
    }

    private func selectNext(_ step: Int) {
        let ids = package.objects(on: panel).map(\.id)
        guard !ids.isEmpty else { return }
        let index = state.selection.flatMap(ids.firstIndex(of:)).map { ($0 + step + ids.count) % ids.count }
        state.select(ids[index ?? (step > 0 ? 0 : ids.count - 1)])
        update()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(copy(_:)), #selector(cut(_:)), #selector(delete(_:)): selected != nil
        default: true
        }
    }

    @objc func delete(_ sender: Any?) {
        guard let object = selected else { return }
        if let day = state.day, case .calendar(let calendar) = object.content {
            // Empties the day; the month itself goes only when no day is chosen.
            guard !calendar[day: day].text.isEmpty else { return }
            change("clear day") { $0.setText("", of: .day(object.id, day)) }
        } else {
            state.select(nil)
            change("delete") { $0[object.id] = nil }
        }
    }

    @objc func copy(_ sender: Any?) {
        guard let object = selected, let clipping = package.clipping(of: object.id), let data = try? JSONEncoder().encode(clipping)
        else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: Self.objectType)
        if let text = package.text(of: .box(object.id)) { NSPasteboard.general.setString(text, forType: .string) }
    }

    @objc func cut(_ sender: Any?) {
        guard let object = selected else { return }
        copy(sender)
        state.select(nil)
        change("cut") { $0[object.id] = nil }
    }

    @objc func paste(_ sender: Any?) { insert(from: .general, at: nil) }

    /// Adds what a pasteboard holds: one of our objects, a picture, or text.
    @discardableResult
    func insert(from pasteboard: NSPasteboard, at point: CGPoint?) -> Bool {
        var added: UUID?
        let panel = panel
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if let data = pasteboard.data(forType: Self.objectType), let clipping = try? JSONDecoder().decode(Clipping.self, from: data) {
            change("paste object") { added = $0.paste(clipping, at: point, on: panel) }
        } else if !urls.isEmpty {
            change("add files") { package in
                for url in urls {
                    guard let data = try? Data(contentsOf: url) else { continue }
                    added = package.addPicture(data, type: url.pathExtension, at: point, on: panel) ?? added
                }
            }
        } else if let type = pasteboard.availableType(from: [.pdf, Self.jpeg, .png, .tiff]), let data = pasteboard.data(forType: type) {
            let name = [.pdf: "pdf", Self.jpeg: "jpg", .png: "png"][type] ?? "tiff"
            change("add picture") { added = $0.addPicture(data, type: name, at: point, on: panel) }
        } else if let text = pasteboard.string(forType: .string), !text.isEmpty {
            change("paste text") { package in
                let id = package.addText(at: point, on: panel)
                package.setText(text, of: .box(id))
                package.growToFit(id)
                added = id
            }
        }
        guard let added else { return false }
        state.select(added)
        update()
        return true
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { .copy }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        insert(from: sender.draggingPasteboard, at: convert(sender.draggingLocation, from: nil))
    }

    // MARK: Typing on the page

    private func editSelection() {
        guard let object = selected else { return }
        switch object.content {
        case .text, .headline: state.editing = .box(object.id)
        case .calendar: state.editing = state.day.map { .day(object.id, $0) }
        case .picture, .border, .line, .shape: return
        }
        update()
    }

    private func openTextView(_ target: TextTarget) {
        guard let text = package.text(of: target) else { return }
        let view = NSTextView(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        view.isRichText = false
        view.allowsUndo = false // The document's undo covers typing too; see saveText.
        view.textContainer?.lineFragmentPadding = 0
        view.isHorizontallyResizable = false
        view.delegate = self
        view.string = text
        savedText = text
        textView = view
        textTarget = target
        addSubview(view)
        placeTextView()
        window?.makeFirstResponder(view)
        view.selectAll(nil)
        // Typing reaches the project at a pause, and before anything else that is clicked or any command key such as Save.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
            if event.type == .leftMouseDown || event.modifierFlags.contains(.command) {
                MainActor.assumeIsolated { self?.saveText() }
            }
            return event
        }
    }

    /// Puts the text view where the page shows the text, in the same style.
    private func placeTextView() {
        guard let view = textView, let target = textTarget, let object = package[target.object],
              let text = package.text(of: target), let style = package.style(of: target) else { return }
        if text != savedText {
            // Changed from outside, by undo.
            view.string = text
            savedText = text
        }
        let attributes = TextLayout.attributes(style)
        view.typingAttributes = attributes
        // The project's looks count, unless there is typing it doesn't have yet.
        if view.string == text { typed = package.styled(target) }
        applyStyles()
        view.insertionPointColor = attributes[.foregroundColor] as? NSColor ?? .black
        view.frameCenterRotation = 0
        switch object.content {
        case .text(let box):
            let area = PageRenderer.textArea(of: object.frame)
            let height = self.height(of: view.string, box, width: area.width)
            view.drawsBackground = false
            view.isVerticallyResizable = false
            view.frame = area
            view.textContainerInset = NSSize(width: 0, height: TextLayout.top(of: height, in: area, box.vertical) - area.minY)
        case .calendar(let calendar):
            guard case .day(_, let key) = target,
                  let day = CalendarLayout(calendar, in: object.frame).days.first(where: { $0.cell.key == key }) else { return }
            view.drawsBackground = true
            view.backgroundColor = NSColor(cgColor: (calendar[day: key].fill ?? .white).cgColor) ?? .white
            view.isVerticallyResizable = true
            view.minSize = day.note.size
            view.maxSize = NSSize(width: day.note.width, height: page.height)
            view.frame = day.note
            view.sizeToFit()
        case .headline(var headline):
            // Typed straight and plain on paler paper; its shape is back when typing ends.
            headline.text = view.string
            let height = TextLayout.size(headline.typing(in: object.frame.size), width: object.frame.width).height
            view.drawsBackground = true
            view.backgroundColor = NSColor(white: 1, alpha: 0.9)
            view.isVerticallyResizable = false
            view.frame = object.frame
            view.textContainerInset = NSSize(width: 0, height: max(0, (object.frame.height - height) / 2))
        case .picture, .border, .line, .shape: return
        }
        if object.rotation != 0 { view.frameCenterRotation = object.rotation }
    }

    /// Gives what is typed the look it will have on the page, which can differ from part to part.
    private func applyStyles() {
        guard let view = textView, let storage = view.textStorage, !view.hasMarkedText(), var styled = typed?.edited(to: view.string)
        else { return }
        if let target = textTarget, let object = package[target.object], case .headline(var headline) = object.content {
            // As large as fits with every letter typed.
            headline.text = view.string
            styled = headline.typing(in: object.frame.size)
            view.typingAttributes = TextLayout.attributes(styled.style)
        }
        typed = styled
        TextLayout.attributed(styled).enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { attributes, range, _ in
            storage.setAttributes(attributes, range: range)
        }
    }

    private func height(of text: String, _ box: TextBox, width: CGFloat) -> CGFloat {
        var box = box
        box.text = text.isEmpty ? " " : text
        return TextLayout.size(box.styled, width: width).height
    }

    func textDidChange(_ notification: Notification) {
        applyStyles()
        placeWhileTyping()
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(saveText), object: nil)
        perform(#selector(saveText), with: nil, afterDelay: 0.6)
    }

    /// Text in the middle or at the bottom of its box moves as lines are added.
    private func placeWhileTyping() {
        guard let view = textView, let target = textTarget, let object = package[target.object] else { return }
        if case .headline = object.content, !view.hasMarkedText() { return placeTextView() }
        guard case .text(let box) = object.content else { return }
        let area = PageRenderer.textArea(of: object.frame)
        let height = height(of: view.string, box, width: area.width)
        view.textContainerInset = NSSize(width: 0, height: TextLayout.top(of: height, in: area, box.vertical) - area.minY)
    }

    /// Gives the project what has been typed so far.
    @objc func saveText() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(saveText), object: nil)
        guard let view = textView, let target = textTarget, !view.hasMarkedText(), view.string != savedText else { return }
        applyStyles()
        guard let typed else { return }
        savedText = typed.text
        change("type") { package in
            package.write(typed, in: target)
            if case .box(let id) = target { package.growToFit(id) }
        }
    }

    func stopEditing() {
        guard let target = textTarget else { return }
        textView?.unmarkText()
        saveText()
        state.editing = nil
        update()
        // An empty box with no color would stay behind unseen.
        if case .box(let id) = target, case .headline(let headline) = package[id]?.content, headline.text.allSatisfy(\.isWhitespace) {
            state.select(nil)
            change("remove empty headline") { $0[id] = nil }
        }
        if case .box(let id) = target, case .text(let box) = package[id]?.content, box.text.isEmpty, box.fill == nil, box.border == nil {
            state.select(nil)
            change("remove empty box") { $0[id] = nil }
        }
    }

    private func closeTextView() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        let hadFocus = window?.firstResponder === textView && textView != nil
        textView?.removeFromSuperview()
        (monitor, textView, textTarget) = (nil, nil, nil)
        if hadFocus { window?.makeFirstResponder(self) }
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(cancelOperation(_:)): stopEditing()
        case #selector(insertTab(_:)): editNextDay(1)
        case #selector(insertBacktab(_:)): editNextDay(-1)
        default: return false
        }
        return true
    }

    private func editNextDay(_ step: Int) {
        guard case .day(let id, let key) = textTarget, case .calendar(let calendar) = package[id]?.content else { return stopEditing() }
        let next = calendar.day(after: key, by: step)
        stopEditing()
        guard let next else { return }
        state.select(id, day: next)
        editSelection()
    }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .layoutArea }
    override func accessibilityLabel() -> String? { package.project.kind == .card ? panel.rawValue.capitalized : "Page" }

    override func accessibilityChildren() -> [Any]? {
        func element(_ role: NSAccessibility.Role, _ frame: CGRect, _ label: String, in parent: Any) -> NSAccessibilityElement? {
            let onScreen = window?.convertToScreen(convert(frame, to: nil)) ?? .zero
            return NSAccessibilityElement.element(withRole: role, frame: onScreen, label: label, parent: parent) as? NSAccessibilityElement
        }
        let objects = package.objects(on: panel).compactMap { object -> NSAccessibilityElement? in
            switch object.content {
            case .text(let box): return element(.staticText, object.frame, box.text, in: self)
            case .headline(let headline): return element(.staticText, object.frame, headline.text, in: self)
            case .picture: return element(.image, object.frame, "Picture", in: self)
            case .border: return element(.image, object.frame, "Border", in: self)
            case .line: return element(.image, object.frame, "Line", in: self)
            case .shape(let shape): return element(.image, object.frame, shape.form.label, in: self)
            case .calendar(let calendar):
                let month = element(.group, object.frame, calendar.title(), in: self)
                month?.setAccessibilityChildren(CalendarLayout(calendar, in: object.frame).days.filter(\.isWritable).compactMap {
                    element(.staticText, $0.frame, "\($0.cell.day) \(calendar[day: $0.cell.key].text)", in: month as Any)
                })
                return month
            }
        }
        return objects + (textView.map { [$0] } ?? [])
    }
}
