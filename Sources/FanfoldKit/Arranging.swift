import CoreGraphics
import Foundation

public enum Arrangement: Sendable { case front, forward, backward, back }

/// (`Alignment` would be SwiftUI's.)
public enum Lineup: CaseIterable, Sendable {
    case left, center, right, top, middle, bottom
}

/// Lines the user has put on a panel, for things to stick to. They aren't printed.
public struct Guides: Codable, Equatable, Sendable {
    /// Distances from the left, of lines that go down.
    public var vertical: [Double]
    /// Distances from the top, of lines that go across.
    public var horizontal: [Double]

    public init(vertical: [Double] = [], horizontal: [Double] = []) {
        self.vertical = vertical
        self.horizontal = horizontal
    }

    public var isEmpty: Bool { vertical.isEmpty && horizontal.isEmpty }
}

extension PageObject {
    /// The upright rectangle around it as it is turned.
    public var bounds: CGRect {
        guard rotation != 0 else { return frame }
        return [Handle.topLeft, .topRight, .bottomRight, .bottomLeft].map { CGRect(origin: position(of: $0), size: .zero) }.reduce(.null) { $0.union($1) }
    }
}

extension ProjectPackage {
    public func bounds(of ids: [UUID]) -> CGRect { ids.compactMap { self[$0]?.bounds }.reduce(.null) { $0.union($1) } }

    /// The object and all that are grouped with it, back to front.
    public func unit(of id: UUID) -> [UUID] {
        guard let object = self[id] else { return [] }
        guard let group = object.group else { return [id] }
        return objects(on: object.panel).filter { $0.group == group }.map(\.id)
    }

    /// The same objects, those of a group together.
    public func units(_ ids: [UUID]) -> [[UUID]] {
        var units: [[UUID]] = [], places: [UUID: Int] = [:]
        for object in project.objects where ids.contains(object.id) {
            if let group = object.group, let place = places[group] {
                units[place].append(object.id)
            } else {
                if let group = object.group { places[group] = units.count }
                units.append([object.id])
            }
        }
        return units
    }

    public mutating func move(_ ids: [UUID], by offset: CGPoint) {
        for id in ids { self[id]?.frame.origin.x += offset.x; self[id]?.frame.origin.y += offset.y }
    }

    // MARK: Groups

    /// Groups they were in become part of the new one.
    public mutating func group(_ ids: [UUID]) {
        guard ids.count > 1 else { return }
        let group = UUID()
        for id in ids { self[id]?.group = group }
    }

    public mutating func ungroup(_ ids: [UUID]) {
        let groups = Set(ids.compactMap { self[$0]?.group })
        for index in project.objects.indices where project.objects[index].group.map(groups.contains) == true { project.objects[index].group = nil }
    }

    // MARK: Places

    /// Lines objects up with each other, a group as one; or a single one with the page, or with its half of a card's inside.
    public mutating func align(_ ids: [UUID], _ lineup: Lineup) {
        let units = units(ids)
        guard let first = units.first, let panel = self[first[0]]?.panel else { return }
        var area = bounds(of: ids)
        if units.count == 1 {
            let middle = area.center, sheet = CGRect(origin: .zero, size: project.size(of: panel))
            let part = project.halves(of: panel).min { abs($0.midX - middle.x) + abs($0.midY - middle.y) < abs($1.midX - middle.x) + abs($1.midY - middle.y) } ?? sheet
            area = part.insetBy(dx: project.margin, dy: project.margin)
        }
        for unit in units {
            let bounds = bounds(of: unit)
            var offset = CGPoint.zero
            switch lineup {
            case .left: offset.x = area.minX - bounds.minX
            case .center: offset.x = area.midX - bounds.midX
            case .right: offset.x = area.maxX - bounds.maxX
            case .top: offset.y = area.minY - bounds.minY
            case .middle: offset.y = area.midY - bounds.midY
            case .bottom: offset.y = area.maxY - bounds.maxY
            }
            move(unit, by: offset)
        }
    }

    /// Makes the space between them equal; the outermost stay where they are. It takes three.
    public mutating func distribute(_ ids: [UUID], across: Bool) {
        func low(_ rect: CGRect) -> CGFloat { across ? rect.minX : rect.minY }
        func length(_ rect: CGRect) -> CGFloat { across ? rect.width : rect.height }
        let units = units(ids).map { (ids: $0, bounds: bounds(of: $0)) }
            .sorted { low($0.bounds) + length($0.bounds) / 2 < low($1.bounds) + length($1.bounds) / 2 }
        guard units.count > 2, let first = units.first, let last = units.last else { return }
        let space = (low(last.bounds) - low(first.bounds) - units.dropLast().map { length($0.bounds) }.reduce(0, +)) / Double(units.count - 1)
        var place = low(first.bounds)
        for unit in units {
            let offset = place - low(unit.bounds)
            move(unit.ids, by: across ? CGPoint(x: offset, y: 0) : CGPoint(x: 0, y: offset))
            place += length(unit.bounds) + space
        }
    }

    // MARK: Order

    /// Among the objects of their own panel; several keep their order.
    public mutating func arrange(_ ids: [UUID], _ arrangement: Arrangement) {
        guard let panel = ids.compactMap({ self[$0]?.panel }).first else { return }
        let places = project.objects.indices.filter { project.objects[$0].panel == panel && isShown(project.objects[$0]) }
        var objects = objects(on: panel)
        let chosen = Set(ids)
        func isChosen(_ index: Int) -> Bool { chosen.contains(objects[index].id) }
        switch arrangement {
        case .front: objects = objects.filter { !chosen.contains($0.id) } + objects.filter { chosen.contains($0.id) }
        case .back: objects = objects.filter { chosen.contains($0.id) } + objects.filter { !chosen.contains($0.id) }
        case .forward:
            for index in objects.indices.dropLast().reversed() where isChosen(index) && !isChosen(index + 1) { objects.swapAt(index, index + 1) }
        case .backward:
            for index in objects.indices.dropFirst() where isChosen(index) && !isChosen(index - 1) { objects.swapAt(index, index - 1) }
        }
        for (place, object) in zip(places, objects) { project.objects[place] = object }
    }
}

extension Project {
    /// The halves of a card's inside, to center things in.
    public func halves(of panel: Panel) -> [CGRect] {
        guard panel == .inside else { return [] }
        let sheet = CGRect(origin: .zero, size: size(of: panel)), isTall = orientation == .tall
        let (a, b) = sheet.divided(atDistance: (isTall ? sheet.width : sheet.height) / 2, from: isTall ? .minXEdge : .minYEdge)
        return [a, b]
    }
}
