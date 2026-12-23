import CoreGraphics
import Foundation

/// An sRGB color, saved as "#RRGGBBAA".
public struct RGBA: Codable, Hashable, Sendable {
    public var red, green, blue, alpha: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255) {
        (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha)
    }

    public static let black = RGBA(red: 0, green: 0, blue: 0)
    public static let white = RGBA(red: 255, green: 255, blue: 255)
    public static let red = RGBA(red: 220, green: 40, blue: 30)
    public static let gray = RGBA(red: 150, green: 150, blue: 150)
    public static let paleGray = RGBA(red: 230, green: 230, blue: 230)

    public var hex: String { String(format: "#%02X%02X%02X%02X", red, green, blue, alpha) }

    public init?(hex: String) {
        let digits = hex.dropFirst()
        guard hex.first == "#", digits.count == 8, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(red: UInt8(value >> 24), green: UInt8(value >> 16 & 255), blue: UInt8(value >> 8 & 255),
                  alpha: UInt8(value & 255))
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let color = RGBA(hex: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a color: \(text)")
        }
        self = color
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }

    public var cgColor: CGColor {
        CGColor(srgbRed: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255, alpha: Double(alpha) / 255)
    }

    public init?(cgColor: CGColor) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let parts = cgColor.converted(to: space, intent: .defaultIntent, options: nil)?.components, parts.count == 4
        else { return nil }
        let bytes = parts.map { UInt8((min(max($0, 0), 1) * 255).rounded()) }
        self.init(red: bytes[0], green: bytes[1], blue: bytes[2], alpha: bytes[3])
    }
}
