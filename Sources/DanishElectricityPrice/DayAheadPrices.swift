import Foundation

/// One row of Energi Data Service's `DayAheadPrices` dataset (15-minute resolution since 1 Oct 2025).
/// Prices are spot prices per MWh, excluding VAT, tariffs and taxes.
public struct DayAheadRecord: Decodable, Sendable, Equatable {
  /// Start of the interval in UTC, without a zone suffix, e.g. "2026-12-04T23:00:00".
  public let timeUTC: String
  /// Same instant in Danish local time, without an offset (ambiguous on the autumn DST night, so `timeUTC` is used).
  public let timeDK: String
  public let priceArea: String
  public let dayAheadPriceDKK: Double?
  public let dayAheadPriceEUR: Double?

  enum CodingKeys: String, CodingKey {
    case timeUTC = "TimeUTC"
    case timeDK = "TimeDK"
    case priceArea = "PriceArea"
    case dayAheadPriceDKK = "DayAheadPriceDKK"
    case dayAheadPriceEUR = "DayAheadPriceEUR"
  }
}

/// The envelope the API returns around `records`.
public struct DayAheadResponse: Decodable, Sendable {
  public let total: Int?
  public let dataset: String?
  public let records: [DayAheadRecord]
}

/// Turns `DayAheadPrices` rows into price points. No network: fetch the JSON yourself, e.g.
/// `https://api.energidataservice.dk/dataset/DayAheadPrices?start=2026-12-04&end=2026-12-06&filter={"PriceArea":["DK1","DK2"]}`.
public enum DayAheadPrices {
  /// Rows outside this range (DKK/MWh) are treated as broken data and dropped.
  public static let plausibleDKKPerMWh: ClosedRange<Double> = -10_000...100_000

  /// Price points from a raw `DayAheadPrices` response, sorted by start.
  public static func points(from data: Data) throws -> [PricePoint] {
    points(from: try JSONDecoder().decode(DayAheadResponse.self, from: data))
  }

  /// Price points from decoded rows, sorted by start. Rows without a DKK price, with an implausible price
  /// (`plausibleDKKPerMWh`) or with an unknown area are dropped, and a repeated (start, area) row counts once.
  public static func points(from response: DayAheadResponse) -> [PricePoint] {
    struct Key: Hashable {
      let start: Date
      let area: PriceArea
    }
    var seen = Set<Key>()
    let rows = response.records.compactMap { record -> (start: Date, area: PriceArea, price: Double)? in
      guard let start = parseUTC(record.timeUTC), let price = record.dayAheadPriceDKK,
        plausibleDKKPerMWh.contains(price), let area = PriceArea(rawValue: record.priceArea),
        seen.insert(Key(start: start, area: area)).inserted
      else {
        return nil
      }
      return (start, area, price)
    }
    // Resolution follows from the rows kept (15 min today; hourly before Oct 2025); default to 15 min. A dropped row
    // off the grid must not shorten every point.
    let distinct = Array(Set(rows.map(\.start))).sorted()
    let step = zip(distinct, distinct.dropFirst()).map { $1.timeIntervalSince($0) }.min() ?? 900
    return rows
      .map { PricePoint(start: $0.start, duration: min(step, 3600), area: $0.area, dkkPerMWh: $0.price) }
      .sorted { $0.start < $1.start }
  }

  /// Parses the API's `TimeUTC` ("2026-12-04T23:00:00", no zone suffix).
  public static func parseUTC(_ string: String) -> Date? {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    return formatter.date(from: string)
  }
}
