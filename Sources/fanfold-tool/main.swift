import AppKit
import FanfoldKit
import UniformTypeIdentifiers

let usage = """
    usage: fanfold-tool info FILE.fanfold
           fanfold-tool render FILE.fanfold OUT.pdf|OUT.png
           fanfold-tool import OLD.psf OUT.fanfold
           fanfold-tool new-calendar YEAR MONTH OUT.fanfold

    """

func open(_ path: String) throws -> ProjectPackage {
    try ProjectPackage(fileWrapper: FileWrapper(url: URL(filePath: path)))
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
