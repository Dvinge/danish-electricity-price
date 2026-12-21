import Foundation
import Testing

@testable import DanishElectricityPrice

// Expected values are written out by hand from UTC arithmetic and the bundled tariff table, not computed with the code
// under test.

func apiUTC(_ string: String) -> Date { DayAheadPrices.parseUTC(string)! }

func fixture(_ name: String) throws -> Data {
  let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
  return try Data(contentsOf: url)
}

/// `count` quarters from `startUTC` for each area, priced by quarter index.
func quarters(
  from startUTC: String, count: Int, areas: [PriceArea] = PriceArea.allCases, dkkPerMWh: (Int) -> Double = { _ in 500 }
) -> [PricePoint] {
  let start = apiUTC(startUTC)
  return areas.flatMap { area in
    (0..<count).map { i in
      PricePoint(start: start.addingTimeInterval(Double(i) * 900), duration: 900, area: area, dkkPerMWh: dkkPerMWh(i))
    }
  }
}

let n1Company = GridCompany.company(gln: "5790001089030")!  // DK1
let radiusCompany = GridCompany.company(gln: "5790000705689")!  // DK2

/// Spot + the grid company's tariff for that hour's band + Energinet's tariffs + elafgift, plus 25 % VAT on the whole
/// sum, in DK1 and DK2.
@Suite struct FullPriceTotalTests {
  /// 4 Dec 2026 (Danish midnight = 3 Dec 23:00 UTC). Spot per Danish hour h: `base + h/100` kr/kWh excl. VAT; the four
  /// quarters differ (-2, 0, +1, +1 øre) and average to that.
  static func spotDay(area: PriceArea, base: Double) -> [PricePoint] {
    let offsets = [-0.02, 0, 0.01, 0.01]
    return quarters(from: "2026-12-03T23:00:00", count: 96, areas: [area]) { i in
      (base + Double(i / 4) / 100 + offsets[i % 4]) * 1000
    }
  }

  /// (Danish hour, spot, grid tariff from grid-tariffs-snapshot.json, total incl. VAT).
  /// Energinet 0.115 + elafgift 0.008 kr/kWh excl. VAT in 2026.
  /// The band edges (05/06, 16/17, 20/21) catch a lookup by UTC hour or one hour off.
  static let dk1Expected: [(hour: Int, spot: Double, grid: Double, total: Double)] = [
    (3, 0.53, 0.087854, 0.9260675),  // night band: (0.53 + 0.087854 + 0.123) × 1.25
    (5, 0.55, 0.087854, 0.9510675),
    (6, 0.56, 0.263563, 1.18320375),
    (14, 0.64, 0.263563, 1.28320375),
    (16, 0.66, 0.263563, 1.30820375),
    (17, 0.67, 0.79069, 1.9796125),  // peak (17–21)
    (20, 0.70, 0.79069, 2.0171125),
    (21, 0.71, 0.263563, 1.37070375),
  ]
  static let dk2Expected: [(hour: Int, spot: Double, grid: Double, total: Double)] = [
    (3, 0.83, 0.106175, 1.32396875),
    (5, 0.85, 0.106175, 1.34896875),
    (6, 0.86, 0.318524, 1.626905),
    (14, 0.94, 0.318524, 1.726905),
    (16, 0.96, 0.318524, 1.751905),
    (17, 0.97, 0.955573, 2.56071625),
    (20, 1.00, 0.955573, 2.59821625),
    (21, 1.01, 0.318524, 1.814405),
  ]

  func check(
    area: PriceArea, company: GridCompany, base: Double, expected: [(hour: Int, spot: Double, grid: Double, total: Double)]
  ) throws {
    let charges = GridCharges(company: company)
    let spot = Self.spotDay(area: area, base: base)
    let full = try #require(charges.applying(to: spot))
    let hourly = PriceMath.hourlyAverages(full)
    let spotHourly = PriceMath.hourlyAverages(spot)
    #expect(hourly.count == 24)
    for row in expected {
      let start = apiUTC("2026-12-03T23:00:00").addingTimeInterval(Double(row.hour) * 3600)
      let hour = try #require(hourly.first { $0.start == start })
      #expect(abs(hour.krPerKWh(includeVAT: true) - row.total) < 1e-6, "\(area) \(row.hour)")
      #expect(abs(hour.krPerKWh(includeVAT: false) - row.total / 1.25) < 1e-6)

      let spotHour = try #require(spotHourly.first { $0.start == start })
      let price = try #require(charges.fullPrice(of: spotHour, includeVAT: true))
      #expect(abs(price.spotExclVAT - row.spot) < 1e-9)
      #expect(abs(price.gridTariffExclVAT - row.grid) < 1e-9)
      #expect(abs(price.energinetTariffsExclVAT - 0.115) < 1e-9)
      #expect(abs(price.electricityTaxExclVAT - 0.008) < 1e-9)
      #expect(abs(price.vat - (row.spot + row.grid + 0.123) * 0.25) < 1e-9)
      #expect(abs(price.total - row.total) < 1e-6)
    }
  }

  @Test func dk1WithN1() throws {
    try check(area: .dk1, company: n1Company, base: 0.50, expected: Self.dk1Expected)
  }

  @Test func dk2WithRadius() throws {
    try check(area: .dk2, company: radiusCompany, base: 0.80, expected: Self.dk2Expected)
  }

  /// The real fixture, 4 Dec 2026 14:00–14:15 Danish time: (4.241844901 + 0.318524 + 0.115 + 0.008) × 1.25
  /// = 5.85421112625.
  @Test func realSpotPriceWithRadius() throws {
    let points = try DayAheadPrices.points(from: try fixture("dayahead-fixture"))
    let now = apiUTC("2026-12-04T13:05:00")
    let spot = try #require(PriceMath.current(in: points.filter { $0.area == .dk2 }, at: now))
    #expect(abs(spot.dkkPerMWh - 4241.844901) < 1e-6)
    let price = try #require(GridCharges(company: radiusCompany).fullPrice(of: spot))
    #expect(abs(price.total - 5.85421112625) < 1e-9)
    let applied = try #require(GridCharges(company: radiusCompany).applying(to: [spot]))
    #expect(abs(applied[0].krPerKWh(includeVAT: true) - price.total) < 1e-9)
  }

  /// The markup is added before VAT, per hour as the caller gives it.
  @Test func markupIsAddedBeforeVAT() throws {
    let spot = PricePoint(start: apiUTC("2026-12-04T13:00:00"), duration: 3600, area: .dk2, dkkPerMWh: 1000)
    let charges = GridCharges(company: radiusCompany)
    let price = try #require(charges.fullPrice(of: spot, markupExclVAT: 0.04))
    #expect(abs(price.total - (1 + 0.318524 + 0.123 + 0.04) * 1.25) < 1e-9)
    let applied = try #require(charges.applying(to: [spot]) { _ in 0.04 })
    #expect(abs(applied[0].krPerKWh(includeVAT: true) - price.total) < 1e-9)
    let noVAT = try #require(charges.fullPrice(of: spot, markupExclVAT: 0.04, includeVAT: false))
    #expect(noVAT.vat == 0)
    #expect(abs(noVAT.total - (1 + 0.318524 + 0.123 + 0.04)) < 1e-9)
  }

  /// New Year's midnight in Danish time switches the grid tariff period and Energinet's rate (0.115 → 0.105).
  @Test func newYearMidnightSwitchesTheTariffPeriodInDanishTime() throws {
    let spot = quarters(from: "2026-12-31T22:00:00", count: 8, areas: [.dk2]) { _ in 1000 }
    let full = try #require(GridCharges(company: radiusCompany).applying(to: spot))
    let hourly = PriceMath.hourlyAverages(full)
    #expect(hourly.map(\.start) == [apiUTC("2026-12-31T22:00:00"), apiUTC("2026-12-31T23:00:00")])
    #expect(abs(hourly[0].krPerKWh(includeVAT: true) - 1.801905) < 1e-6)  // (1 + 0.318524 + 0.115 + 0.008) × 1.25
    #expect(abs(hourly[1].krPerKWh(includeVAT: true) - 1.53616625) < 1e-6)  // (1 + 0.115933 + 0.105 + 0.008) × 1.25
  }

  /// All or nothing: Radius's table ends 4 Jun 2027 (exclusive), so 3 + 4 Jun together give nil.
  @Test func aDayTheTariffTableLacksGivesNil() {
    let jun3 = quarters(from: "2027-06-02T22:00:00", count: 96, areas: [.dk2]) { _ in 800 }
    let jun4 = quarters(from: "2027-06-03T22:00:00", count: 96, areas: [.dk2]) { _ in 800 }
    let charges = GridCharges(company: radiusCompany)
    #expect(charges.applying(to: jun3)?.count == 96)
    #expect(charges.applying(to: jun3 + jun4) == nil)
    #expect(charges.fullPrice(of: jun4[0]) == nil)
  }
}

@Suite struct ReadmeExampleTests {
  /// The README's example is `Sources/full-price-example/main.swift`, word for word, and prints what it says.
  @Test func readmeShowsTheExampleThatCompiles() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let readme = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
    let example = try String(
      contentsOf: root.appendingPathComponent("Sources/full-price-example/main.swift"), encoding: .utf8)
    #expect(readme.contains("```swift\n" + example + "```"))

    let start = DanishTime.calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 17))!
    let spot = PricePoint(start: start, duration: 3600, area: .dk2, dkkPerMWh: 1_250)
    let price = try #require(GridCharges(company: radiusCompany).fullPrice(of: spot, includeVAT: true))
    // (1.25 + 0.955573 + 0.115 + 0.008) × 1.25
    #expect(abs(price.total - 2.91071625) < 1e-9)
  }
}
