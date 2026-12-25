import CoreGraphics
import Foundation
import Testing
@testable import FanfoldKit

private func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, turned rotation: Double = 0) -> PageObject {
    PageObject(frame: CGRect(x: x, y: y, width: width, height: height), rotation: rotation, content: .text(TextBox(text: "a")))
}

private func page(_ objects: PageObject...) -> (package: ProjectPackage, ids: [UUID]) {
    (ProjectPackage(project: Project(objects: objects)), objects.map(\.id))
}

@Test func objectsLineUpWithEachOther() {
    let start = page(box(100, 100, 50, 20), box(200, 150, 100, 60), box(400, 400, 20, 20))
    func aligned(_ lineup: Lineup) -> [CGPoint] {
        var package = start.package
        package.align(start.ids, lineup)
        return package.project.objects.map(\.frame.origin)
    }
    #expect(aligned(.left).map(\.x) == [100, 100, 100] && aligned(.left).map(\.y) == [100, 150, 400])
    #expect(aligned(.center).map(\.x) == [235, 210, 250])
    #expect(aligned(.right).map(\.x) == [370, 320, 400])
    #expect(aligned(.top).map(\.y) == [100, 100, 100])
    #expect(aligned(.middle).map(\.y) == [250, 230, 250])
    #expect(aligned(.bottom).map(\.y) == [400, 360, 400] && aligned(.bottom).map(\.x) == [100, 200, 400])
}

@Test func oneObjectLinesUpWithThePage() {
    // Turned a quarter, it is 20 wide and 100 tall.
    var (package, ids) = page(box(100, 100, 100, 20, turned: 90))
    package.align(ids, .left)
    #expect(abs(package.bounds(of: ids).minX - 36) < 0.001)
    package.align(ids, .bottom)
    #expect(abs(package.bounds(of: ids).maxY - (792 - 36)) < 0.001)
    package.align(ids, .center)
    #expect(abs(package.bounds(of: ids).midX - 306) < 0.001)

    // On a card's inside, with the half it is on.
    var card = ProjectPackage(project: Project(kind: .card, objects: [box(320, 50, 40, 40)]))
    card.project.objects[0].panel = .inside
    card.align(card.project.objects.map(\.id), .center)
    #expect(card.project.objects[0].frame.midX == 459)
}

@Test func spacesBecomeEqual() {
    var (package, ids) = page(box(300, 0, 100, 10), box(0, 40, 50, 10), box(60, 90, 30, 10))
    package.distribute(ids, across: true)
    // 400 less 180 of objects leaves 110 on both sides of the middle one.
    #expect(package.project.objects.map(\.frame.minX) == [300, 0, 160] && package.project.objects.map(\.frame.minY) == [0, 40, 90])
    let before = package
    package.distribute(Array(ids[..<2]), across: true)
    #expect(package == before)
    package.distribute(ids, across: false)
    #expect(package.project.objects.map(\.frame.minY) == [0, 45, 90])
}

@Test func groupsStayTogether() throws {
    var (package, ids) = page(box(100, 100, 50, 50), box(160, 100, 50, 50), box(300, 300, 50, 50), box(500, 500, 50, 50))
    package.group(Array(ids[..<2]))
    #expect(package.unit(of: ids[1]) == Array(ids[..<2]) && package.unit(of: ids[2]) == [ids[2]])
    package.align(Array(ids[..<3]), .right)
    #expect(package.project.objects.map(\.frame.minX) == [240, 300, 300, 500])

    // Copies are a group of their own, as far apart as the originals.
    let copies = package.paste(try #require(package.clipping(of: package.unit(of: ids[0]))))
    #expect(copies.count == 2 && package.unit(of: copies[0]) == copies && package.unit(of: ids[0]) == Array(ids[..<2]))
    #expect(try #require(package[copies[1]]).frame.minX - #require(package[copies[0]]).frame.minX == 60)

    // A group in a new group is no longer one of its own, and nor is any after ungrouping.
    package.group(Array(ids[..<3]))
    #expect(package.unit(of: ids[2]) == Array(ids[..<3]))
    package.ungroup([ids[0]])
    #expect(package.unit(of: ids[0]) == [ids[0]] && package.unit(of: copies[0]) == copies)
}

@Test func groupsKeepTheirLayoutOnOtherPaper() {
    var (package, ids) = page(box(100, 100, 50, 50), box(160, 120, 50, 50))
    package.group(ids)
    package.project.guides[.front] = Guides(vertical: [306], horizontal: [396])
    package.project.setSheet(orientation: .wide)
    let frames = package.project.objects.map(\.frame)
    #expect(abs(frames[1].minX - frames[0].minX - 60) < 0.001 && abs(frames[1].minY - frames[0].minY - 20) < 0.001)
    #expect(package.project.guides[.front] == Guides(vertical: [396], horizontal: [306]))
}

@Test func severalKeepTheirOrder() {
    let (package, ids) = page(box(0, 0, 9, 9), box(0, 0, 9, 9), box(0, 0, 9, 9), box(0, 0, 9, 9))
    func order(_ chosen: [Int], _ arrangement: Arrangement) -> [Int] {
        var package = package
        package.arrange(chosen.map { ids[$0] }, arrangement)
        return package.project.objects.compactMap { ids.firstIndex(of: $0.id) }
    }
    #expect(order([2, 0], .front) == [1, 3, 0, 2] && order([1, 3], .back) == [1, 3, 0, 2])
    #expect(order([0, 1], .forward) == [2, 0, 1, 3] && order([2, 3], .forward) == [0, 1, 2, 3])
    #expect(order([2, 3], .backward) == [0, 2, 3, 1] && order([0, 1], .backward) == [0, 1, 2, 3])
}

@Test func edgesStickWhileResizing() {
    let snapping = Snapping(page: CGSize(width: 612, height: 792), margin: 36, others: [], guides: Guides(vertical: [200], horizontal: [210]))
    let object = box(100, 100, 50, 50)
    let corner = snapping.resize(object, .bottomRight, to: CGPoint(x: 197, y: 208), keepingShape: false, within: 5)
    #expect(corner.object.frame == CGRect(x: 100, y: 100, width: 100, height: 110) && corner.lines.vertical == 200 && corner.lines.horizontal == 210)
    // A side goes one way only.
    let side = snapping.resize(object, .right, to: CGPoint(x: 197, y: 208), keepingShape: false, within: 5)
    #expect(side.object.frame == CGRect(x: 100, y: 100, width: 100, height: 50) && side.lines.horizontal == nil)
    let square = snapping.resize(object, .bottomRight, to: CGPoint(x: 197, y: 208), keepingShape: true, within: 5)
    #expect(abs(square.object.frame.width - 110) < 0.001 && abs(square.object.frame.height - 110) < 0.001 && square.lines.vertical == nil && square.lines.horizontal == 210)
    #expect(snapping.snap(CGRect(x: 197, y: 300, width: 30, height: 30), within: 5).frame.minX == 200)
}

@Test func guidesAndGroupsAreSaved() throws {
    var (package, ids) = page(box(0, 0, 20, 20), box(30, 0, 20, 20))
    package.group(ids)
    package.project.guides[.front] = Guides(vertical: [72])
    #expect(try ProjectPackage(fileWrapper: package.fileWrapper()) == package)
}
