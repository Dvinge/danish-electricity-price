import Foundation

/// What a household in one grid company's area pays on top of the spot price, per kWh: the company's grid tariff
/// (nettarif C, by hour), Energinet's transmission and system tariffs, and the electricity tax (elafgift), all read from
/// a `TariffSnapshot`. VAT and the retailer's markup are added by `FullPrice`.
public struct GridCharges: Sendable, Equatable {
  public let company: GridCompany
  public let snapshot: TariffSnapshot

  public init(company: GridCompany, snapshot: TariffSnapshot = .bundled) {
    self.company = company
    self.snapshot = snapshot
  }

  /// The three charges for one hour, in kr/kWh excl. VAT.
  public struct Parts: Sendable, Equatable {
    public let gridTariff: Double
    public let energinetTariffs: Double
    public let electricityTax: Double

    public var sum: Double { gridTariff + energinetTariffs + electricityTax }
  }

  /// Grid tariff in kr/kWh excl. VAT for the hour containing `date`, nil when no schedule covers that day.
  public func gridTariffExclVAT(at date: Date) -> Double? {
    snapshot.rateExclVAT(for: company.gln, at: date)
  }

  /// Energinet's tariffs in kr/kWh excl. VAT on the day containing `date`.
  public func energinetTariffsExclVAT(at date: Date) -> Double? { snapshot.energinetTariffExclVAT(at: date) }

  /// Electricity tax in kr/kWh excl. VAT on the day containing `date`.
  public func electricityTaxExclVAT(at date: Date) -> Double? { snapshot.electricityTaxExclVAT(at: date) }

  /// All three charges for the hour containing `date`, nil unless all three are known.
  public func parts(at date: Date) -> Parts? {
    guard let grid = gridTariffExclVAT(at: date), let energinet = energinetTariffsExclVAT(at: date),
      let tax = electricityTaxExclVAT(at: date)
    else { return nil }
    return Parts(gridTariff: grid, energinetTariffs: energinet, electricityTax: tax)
  }

  /// `points` (spot, DKK/MWh excl. VAT) with the charges and the retailer's markup added to each price, still DKK/MWh
  /// excl. VAT, so hourly averages, levels and the cheapest window can all be computed on the full price. The charges
  /// are constant within a Danish hour, so hourly averages of the result are the spot average plus that hour's charges.
  ///
  /// All or nothing: nil when the snapshot lacks any charge for any of the points' hours, so a day never mixes full
  /// prices with spot prices. `markupExclVAT` gives the retailer's markup in kr/kWh excl. VAT for a point's start.
  public func applying(to points: [PricePoint], markupExclVAT: (Date) -> Double = { _ in 0 }) -> [PricePoint]? {
    var result: [PricePoint] = []
    result.reserveCapacity(points.count)
    for point in points {
      guard let parts = parts(at: point.start) else { return nil }
      let rate = parts.gridTariff + parts.energinetTariffs + parts.electricityTax + markupExclVAT(point.start)
      result.append(
        PricePoint(start: point.start, duration: point.duration, area: point.area, dkkPerMWh: point.dkkPerMWh + rate * 1000))
    }
    return result
  }

  /// The full price of one spot price, nil unless every charge is known for its hour.
  public func fullPrice(of spot: PricePoint, markupExclVAT: Double = 0, includeVAT: Bool = true) -> FullPrice? {
    guard let parts = parts(at: spot.start) else { return nil }
    return FullPrice(
      start: spot.start, end: spot.end, spotExclVAT: spot.dkkPerMWh / 1000, gridTariffExclVAT: parts.gridTariff,
      energinetTariffsExclVAT: parts.energinetTariffs, electricityTaxExclVAT: parts.electricityTax,
      markupExclVAT: markupExclVAT, includeVAT: includeVAT)
  }
}

/// What one price is made of, in kr/kWh: spot, the grid tariff, Energinet's tariffs, the electricity tax, the
/// retailer's markup, then VAT on the sum (VAT is paid on the taxes too). Fixed monthly subscriptions are not in it.
public struct FullPrice: Sendable, Equatable {
  public let start: Date
  public let end: Date
  /// Spot price in kr/kWh excl. VAT.
  public let spotExclVAT: Double
  /// The grid company's tariff in kr/kWh excl. VAT.
  public let gridTariffExclVAT: Double
  /// Energinet's transmission and system tariffs in kr/kWh excl. VAT.
  public let energinetTariffsExclVAT: Double
  /// Electricity tax (elafgift) in kr/kWh excl. VAT.
  public let electricityTaxExclVAT: Double
  /// The retailer's markup in kr/kWh excl. VAT (0 when none).
  public let markupExclVAT: Double
  public let includeVAT: Bool

  public init(
    start: Date, end: Date, spotExclVAT: Double, gridTariffExclVAT: Double = 0, energinetTariffsExclVAT: Double = 0,
    electricityTaxExclVAT: Double = 0, markupExclVAT: Double = 0, includeVAT: Bool
  ) {
    self.start = start
    self.end = end
    self.spotExclVAT = spotExclVAT
    self.gridTariffExclVAT = gridTariffExclVAT
    self.energinetTariffsExclVAT = energinetTariffsExclVAT
    self.electricityTaxExclVAT = electricityTaxExclVAT
    self.markupExclVAT = markupExclVAT
    self.includeVAT = includeVAT
  }

  public var subtotalExclVAT: Double {
    spotExclVAT + gridTariffExclVAT + energinetTariffsExclVAT + electricityTaxExclVAT + markupExclVAT
  }
  public var vat: Double { includeVAT ? subtotalExclVAT * PriceMath.vatRate : 0 }
  /// The price per kWh, in kr.
  public var total: Double { subtotalExclVAT + vat }
}
