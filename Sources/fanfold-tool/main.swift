import AppKit
import FanfoldKit
import UniformTypeIdentifiers

let usage = """
    usage: fanfold-tool info FILE.fanfold
           fanfold-tool render FILE.fanfold OUT.pdf|OUT.png
           fanfold-tool import OLD.psf OUT.fanfold
           fanfold-tool art COLLECTION.grc OUT.pdf [EVERY]     (a sheet of its drawings, or of every so many)
           fanfold-tool new-calendar YEAR MONTH OUT.fanfold

    """

func open(_ path: String) throws -> ProjectPackage {
    try ProjectPackage(fileWrapper: FileWrapper(url: URL(filePath: path)))
}

func artSheet(_ items: [PrintShopCollection.Item], columns: Int = 12, cell: Double = 100) -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: Double(columns) * cell, height: Double((items.count + columns - 1) / columns) * cell)
    guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
    context.beginPDFPage(nil)
    context.setFillColor(.white)
    context.fill(box)
    for (index, item) in items.enumerated() {
        guard let art = try? item.art() else { continue }
        let scale = (cell - 10) / max(art.size.width, art.size.height)
        context.saveGState()
        context.translateBy(x: Double(index % columns) * cell + 5, y: box.height - Double(index / columns + 1) * cell + 5)
        context.scaleBy(x: scale, y: scale)
        art.draw(in: context, scale: scale)
        context.restoreGState()
    }
    context.endPDFPage()
    context.closePDF()
    return data as Data
}

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    switch (arguments.first, arguments.count) {
    case ("info", 2):
        let package = try open(arguments[1])
        let project = package.project
        print("\(project.kind), \(project.paper), \(project.orientation), \(project.objects.count) objects, \(package.media.count) media")
    case ("render", 3):
        let renderer = PageRenderer(try open(arguments[1]))
        let out = URL(filePath: arguments[2])
        if out.pathExtension == "png", let image = renderer.image(scale: 2) {
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: out)
        } else {
            try renderer.pdf().write(to: out)
        }
    case ("import", 3):
        let old = try PrintShopImport(Data(contentsOf: URL(filePath: arguments[1])))
        try old.package.fileWrapper().write(to: URL(filePath: arguments[2]), originalContentsURL: nil)
        for note in old.notes { print("- \(note)") }
    case ("art", 3), ("art", 4):
        let items = try PrintShopCollection(Data(contentsOf: URL(filePath: arguments[1]))).items
        let every = arguments.count == 4 ? max(Int(arguments[3]) ?? 1, 1) : 1
        let failures = every == 1 ? items.filter { (try? $0.art()) == nil }.map(\.number) : []
        print("\(items.count) items\(every == 1 ? ", \(failures.count) can't be read \(failures.prefix(10))" : "")")
        try artSheet(items.enumerated().filter { $0.offset % every == 0 }.map(\.element)).write(to: URL(filePath: arguments[2]))
    case ("new-calendar", 4):
        guard let year = Int(arguments[1]), (1...9999).contains(year), let month = Int(arguments[2]), (1...12).contains(month)
        else { fallthrough }
        try ProjectPackage(project: .calendar(year: year, month: month)).fileWrapper()
            .write(to: URL(filePath: arguments[3]), originalContentsURL: nil)
    default:
        FileHandle.standardError.write(Data(usage.utf8))
        exit(2)
    }
} catch {
    FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
    exit(1)
}
