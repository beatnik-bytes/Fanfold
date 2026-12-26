import AppKit
import FanfoldKit
import UniformTypeIdentifiers

let usage = """
    usage: fanfold-tool info FILE.fanfold
           fanfold-tool render FILE.fanfold OUT.pdf|OUT.png [front|inside|back]     (the sheets, or the first sheet, or a panel)
           fanfold-tool retro FILE.fanfold small|medium|large RIBBON OUT.fanfold     (black, red, blue, green, brown, purple or color)
           fanfold-tool import OLD.psf OUT.fanfold
           fanfold-tool art FOLDER [SEARCH OUT.png]     (counts the art in a folder; draws the first 100 found)
           fanfold-tool check-designs FOLDER OUT [WORD]     (imports the old app's ready-made projects; draws the ones least like their pictures)
           fanfold-tool copy-art OLD-APP ART-CD     (into Fanfold's own folder, for its art library)
           fanfold-tool new-calendar tall|wide YEAR [MONTH [DAY [hours]]] OUT.fanfold     (a year, a month, the week of a day, or its hours)
           fanfold-tool new-card quarter|half tall|wide GREETING OUT.fanfold
           fanfold-tool new-banner wide|tall WORDS OUT.fanfold

    """

func open(_ path: String) throws -> ProjectPackage {
    try ProjectPackage(fileWrapper: FileWrapper(url: URL(filePath: path)))
}

func artSheet(_ library: ArtLibrary, _ items: [ArtItem], columns: Int = 10, cell: Int = 140) -> CGImage? {
    let height = (items.count + columns - 1) / columns * cell
    guard let context = CGContext(data: nil, width: columns * cell, height: max(height, 1), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    context.setFillColor(.white)
    context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
    for (index, item) in items.enumerated() {
        guard let image = library.thumbnail(item, pixels: cell - 12) else { continue }
        context.draw(image, in: CGRect(x: index % columns * cell + 6, y: height - (index / columns + 1) * cell + 6, width: image.width, height: image.height))
    }
    return context.makeImage()
}

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    switch (arguments.first, arguments.count) {
    case ("info", 2):
        let package = try open(arguments[1])
        let project = package.project
        print("\(project.kind), \(project.paper), \(project.orientation), \(project.objects.count) objects, \(package.media.count) media")
    case ("render", 3), ("render", 4):
        let renderer = PageRenderer(try open(arguments[1]))
        let out = URL(filePath: arguments[2])
        let panel = arguments.count == 4 ? Panel(rawValue: arguments[3]) : nil
        if out.pathExtension == "png", let image = panel.map({ renderer.image($0, scale: 2) }) ?? renderer.sheetImage(0, scale: 2) {
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: out)
        } else {
            try renderer.pdf().write(to: out)
        }
    case ("retro", 5):
        guard let dots = Retro.Dots(rawValue: arguments[2]), let ribbon = Retro.Ribbon(rawValue: arguments[3]) else { fallthrough }
        var package = try open(arguments[1])
        package.project.retro = Retro(dots: dots, ribbon: ribbon)
        try package.fileWrapper().write(to: URL(filePath: arguments[4]), originalContentsURL: nil)
    case ("import", 3):
        let old = try PrintShopImport(Data(contentsOf: URL(filePath: arguments[1])), photos: PhotoFolder(in: ArtLibrary.folder))
        try old.package.fileWrapper().write(to: URL(filePath: arguments[2]), originalContentsURL: nil)
        for note in old.notes { print("- \(note)") }
    case ("art", 2):
        let library = try ArtLibrary(URL(filePath: arguments[1]))
        let failures = library.items.filter { item in autoreleasepool { library.thumbnail(item, pixels: 8) == nil } }
        let previews = library.items.filter(library.isPreview)
        print("\(library.items.filter(\.isPhoto).count) photos, \(previews.count) only as small previews \(previews.prefix(8).map(\.name))")
        print("\(library.items.count) items in \(library.categories.count) categories, \(failures.count) can't be read \(failures.prefix(10).map(\.id))")
    case ("art", 4):
        let library = try ArtLibrary(URL(filePath: arguments[1])), found = library.search(arguments[2])
        print("\(found.count) found:", found.prefix(12).map(\.name).joined(separator: ", "))
        if let sheet = artSheet(library, Array(found.prefix(100))) {
            try NSBitmapImageRep(cgImage: sheet).representation(using: .png, properties: [:])?.write(to: URL(filePath: arguments[3]))
        }
    case ("check-designs", 3), ("check-designs", 4):
        try checkDesigns(in: URL(filePath: arguments[1]), to: URL(filePath: arguments[2]), named: arguments.count == 4 ? arguments[3] : nil)
    case ("copy-art", 2...):
        try ArtLibrary.copy(from: arguments.dropFirst().map { URL(filePath: $0, directoryHint: .isDirectory) })
        print("copied to \(ArtLibrary.folder.path)")
    case ("new-calendar", 4...7):
        let hasHours = arguments.count == 7 && arguments[5] == "hours"
        let date = arguments[2..<(arguments.count - (hasHours ? 2 : 1))].map { Int($0) ?? 0 }, spans = [CalendarGrid.Span.year, .month, .week]
        guard let orientation = Project.Orientation(rawValue: arguments[1]), zip(date, [1...9999, 1...12, 1...31]).allSatisfy({ $1.contains($0) }), date.count <= 3
        else { fallthrough }
        let calendar = CalendarGrid(hasHours ? .day : spans[date.count - 1], year: date[0], month: date.count > 1 ? date[1] : 1, day: date.count > 2 ? date[2] : 1)
        try ProjectPackage(project: .calendar(calendar, orientation: orientation)).fileWrapper()
            .write(to: URL(filePath: arguments[arguments.count - 1]), originalContentsURL: nil)
    case ("new-card", 5):
        guard let fold = Fold(rawValue: arguments[1]), let orientation = Project.Orientation(rawValue: arguments[2]),
              let greeting = Greeting(rawValue: arguments[3]) else { fallthrough }
        try ProjectPackage(project: .card(fold, orientation: orientation, greeting: greeting)).fileWrapper()
            .write(to: URL(filePath: arguments[4]), originalContentsURL: nil)
    case ("new-banner", 4):
        guard let orientation = Project.Orientation(rawValue: arguments[1]) else { fallthrough }
        try ProjectPackage(project: .banner(arguments[2], orientation: orientation)).fileWrapper()
            .write(to: URL(filePath: arguments[3]), originalContentsURL: nil)
    default:
        FileHandle.standardError.write(Data(usage.utf8))
        exit(2)
    }
} catch {
    FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
    exit(1)
}
