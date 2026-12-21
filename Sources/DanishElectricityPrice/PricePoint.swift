import Foundation

/// Danish bidding zones on the day-ahead market.
public enum PriceArea: String, CaseIterable, Codable, Sendable, Identifiable {
  /// West Denmark (Jutland and Funen).
  case dk1 = "DK1"
  /// East Denmark (Zealand, Lolland-Falster and Bornholm).
  case dk2 = "DK2"

  public var id: String { rawValue }

  /// The Danish name: "Vestdanmark" or "Østdanmark".
  public var danishName: String {
    switch self {
    case .dk1: "Vestdanmark"
    case .dk2: "Østdanmark"
    }
  }
}

/// A price for one interval: 15 minutes as Energi Data Service publishes it, or one hour after
/// `PriceMath.hourlyAverages`.
public struct PricePoint: Sendable, Equatable, Identifiable, Codable {
  public let start: Date
  public let duration: TimeInterval
  public let area: PriceArea
  /// Price in DKK per MWh excluding VAT: the spot price, or the full price once `GridCharges.applying(to:)` has added
  /// the grid tariff, Energinet's tariffs and the electricity tax.
  public let dkkPerMWh: Double

  public var id: Date { start }
  public var end: Date { start.addingTimeInterval(duration) }

  public init(start: Date, duration: TimeInterval, area: PriceArea, dkkPerMWh: Double) {
    self.start = start
    self.duration = duration
    self.area = area
    self.dkkPerMWh = dkkPerMWh
  }

  public func contains(_ date: Date) -> Bool { date >= start && date < end }

  public func krPerKWh(includeVAT: Bool) -> Double {
    PriceMath.krPerKWh(dkkPerMWh: dkkPerMWh, includeVAT: includeVAT)
  }
}

/// N consecutive hours, as found by `PriceMath.cheapestWindow`.
public struct PriceWindow: Sendable, Equatable {
  public let points: [PricePoint]

  public init(points: [PricePoint]) {
    self.points = points
  }

  public var start: Date { points.first!.start }
  public var end: Date { points.last!.end }
  public var averageDKKPerMWh: Double { points.map(\.dkkPerMWh).reduce(0, +) / Double(points.count) }

  public func averageKrPerKWh(includeVAT: Bool) -> Double {
    PriceMath.krPerKWh(dkkPerMWh: averageDKKPerMWh, includeVAT: includeVAT)
  }

  public func contains(_ point: PricePoint) -> Bool { point.start >= start && point.start < end }
}
