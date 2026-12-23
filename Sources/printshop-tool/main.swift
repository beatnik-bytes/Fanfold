import Foundation
import PrintshopKit

let arguments = CommandLine.arguments.dropFirst()
guard arguments.count == 2, arguments.first == "info", let path = arguments.last else {
    FileHandle.standardError.write(Data("usage: printshop-tool info FILE.printshop\n".utf8))
    exit(2)
}
do {
    let package = try ProjectPackage(fileWrapper: FileWrapper(url: URL(filePath: path)))
    let project = package.project
    print("\(project.kind), \(project.paper), \(project.orientation), \(package.media.count) media")
} catch {
    FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
    exit(1)
}
