import AppKit

/// Pictures decoded once. They are known by name, which comes from their contents.
enum PictureCache {
    private static nonisolated(unsafe) let images: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 60
        return cache
    }()

    static func image(_ name: String, _ data: Data) -> NSImage? {
        let key = "\(name) \(data.count)" as NSString
        if let image = images.object(forKey: key) { return image }
        guard let image = decode(data) else { return nil }
        images.setObject(image, forKey: key)
        return image
    }

    static func size(of data: Data) -> CGSize? { decode(data)?.size }

    private final class Drawing { let page: CGPDFPage; init(_ page: CGPDFPage) { self.page = page } }
    private static nonisolated(unsafe) let drawings = NSCache<NSString, Drawing>()

    /// The first page of a PDF file.
    static func drawing(_ name: String, _ data: Data) -> CGPDFPage? {
        let key = "\(name) \(data.count)" as NSString
        if let drawing = drawings.object(forKey: key) { return drawing.page }
        guard let page = CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init)?.page(at: 1) else { return nil }
        drawings.setObject(Drawing(page), forKey: key)
        return page
    }

    private static func decode(_ data: Data) -> NSImage? {
        guard let image = NSImage(data: data), image.isValid, image.size.width > 0, image.size.height > 0 else { return nil }
        return image
    }
}

/// Draws a page. This is the only drawing code: the screen, PDF files and the printer all use it.
public struct PageRenderer {
    public let package: ProjectPackage
    public let locale: Locale
    /// How large a pixel of the screen is, in points. Zero on paper.
    public var pixel = 0.0
    static let textInset = 4.0
    static let smallestNote = 0.5

    public init(_ package: ProjectPackage, locale: Locale = .current) {
        self.package = package
        self.locale = locale
    }

    /// Draws into a context measured in points from the panel's top left corner, y downward. `hidden` is text left out because it
    /// is being typed on top of the page.
    public func draw(_ panel: Panel = .front, in context: CGContext, hidden: TextTarget? = nil) {
        if let retro = package.project.retro { drawDots(of: retro, panel, in: context, hidden: hidden) } else { drawPlain(panel, in: context, hidden: hidden) }
    }

    /// Draws the page small, a pixel for each dot, turns the pixels into ink and paper, and puts them on the page as squares.
    private func drawDots(of retro: Retro, _ panel: Panel, in context: CGContext, hidden: TextTarget?) {
        let dot = retro.dots.size, page = CGRect(origin: .zero, size: package.project.size(of: panel))
        // Only what is asked for, in whole dots: a banner is long.
        let asked = context.boundingBoxOfClipPath.intersection(page)
        guard !asked.isEmpty else { return }
        let (left, top) = (Int(floor(asked.minX / dot)), Int(floor(asked.minY / dot)))
        let (width, height) = (Int(ceil(asked.maxX / dot)) - left, Int(ceil(asked.maxY / dot)) - top)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let small = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return Trace.render.log("no room for \(width) by \(height) dots") }
        small.setAllowsAntialiasing(false)
        small.setFillColor(.white)
        small.fill(CGRect(x: 0, y: 0, width: width, height: height))
        small.translateBy(x: -Double(left), y: Double(height + top))
        small.scaleBy(x: 1 / dot, y: -1 / dot)
        var plain = PageRenderer(retro.inked(package), locale: locale)
        plain.pixel = dot
        plain.drawPlain(panel, in: small, hidden: hidden)
        if let data = small.data {
            let bytes = UnsafeMutableBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: small.bytesPerRow * height)
            retro.print(bytes, width: width, bytesPerRow: small.bytesPerRow, column: left, row: top)
        }
        guard let image = small.makeImage() else { return }
        Trace.render.log("\(width) by \(height) dots of \(dot) points, \(retro.ribbon) ribbon")
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: page)
        // Dots of two and a half pixels of the screen would be of different sizes; blended they are the shade they make.
        let pixels = pixel > 0 ? dot / pixel : 100
        context.interpolationQuality = pixels > 2.5 || (pixels > 0.5 && abs(pixels - pixels.rounded()) < 0.001) ? .none : .high
        context.setShouldAntialias(false)
        context.translateBy(x: Double(left) * dot, y: Double(top + height) * dot)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: Double(width) * dot, height: Double(height) * dot))
    }

    private func drawPlain(_ panel: Panel, in context: CGContext, hidden: TextTarget?) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        context.setFillColor(.white)
        let page = CGRect(origin: .zero, size: package.project.size(of: panel))
        context.fill(page)
        if let background = package.project.backgrounds[panel] { draw(background, in: CGPath(rect: page, transform: nil), page, context) }
        for object in package.objects(on: panel) { draw(object, in: context, hidden: hidden) }
    }

    /// Draws what is printed on a sheet's side, measured from the sheet's top left corner, y downward.
    public func drawSheet(_ number: Int, in context: CGContext) {
        for placement in package.project.sheets[number] {
            context.saveGState()
            context.clip(to: placement.clip ?? placement.frame)
            context.translateBy(x: placement.frame.minX, y: placement.frame.minY)
            if placement.isTurned {
                context.translateBy(x: placement.frame.width, y: placement.frame.height)
                context.rotate(by: .pi)
            }
            draw(placement.panel, in: context)
            context.restoreGState()
        }
        drawJoins(number, in: context)
    }

    /// On a banner's sheets, marks at the edges where the next sheet's cut edge goes, and where to cut this one.
    private func drawJoins(_ sheet: Int, in context: CGContext) {
        let project = package.project, isAcross = project.orientation == .wide
        guard let placement = project.sheets[sheet].first, let room = placement.clip else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        context.saveGState()
        defer { context.restoreGState() }
        // White under gray, to be seen on any color.
        for (color, width) in [(CGColor(gray: 1, alpha: 1), 2.0), (CGColor(gray: 0.4, alpha: 1), 0.5)] {
            context.setStrokeColor(color)
            context.setLineWidth(width)
            for seam in project.seams {
                let place = seam + (isAcross ? placement.frame.minX : placement.frame.minY)
                guard place > (isAcross ? room.minX : room.minY), place < (isAcross ? room.maxX : room.maxY) else { continue }
                context.strokeLineSegments(between: isAcross
                    ? [CGPoint(x: place, y: room.minY), CGPoint(x: place, y: room.minY + 9), CGPoint(x: place, y: room.maxY - 9), CGPoint(x: place, y: room.maxY)]
                    : [CGPoint(x: room.minX, y: place), CGPoint(x: room.minX + 9, y: place), CGPoint(x: room.maxX - 9, y: place), CGPoint(x: room.maxX, y: place)])
            }
        }
        guard sheet > 0 else { return }
        // In the strip that is cut off.
        let strip = Project.overlap / 2, words = "Sheet \(sheet + 1): cut at the marks and tape over sheet \(sheet)"
        let text = TextLayout.attributed(StyledText(words, TextStyle(size: 7, color: RGBA(red: 100, green: 100, blue: 100))))
        let size = text.size()
        context.translateBy(x: isAcross ? room.minX + strip / 2 : room.midX, y: isAcross ? room.midY : room.minY + strip / 2)
        if isAcross { context.rotate(by: -.pi / 2) }
        let area = CGRect(center: .zero, size: size)
        context.setFillColor(.white)
        context.fill(area.insetBy(dx: -4, dy: -1))
        text.draw(at: area.origin)
    }

    private func draw(_ object: PageObject, in context: CGContext, hidden: TextTarget?) {
        context.saveGState()
        defer { context.restoreGState() }
        let center = object.frame.center
        context.translateBy(x: center.x, y: center.y)
        context.rotate(by: object.rotation * .pi / 180)
        context.translateBy(x: -center.x, y: -center.y)
        context.setAlpha(object.opacity)
        // As one layer, so its overlapping parts don't show through each other.
        if object.opacity < 1 { context.beginTransparencyLayer(auxiliaryInfo: nil) }
        switch object.content {
        case .text(let box): draw(box, in: object.frame, context, hidden: hidden == .box(object.id))
        case .headline(let headline): if hidden != .box(object.id) { headline.draw(in: object.frame, context) }
        case .picture(let picture): draw(picture, in: object.frame, context)
        case .calendar(let calendar):
            var hiddenDay: String?
            if case .day(object.id, let key) = hidden { hiddenDay = key }
            draw(calendar, in: object.frame, context, hiddenDay: hiddenDay)
        case .border(let border): draw(border.cells(in: object.frame), context)
        case .line(let line): draw(line.cells(in: object.frame), context)
        case .shape(let shape): draw(shape, in: object.frame, context)
        }
        if object.opacity < 1 { context.endTransparencyLayer() }
    }

    private func draw(_ fill: Fill, in path: CGPath, _ frame: CGRect, _ context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.addPath(path)
        if case .color(let color) = fill {
            context.setFillColor(color.cgColor)
            return context.fillPath()
        }
        // A photo cut out along an outline can have holes in it.
        if case .picture = fill { context.clip(using: .evenOdd) } else { context.clip() }
        switch fill {
        case .color: break
        case .blend(let blend): blend.draw(in: frame, context)
        case .picture(let picture):
            let size = package.media[picture.media].flatMap { PictureCache.image(picture.media, $0) }?.size ?? frame.size
            let scale = max(frame.width / size.width, frame.height / size.height)
            draw(picture, in: CGRect(center: frame.center, size: CGSize(width: size.width * scale, height: size.height * scale)), context)
        }
    }

    private func draw(_ shape: DrawnShape, in frame: CGRect, _ context: CGContext) {
        let path = shape.path(in: frame)
        if let fill = shape.fill, shape.form != .line { draw(fill, in: path, frame, context) }
        if let outline = shape.outline {
            context.addPath(path)
            context.setStrokeColor(outline.cgColor)
            context.setLineWidth(shape.outlineWidth)
            context.strokePath()
        }
    }

    private func draw(_ box: TextBox, in frame: CGRect, _ context: CGContext, hidden: Bool) {
        if let fill = box.fill {
            context.setFillColor(fill.cgColor)
            context.fill(frame)
        }
        if let border = box.border {
            context.setStrokeColor(border.cgColor)
            context.setLineWidth(box.borderWidth)
            context.stroke(frame)
        }
        guard !hidden else { return }
        let inside = Self.textArea(of: frame)
        var place = inside
        place.origin.y = TextLayout.top(of: TextLayout.size(box.styled, width: inside.width).height, in: inside, box.vertical)
        place.size.height = inside.maxY - place.minY
        draw(box.styled, in: place, clip: frame, context)
    }

    public static func textArea(of frame: CGRect) -> CGRect {
        frame.insetBy(dx: min(textInset, frame.width / 4), dy: min(textInset, frame.height / 4))
    }

    private func draw(_ picture: Picture, in frame: CGRect, _ context: CGContext) {
        guard let data = package.media[picture.media], let image = PictureCache.image(picture.media, data) else {
            // Visible rather than silently missing.
            Trace.render.log("no picture \(picture.media)")
            context.setStrokeColor(RGBA.red.cgColor)
            context.stroke(frame)
            context.strokeLineSegments(between: [CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.maxY),
                                                 CGPoint(x: frame.maxX, y: frame.minY), CGPoint(x: frame.minX, y: frame.maxY)])
            return
        }
        image.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                   hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }

    private func draw(_ cells: [TrimCell], _ context: CGContext) {
        for cell in cells {
            context.saveGState()
            context.translateBy(x: cell.frame.midX, y: cell.frame.midY)
            context.scaleBy(x: cell.isFlippedAcross ? -1 : 1, y: cell.isFlippedDown ? -1 : 1)
            // They overlap a hair, as in the old app, or light shows between them: a whole pixel on the screen, where edges are blended.
            let overlap = min(max(pixel * 1.1, 0.24), min(cell.frame.width, cell.frame.height) / 4)
            let size = CGSize(width: cell.frame.width + overlap, height: cell.frame.height + overlap)
            let place = CGRect(center: .zero, size: size)
            if let data = package.media[cell.piece.media], let page = PictureCache.drawing(cell.piece.media, data) {
                // Not as an image: those are moved to whole pixels, which leaves gaps.
                let box = page.getBoxRect(.mediaBox)
                context.clip(to: place)
                context.translateBy(x: place.minX, y: place.maxY)
                context.scaleBy(x: place.width / box.width, y: -place.height / box.height)
                context.translateBy(x: -box.minX, y: -box.minY)
                context.drawPDFPage(page)
            } else {
                draw(Picture(media: cell.piece.media), in: place, context)
            }
            context.restoreGState()
        }
    }

    private func draw(_ calendar: CalendarGrid, in frame: CGRect, _ context: CGContext, hiddenDay: String?) {
        let layout = CalendarLayout(calendar, in: frame)
        if calendar.showsTitle { drawLine(calendar.title(locale: locale), calendar.titleStyle, in: layout.title, context) }
        drawWeekdays(of: calendar, in: layout.weekdays, context)
        for month in layout.months { draw(month, context) }
        // Beside the text, a week's dates and a day's hours are in the middle.
        let isBeside = layout.columns.count == 3
        for day in layout.days {
            let contents = calendar[day: day.cell.key]
            if day.isWritable, let fill = contents.fill {
                context.setFillColor(fill.cgColor)
                context.fill(day.frame)
            }
            if day.cell.isInMonth || calendar.showsNeighborDays {
                var style = calendar.numberStyle
                if day.cell.isSunday { style.color = calendar.sundayColor }
                if !day.cell.isInMonth { style.color.alpha = 90 }
                if isBeside {
                    style.alignment = .center
                    drawLine(calendar.label(of: day.cell, locale: locale), style, in: day.number, context)
                } else {
                    draw(StyledText(String(day.cell.day), style), in: day.number, clip: day.frame, context)
                }
            }
            guard day.isWritable, day.cell.key != hiddenDay, !contents.text.isEmpty else { continue }
            let note = calendar.styled(day: day.cell.key)
            let fit = TextLayout.fit(note, in: day.note.size, smallest: Self.smallestNote)
            draw(note, scale: fit.scale, in: day.note, clip: day.frame, context)
        }
        context.setStrokeColor(calendar.lineColor.cgColor)
        context.setLineWidth(calendar.lineWidth)
        let grid = layout.grid
        if calendar.framesWeekdays, let first = layout.weekdays.first {
            context.stroke(CGRect(x: grid.minX, y: first.minY, width: grid.width, height: first.height))
        }
        for y in layout.rows {
            context.strokeLineSegments(between: [CGPoint(x: grid.minX - calendar.lineWidth / 2, y: y),
                                                 CGPoint(x: grid.maxX + calendar.lineWidth / 2, y: y)])
        }
        for x in layout.columns {
            context.strokeLineSegments(between: [CGPoint(x: x, y: grid.minY), CGPoint(x: x, y: grid.maxY)])
        }
    }

    private func drawWeekdays(of calendar: CalendarGrid, in areas: [CGRect], _ context: CGContext) {
        let names = calendar.weekdayNames(locale: locale)
        for (column, area) in areas.enumerated() {
            var style = calendar.weekdayStyle
            if (calendar.firstWeekday - 1 + column) % 7 == 0 { style.color = calendar.sundayNameColor ?? calendar.sundayColor }
            drawLine(names[column], style, in: area, context)
        }
    }

    /// A month of a year: its name, a line below the weekdays, and its dates.
    private func draw(_ month: CalendarLayout.Month, _ context: CGContext) {
        let calendar = month.calendar
        drawLine(calendar.monthName(locale: locale), calendar.monthStyle, in: month.name, context)
        drawWeekdays(of: calendar, in: month.weekdays, context)
        for day in month.days {
            var style = calendar.numberStyle
            style.alignment = .center
            if day.cell.isSunday { style.color = calendar.sundayColor }
            drawLine(String(day.cell.day), style, in: day.frame, context)
        }
        context.setStrokeColor(calendar.lineColor.cgColor)
        context.setLineWidth(calendar.lineWidth)
        if let first = month.weekdays.first {
            context.strokeLineSegments(between: [CGPoint(x: month.name.minX, y: first.maxY), CGPoint(x: month.name.maxX, y: first.maxY)])
        }
    }

    /// One line in the middle of an area's height, made smaller if it is too wide.
    private func drawLine(_ text: String, _ style: TextStyle, in area: CGRect, _ context: CGContext) {
        let natural = TextLayout.size(text, style, width: .greatestFiniteMagnitude)
        guard natural.width > 0, natural.height > 0 else { return }
        let scale = min(1, area.width / ceil(natural.width + 1), area.height / natural.height)
        let height = natural.height * scale
        draw(StyledText(text, style), scale: scale, in: CGRect(x: area.minX, y: area.midY - height / 2, width: area.width, height: height + 2),
             clip: area.insetBy(dx: -2, dy: -2), context)
    }

    private func draw(_ text: StyledText, scale: Double = 1, in area: CGRect, clip: CGRect, _ context: CGContext) {
        guard !text.text.isEmpty else { return }
        context.saveGState()
        context.clip(to: clip)
        // Taller than the area, so a last line that is partly outside is cut off rather than left out.
        TextLayout.attributed(text, scale: scale)
            .draw(with: CGRect(x: area.minX, y: area.minY, width: area.width, height: max(area.height, 1) + 2000),
                  options: TextLayout.options, context: nil)
        context.restoreGState()
    }

    /// Text that doesn't fit where it is and so will be cut off on paper, with the place to point it out.
    public func overflows(on panel: Panel = .front) -> [(target: TextTarget, frame: CGRect)] {
        package.objects(on: panel).flatMap { object -> [(target: TextTarget, frame: CGRect)] in
            switch object.content {
            case .text(let box):
                let inside = Self.textArea(of: object.frame)
                let height = TextLayout.size(box.styled, width: inside.width).height
                return height > object.frame.height ? [(.box(object.id), object.frame)] : []
            case .headline, .picture, .border, .line, .shape: return []
            case .calendar(let calendar):
                return CalendarLayout(calendar, in: object.frame).days.compactMap { day in
                    let contents = calendar[day: day.cell.key]
                    guard day.isWritable, !contents.text.isEmpty else { return nil }
                    let fit = TextLayout.fit(calendar.styled(day: day.cell.key), in: day.note.size, smallest: Self.smallestNote)
                    return fit.fits ? nil : (.day(object.id, day.cell.key), day.frame)
                }
            }
        }
    }

    /// The objects in a part of the front, on nothing.
    func pdf(of area: CGRect) -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: area.size)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
        context.beginPDFPage(nil)
        drawObjects(in: area, scale: 1, context)
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    func image(of area: CGRect, scale: Double) -> CGImage? {
        guard let context = Self.bitmap(area.size, scale) else { return nil }
        var screen = self
        screen.pixel = 1 / scale
        screen.drawObjects(in: area, scale: scale, context)
        return context.makeImage()
    }

    private func drawObjects(in area: CGRect, scale: Double, _ context: CGContext) {
        context.translateBy(x: -area.minX * scale, y: area.maxY * scale)
        context.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        for object in package.objects(on: .front) { draw(object, in: context, hidden: nil) }
    }

    private static func bitmap(_ size: CGSize, _ scale: Double) -> CGContext? {
        CGColorSpace(name: CGColorSpace.sRGB).flatMap {
            CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: $0,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
    }

    /// The sheets as they are printed.
    public func pdf() -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: package.project.sheetSize)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil)
        else { return Data() }
        for sheet in package.project.sheets.indices {
            context.beginPDFPage(nil)
            context.translateBy(x: 0, y: box.height)
            context.scaleBy(x: 1, y: -1)
            drawSheet(sheet, in: context)
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    /// `scale` is pixels per point.
    public func image(_ panel: Panel = .front, scale: Double) -> CGImage? {
        var screen = self
        screen.pixel = 1 / scale
        return image(package.project.size(of: panel), scale) { screen.draw(panel, in: $0) }
    }

    public func sheetImage(_ sheet: Int, scale: Double) -> CGImage? {
        var screen = self
        screen.pixel = 1 / scale
        return image(package.project.sheetSize, scale) { screen.drawSheet(sheet, in: $0) }
    }

    private func image(_ size: CGSize, _ scale: Double, _ draw: (CGContext) -> Void) -> CGImage? {
        guard let context = Self.bitmap(size, scale) else { return nil }
        context.translateBy(x: 0, y: size.height * scale)
        context.scaleBy(x: scale, y: -scale)
        draw(context)
        return context.makeImage()
    }
}
