import CoreGraphics
import Foundation

/// Where something is in a day of a calendar, so that it goes with its date like the day's text does.
public struct DayPlace: Codable, Equatable, Sendable {
    var calendar: UUID
    var day: String
    /// The size the day's room had, and where in it the middle of the object, or of its group, was: from 0 to 1.
    var room: CGSize
    var spot: CGPoint
    /// From there to the object's own middle.
    var offset: CGPoint
    var size: CGSize
}

extension ProjectPackage {
    /// What is much larger than a day is for the whole page, wherever its middle is.
    private static let largest = 1.75

    private func calendar(_ id: UUID) -> (grid: CalendarGrid, frame: CGRect)? {
        guard let object = self[id], case .calendar(let grid) = object.content, object.rotation == 0 else { return nil }
        return (grid, object.frame)
    }

    private func room(for place: DayPlace) -> CGRect? {
        calendar(place.calendar).flatMap { found in
            CalendarLayout(found.grid, in: found.frame).days.first { $0.isWritable && $0.cell.key == place.day }?.note
        }
    }

    /// False for what is in a day that its calendar doesn't show now.
    public func isShown(_ object: PageObject) -> Bool { object.place.map { room(for: $0) != nil } ?? true }

    /// The room in the day at a point, of the frontmost calendar there.
    func day(at point: CGPoint, on panel: Panel) -> (calendar: UUID, day: CalendarLayout.Placed)? {
        for object in project.objects.reversed() where object.panel == panel {
            if let found = calendar(object.id), let day = CalendarLayout(found.grid, in: found.frame).day(at: point) { return (object.id, day) }
        }
        return nil
    }

    /// The middle of a day that can be written in.
    public func middle(of day: String, in id: UUID) -> CGPoint? {
        calendar(id).flatMap { found in CalendarLayout(found.grid, in: found.frame).days.first { $0.isWritable && $0.cell.key == day }?.note.center }
    }

    /// Called after each edit. What was in a day goes where the day is now; what was moved by hand is wherever it was put.
    public mutating func followDays(after old: ProjectPackage) {
        var changed: Set<UUID> = [], gone: Set<UUID> = []
        for object in old.project.objects {
            guard case .calendar = object.content else { continue }
            if let new = self[object.id] { if new.content != object.content || new.frame != object.frame { changed.insert(object.id) } } else { gone.insert(object.id) }
        }
        let before = Dictionary(old.project.objects.map { ($0.id, $0) }) { first, _ in first }
        // Taking a calendar away leaves what can be seen, and takes along what can't.
        project.objects.removeAll { object in
            object.place.map { gone.contains($0.calendar) } == true && before[object.id].map(old.isShown) == false
        }
        for index in project.objects.indices {
            let object = project.objects[index]
            if case .calendar = object.content { continue }
            guard let was = before[object.id] else {
                project.objects[index].place = nil
                continue
            }
            if let place = object.place, !changed.contains(place.calendar), gone.contains(place.calendar) || object.frame != was.frame {
                project.objects[index].place = nil
            }
            guard !changed.isEmpty else { continue }
            if project.objects[index].place == nil, let place = old.place(of: was), changed.contains(place.calendar) { project.objects[index].place = place }
            guard let place = project.objects[index].place, changed.contains(place.calendar), let room = room(for: place) else { continue }
            var scale = min(room.width / place.room.width, room.height / place.room.height)
            // Letters keep their size, and so does their box.
            if case .text = object.content { scale = 1 }
            let middle = CGPoint(x: room.minX + place.spot.x * room.width + place.offset.x * scale, y: room.minY + place.spot.y * room.height + place.offset.y * scale)
            let frame = CGRect(center: middle, size: CGSize(width: place.size.width * scale, height: place.size.height * scale))
            let now = object.frame
            if max(abs(frame.minX - now.minX), abs(frame.minY - now.minY), abs(frame.width - now.width), abs(frame.height - now.height)) > 0.001 {
                project.objects[index].frame = frame
            }
        }
    }

    /// The day an object is in, if it or its group is in one.
    private func place(of object: PageObject) -> DayPlace? {
        if case .border = object.content { return nil }
        let all = object.group.map { group in project.objects.filter { $0.group == group && $0.panel == object.panel } } ?? [object]
        guard !all.contains(where: { if case .calendar = $0.content { true } else { false } }) else { return nil }
        let bounds: CGRect = all.map(\.bounds).reduce(CGRect.null) { $0.union($1) }
        guard let (calendar, day) = day(at: bounds.center, on: object.panel), day.note.width > 0, day.note.height > 0,
              bounds.width <= day.frame.width * Self.largest, bounds.height <= day.frame.height * Self.largest else { return nil }
        let center = object.frame.center
        return DayPlace(calendar: calendar, day: day.cell.key, room: day.note.size,
                        spot: CGPoint(x: (bounds.midX - day.note.minX) / day.note.width, y: (bounds.midY - day.note.minY) / day.note.height),
                        offset: CGPoint(x: center.x - bounds.midX, y: center.y - bounds.midY), size: object.frame.size)
    }
}
