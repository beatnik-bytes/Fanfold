import CoreGraphics
import Foundation

/// Colors running into each other.
public struct Blend: Codable, Equatable, Sendable {
    public struct Stop: Codable, Equatable, Sendable {
        public var color: RGBA
        /// From 0, where the blend starts, to 1.
        public var place: Double

        public init(_ color: RGBA, at place: Double) {
            self.color = color
            self.place = place
        }
    }

    public var stops: [Stop]
    /// Where it runs to, in degrees: 0 is to the right, 90 down.
    public var angle: Double
    /// From the middle outward, whatever the angle.
    public var isRound: Bool

    public init(_ stops: [Stop], angle: Double = 90, isRound: Bool = false) {
        self.stops = stops
        self.angle = angle
        self.isRound = isRound
    }

    public init(_ first: RGBA, _ last: RGBA, angle: Double = 90, isRound: Bool = false) {
        self.init([Stop(first, at: 0), Stop(last, at: 1)], angle: angle, isRound: isRound)
    }

    /// Reaches from corner to corner, so that both end colors are seen at any angle.
    func draw(in frame: CGRect, _ context: CGContext) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let gradient = CGGradient(colorsSpace: space, colors: stops.map(\.color.cgColor) as CFArray, locations: stops.map { CGFloat($0.place) })
        else { return }
        let options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        if isRound {
            // An oval as wide and high as the frame, a little larger to reach into the corners.
            context.saveGState()
            context.translateBy(x: frame.midX, y: frame.midY)
            context.scaleBy(x: frame.width / 2, y: frame.height / 2)
            context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1.2, options: options)
            context.restoreGState()
        } else {
            let direction = CGVector(dx: cos(angle * .pi / 180), dy: sin(angle * .pi / 180))
            let reach = (abs(direction.dx) * frame.width + abs(direction.dy) * frame.height) / 2
            context.drawLinearGradient(gradient, start: CGPoint(x: frame.midX - direction.dx * reach, y: frame.midY - direction.dy * reach),
                                       end: CGPoint(x: frame.midX + direction.dx * reach, y: frame.midY + direction.dy * reach), options: options)
        }
    }
}

/// What a shape or a page's background is filled with.
public enum Fill: Equatable, Sendable {
    case color(RGBA)
    case blend(Blend)
    /// Covers everything; what sticks out is cut off.
    case picture(Picture)

    var media: [String] { if case .picture(let picture) = self { [picture.media] } else { [] } }
}

/// Saved with its kind as the key: `{"color": "#RRGGBBAA"}`.
extension Fill: Codable {
    private enum Key: String, CodingKey { case color, blend, picture }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        switch container.allKeys.first {
        case .color: self = .color(try container.decode(RGBA.self, forKey: .color))
        case .blend: self = .blend(try container.decode(Blend.self, forKey: .blend))
        case .picture: self = .picture(try container.decode(Picture.self, forKey: .picture))
        case nil: throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unknown fill"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        switch self {
        case .color(let color): try container.encode(color, forKey: .color)
        case .blend(let blend): try container.encode(blend, forKey: .blend)
        case .picture(let picture): try container.encode(picture, forKey: .picture)
        }
    }
}
