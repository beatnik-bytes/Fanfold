import AppKit
import FanfoldKit

private struct Checked {
    var name: String
    var difference: Double
    var notes: [String]
    var pair: CGImage?
}

/// Imports every ready-made project in a folder's collections and compares it with the picture the old app made of it. `word` is one that
/// the project's name or a note about it has, or `=shape`, `=border`, `=line`,
/// `=blend` or `=background` for projects that have one and no missing photo, or `name:A|B` for those with A or B in their name (much faster), or `ours` for
/// the kinds of project that Fanfold makes.
func checkDesigns(in folder: URL, to output: URL, named word: String?) throws {
    let files = (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
        .filter { $0.pathExtension.lowercased() == "rmc" }.sorted { $0.path < $1.path }
    var projects: [(name: String, data: Data)] = []
    for file in files {
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        for design in try PrintShopDesigns(data).designs where word != "ours" || DesignLibrary.Kind(number: design.numbers[2]) != nil {
            projects.append(("\(file.deletingPathExtension().lastPathComponent)/\(design.name)", data[(data.startIndex + design.start)..<(data.startIndex + design.start + design.length)]))
        }
    }
    // Several names, without importing the rest.
    var word = word == "ours" ? nil : word
    if let names = word, names.hasPrefix("name:") {
        let parts = names.dropFirst(5).split(separator: "|")
        projects.removeAll { project in !parts.contains { project.name.localizedCaseInsensitiveContains($0) } }
        word = nil
    }
    nonisolated(unsafe) var results: [Checked] = [], failures: [String: [String]] = [:]
    let lock = NSLock(), all = projects, photos = PhotoFolder(in: ArtLibrary.folder)
    DispatchQueue.concurrentPerform(iterations: all.count) { [word] index in
        autoreleasepool {
            let (name, data) = all[index]
            do {
                let result = try PrintShopImport(Data(data), photos: photos)
                if word?.first == "=", result.notes.contains(where: { $0.contains("photo that") }) { return }
                if let word, !(name + result.notes.joined()).localizedCaseInsensitiveContains(word), !result.package.has(word) { return }
                guard let preview = PrintShopDesigns.preview(Data(data)).flatMap({ NSBitmapImageRep(data: $0)?.cgImage }) else {
                    return lock.withLock { failures["no picture", default: []].append(name) }
                }
                let panel = result.package.project.panels.first ?? .front, size = result.package.project.size(of: panel)
                let ours = PageRenderer(result.package).image(panel, scale: 600 / max(size.width, size.height))
                let difference = ours.map { compare($0, preview) } ?? 1
                lock.withLock { results.append(Checked(name: name, difference: difference, notes: result.notes, pair: ours.flatMap { beside(preview, $0) })) }
            } catch {
                lock.withLock { failures[error.localizedDescription, default: []].append(name) }
            }
        }
    }
    results.sort { ($0.difference, $0.name) > ($1.difference, $1.name) }
    print("\(all.count) projects, \(results.count) compared")
    for (what, names) in failures { print("\(names.count) \(what): \(names.sorted().prefix(5).joined(separator: ", "))") }
    let notes = Dictionary(grouping: results.flatMap(\.notes).flatMap { $0.hasPrefix("Left out") ? $0.split(separator: ", ").map(String.init) : [String($0.prefix(40))] }) { $0 }
    for (note, all) in notes.sorted(by: { $0.value.count > $1.value.count }).prefix(25) { print("\(all.count)\t\(note)") }
    for step in [0, 10, 25, 50, 75, 90] where !results.isEmpty { print("\(step)% are worse than \(results[results.count * step / 100].difference)") }
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    for (index, result) in results.prefix(60).enumerated() {
        let file = output.appending(path: String(format: "%02d ", index) + result.name.replacing("/", with: " ") + ".png")
        if let pair = result.pair { try NSBitmapImageRep(cgImage: pair).representation(using: .png, properties: [:])?.write(to: file) }
    }
}

private extension ProjectPackage {
    func has(_ word: String) -> Bool {
        if word == "=background" { return !project.backgrounds.isEmpty }
        return project.objects.contains { object in
            switch object.content {
            case .shape(let shape): if word == "=blend", case .blend = shape.fill { true } else { word == "=shape" }
            case .border: word == "=border"
            case .line: word == "=line"
            default: false
            }
        }
    }
}

/// How different two pictures are, from 0 to 1, when both are drawn small.
private func compare(_ a: CGImage, _ b: CGImage) -> Double {
    func small(_ image: CGImage) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: 64 * 64 * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            context?.interpolationQuality = .high
            context?.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        return pixels
    }
    return zip(small(a), small(b)).reduce(0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(64 * 64 * 3 * 255)
}

private func beside(_ a: CGImage, _ b: CGImage) -> CGImage? {
    let side = 420
    guard let context = CGContext(data: nil, width: side * 2 + 10, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    context.setFillColor(CGColor(gray: 0.5, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: context.width, height: side))
    context.interpolationQuality = .high
    for (index, image) in [a, b].enumerated() {
        let scale = Double(side) / Double(max(image.width, image.height)), size = CGSize(width: Double(image.width) * scale, height: Double(image.height) * scale)
        context.draw(image, in: CGRect(origin: CGPoint(x: Double(index * (side + 10)), y: 0), size: size))
    }
    return context.makeImage()
}
