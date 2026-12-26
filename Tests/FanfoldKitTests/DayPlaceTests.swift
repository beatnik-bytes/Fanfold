import CoreGraphics
import Foundation
import Testing
@testable import FanfoldKit

/// A calendar with something red on December 25, and edits that go through `followDays` as in the app.
private struct December {
    var package: ProjectPackage
    let calendar: UUID
    let picture: UUID

    init(size: CGSize = CGSize(width: 40, height: 30)) throws {
        package = ProjectPackage(project: .calendar(CalendarGrid(year: 2026, month: 12, day: 25)))
        calendar = try #require(package.project.objects.first).id
        let middle = try #require(package.middle(of: "2026-12-25", in: calendar))
        let object = PageObject(frame: CGRect(center: middle, size: size), content: .shape(.new(.star)))
        picture = object.id
        edit { $0.project.objects.append(object) }
    }

    mutating func edit(_ change: (inout ProjectPackage) -> Void) {
        let old = package
        change(&package)
        package.followDays(after: old)
    }

    mutating func change(_ change: (inout CalendarGrid) -> Void) {
        let calendar = calendar
        edit { package in
            guard case .calendar(var grid) = package[calendar]?.content else { return }
            change(&grid)
            package[calendar]?.content = .calendar(grid)
        }
    }

    var frame: CGRect { package[picture]?.frame ?? .null }
    var isShown: Bool { package.objects(on: .front).contains { $0.id == picture } }
    func room(_ day: String) throws -> CGRect {
        guard let object = package[calendar], case .calendar(let grid) = object.content else { throw CancellationError() }
        return try #require(CalendarLayout(grid, in: object.frame).days.first { $0.cell.key == day }).frame
    }
}

private func near(_ a: CGRect, _ b: CGRect) -> Bool {
    max(abs(a.minX - b.minX), abs(a.minY - b.minY), abs(a.width - b.width), abs(a.height - b.height)) < 0.01
}

@Test func picturesGoWithTheirDate() throws {
    var december = try December()
    let first = december.frame
    december.change { $0.span = .week }
    #expect(try december.isShown && december.room("2026-12-25").contains(december.frame))
    #expect(abs(december.frame.width / december.frame.height - 4.0 / 3) < 0.001)
    december.change { $0.span = .day }
    #expect(try december.isShown && december.room("2026-12-25").contains(december.frame))
    december.change { $0.move(by: 1) }
    #expect(!december.isShown)
    december.change { $0.span = .year }
    #expect(!december.isShown && december.package.object(at: first.center)?.id == december.calendar)
    december.change { $0.span = .month }
    #expect(december.isShown && near(december.frame, first))
    december.change { $0.move(by: 1) }
    #expect(!december.isShown)
    // Also after it has been saved and opened.
    december.package = try ProjectPackage(fileWrapper: december.package.fileWrapper())
    #expect(!december.isShown)
    december.change { $0.move(by: -1) }
    #expect(december.isShown && near(december.frame, first))
    december.change { $0.firstWeekday = 2 }
    #expect(try december.room("2026-12-25").contains(december.frame) && !near(december.frame, first))
}

@Test func picturesMovedByHandChangeTheirDay() throws {
    var december = try December()
    let (calendar, picture) = (december.calendar, december.picture)
    december.change { $0.span = .week }
    december.change { $0.span = .month }
    let other = try #require(december.package.middle(of: "2026-12-09", in: calendar))
    december.edit { $0[picture]?.frame = CGRect(center: other, size: CGSize(width: 40, height: 30)) }
    december.change { $0.span = .week }
    #expect(!december.isShown)
    december.change { $0.day = 9 }
    #expect(try december.isShown && december.room("2026-12-09").contains(december.frame))
    // Moved together with the calendar, it moves as far.
    let before = december.frame
    december.edit { $0.move([calendar, picture], by: CGPoint(x: 5, y: 7)) }
    #expect(near(december.frame, before.offsetBy(dx: 5, dy: 7)))
    december.edit { $0.move([calendar], by: CGPoint(x: -5, y: -7)) }
    #expect(near(december.frame, before))
}

@Test func onlyWhatFitsADayGoesWithIt() throws {
    var big = try December(size: CGSize(width: 400, height: 300))
    let frame = big.frame
    big.change { $0.span = .year }
    #expect(big.isShown && big.frame == frame)
}

@Test func groupsStayTogetherInTheirDay() throws {
    var december = try December()
    let first = december.frame, picture = december.picture
    let other = PageObject(frame: first.offsetBy(dx: 10, dy: 20), content: .shape(.new(.star)))
    december.edit { $0.project.objects.append(other); $0.group([picture, other.id]) }
    december.change { $0.span = .week }
    let moved = try #require(december.package[other.id]).frame, scale = december.frame.width / first.width
    #expect(scale != 1 && near(moved, december.frame.offsetBy(dx: 10 * scale, dy: 20 * scale)))
}

@Test func deletingACalendarLeavesOnlyWhatIsSeen() throws {
    var seen = try December()
    var unseen = seen
    let calendar = seen.calendar
    seen.change { $0.lineWidth = 2 }
    seen.edit { $0[calendar] = nil }
    #expect(seen.isShown)
    unseen.change { $0.span = .year }
    unseen.edit { $0[calendar] = nil }
    #expect(unseen.package.project.objects.isEmpty)
}

@Test func arrangingLeavesHiddenPicturesAlone() throws {
    var december = try December()
    december.change { $0.span = .year }
    let (calendar, picture) = (december.calendar, december.picture), text = december.package.addText()
    december.edit { $0.arrange([calendar], .front) }
    #expect(Set(december.package.project.objects.map(\.id)) == [calendar, picture, text] && december.package.project.objects.count == 3)
    #expect(december.package.project.objects.last?.id == calendar)
}
