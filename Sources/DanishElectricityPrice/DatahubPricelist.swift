import Foundation

/// One row of Energinet's `DatahubPricelist` dataset (https://api.energidataservice.dk/dataset/DatahubPricelist).
/// `Price1`…`Price24` are kr/kWh excl. VAT for the Danish local hours 00–01 … 23–24. A flat tariff only has
/// `Price1`. `ChargeOwner` (null for Energinet since DataHub 3.0) and `VATClass` (indicative only) are not read.
public struct DatahubPricelistRecord: Decodable, Sendable, Equatable {
  public let glnNumber: String
  public let chargeType: String
  public let chargeTypeCode: String
  public let note: String?
  public let validFrom: String
  public let validTo: String?
  public let prices: [Double?]

  struct Key: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ string: String) { stringValue = string }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: Key.self)
    glnNumber = try c.decode(String.self, forKey: Key("GLN_Number"))
    chargeType = try c.decode(String.self, forKey: Key("ChargeType"))
    chargeTypeCode = try c.decode(String.self, forKey: Key("ChargeTypeCode"))
    note = try c.decodeIfPresent(String.self, forKey: Key("Note"))
    validFrom = try c.decode(String.self, forKey: Key("ValidFrom"))
    validTo = try c.decodeIfPresent(String.self, forKey: Key("ValidTo"))
    prices = try (1...24).map { try c.decodeIfPresent(Double.self, forKey: Key("Price\($0)")) }
  }
}

/// The envelope the API returns around `records`.
public struct DatahubPricelistResponse: Decodable, Sendable {
  public let records: [DatahubPricelistRecord]
}

/// Turns raw `DatahubPricelist` JSON into tariff schedules for the curated companies only.
///
/// A row is kept only if its exact `(GLN_Number, ChargeTypeCode)` pair belongs to a `GridCompany` and its
/// `ChargeType` is `D03` (tariff). Charge type codes are reused between companies (`43100` is nettarif C at Læsø
/// but something else at Elinord), and the dataset contains test actors, so anything else is dropped. Rows with
/// prices below 0 or above 5 kr/kWh, or with some but not all of `Price2…Price24`, are dropped too.
///
/// When a company has several codes, a household pays all of them (Forsyning Elnet: lokal + regional nettarif),
/// so they are added hour by hour, split wherever one of them changes.
public enum DatahubPricelistDecoder {
  public static let maxPlausibleRate = 5.0

  /// Schedules keyed by GLN, sorted by `validFrom`. `endingAfter` drops periods that ended on or before that day.
  public static func schedules(
    from data: Data, companies: [GridCompany] = GridCompany.all, endingAfter: LocalDate? = nil
  ) throws -> [String: [TariffSchedule]] {
    let records = try JSONDecoder().decode(DatahubPricelistResponse.self, from: data).records
    return schedules(from: records, companies: companies, endingAfter: endingAfter)
  }

  public static func schedules(
    from records: [DatahubPricelistRecord], companies: [GridCompany] = GridCompany.all,
    endingAfter: LocalDate? = nil
  ) -> [String: [TariffSchedule]] {
    var allowed: Set<String> = []
    for company in companies {
      for code in company.chargeTypeCodes { allowed.insert(company.gln + "|" + code) }
    }
    var byPair: [String: [TariffSchedule]] = [:]
    for record in records where record.chargeType == "D03" {
      let key = record.glnNumber + "|" + record.chargeTypeCode
      guard allowed.contains(key), let schedule = schedule(from: record) else { continue }
      if let endingAfter, let validTo = schedule.validTo, validTo <= endingAfter { continue }
      byPair[key, default: []].append(schedule)
    }
    var result: [String: [TariffSchedule]] = [:]
    for company in companies {
      let parts = company.chargeTypeCodes.map { byPair[company.gln + "|" + $0] ?? [] }
      guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty }) else { continue }
      let combined = parts.count == 1 ? parts[0] : sum(parts)
      if !combined.isEmpty { result[company.gln] = combined.sorted { $0.validFrom < $1.validFrom } }
    }
    return result
  }

  /// Adds tariffs paid together into one schedule per period in which every part has a rate. In each part the
  /// covering schedule with the latest start applies, as in `TariffSnapshot.rateExclVAT(for:at:)`. Sums are
  /// rounded to 6 decimals; identical neighbouring periods are merged.
  static func sum(_ parts: [[TariffSchedule]]) -> [TariffSchedule] {
    let starts = parts.flatMap { $0.map(\.validFrom) }
    let ends = parts.flatMap { $0.compactMap(\.validTo) }
    let bounds = Array(Set(starts + ends)).sorted()
    var result: [TariffSchedule] = []
    for (i, start) in bounds.enumerated() {
      let end = i + 1 < bounds.count ? bounds[i + 1] : nil
      let applying = parts.map { part in
        part.filter { $0.covers(start) }.max { $0.validFrom < $1.validFrom }
      }
      guard applying.allSatisfy({ $0 != nil }) else { continue }
      let hourly = (0..<24).map { hour in
        (applying.reduce(0) { $0 + $1!.hourlyExclVAT[hour] } * 1_000_000).rounded() / 1_000_000
      }
      if let last = result.last, last.validTo == start, last.hourlyExclVAT == hourly {
        result[result.count - 1] = TariffSchedule(validFrom: last.validFrom, validTo: end, hourlyExclVAT: hourly)
      } else {
        result.append(TariffSchedule(validFrom: start, validTo: end, hourlyExclVAT: hourly))
      }
    }
    return result
  }

  // MARK: Energinet's tariffs and elafgift

  /// Energinet's GLN in `DatahubPricelist` (`ChargeOwner` is null on its rows since DataHub 3.0: never key on it).
  public static let energinetGLN = "5790000432752"
  /// Transmissions nettarif and systemtarif: every household pays both, per kWh.
  public static let energinetTariffCodes = ["40000", "41000"]
  /// Elafgift for households. Not `EA-002` (reduced, elvarme), `EA-003` (a negative offset), `EA-004`…`EA-009`
  /// (exemptions) or `TrEA-001` (transmission-connected).
  public static let electricityTaxCode = "EA-001"

  /// The national per-kWh charges from raw `DatahubPricelist` JSON.
  public static func nationalCharges(from data: Data, endingAfter: LocalDate? = nil) throws -> NationalCharges {
    let records = try JSONDecoder().decode(DatahubPricelistResponse.self, from: data).records
    return nationalCharges(from: records, endingAfter: endingAfter)
  }

  /// Energinet's tariffs (`40000` + `41000`, added, split where either changes) and elafgift (`EA-001`), from rows
  /// with exactly Energinet's GLN, one of those codes and `ChargeType` D03. Only flat rows count (`Price1` alone, as
  /// `ResolutionDuration` "P1D" sends them); every other Energinet code (net-loss `40021`/`40023`, `EA-002`,
  /// negative `EA-003`, `TrEA-001`, the `41004` subscription) is dropped.
  public static func nationalCharges(
    from records: [DatahubPricelistRecord], endingAfter: LocalDate? = nil
  ) -> NationalCharges {
    func flat(_ code: String) -> [TariffSchedule] {
      records.compactMap { record in
        guard record.glnNumber == energinetGLN, record.chargeTypeCode == code, record.chargeType == "D03",
          record.prices.dropFirst().allSatisfy({ $0 == nil }), let schedule = schedule(from: record)
        else { return nil }
        if let endingAfter, let validTo = schedule.validTo, validTo <= endingAfter { return nil }
        return schedule
      }
    }
    func rates(_ schedules: [TariffSchedule]) -> [FlatRateSchedule] {
      schedules
        .map { FlatRateSchedule(validFrom: $0.validFrom, validTo: $0.validTo, rateExclVAT: $0.hourlyExclVAT[0]) }
        .sorted { $0.validFrom < $1.validFrom }
    }
    let tariffParts = energinetTariffCodes.map(flat)
    let tariffs = tariffParts.allSatisfy { !$0.isEmpty } ? sum(tariffParts) : []
    return NationalCharges(energinetTariffs: rates(tariffs), electricityTax: rates(flat(electricityTaxCode)))
  }

  /// One row as a schedule, or `nil` if it is not usable.
  public static func schedule(from record: DatahubPricelistRecord) -> TariffSchedule? {
    guard let from = LocalDate(record.validFrom), let first = record.prices.first ?? nil else { return nil }
    var validTo: LocalDate?
    if let to = record.validTo {
      guard let parsed = LocalDate(to), from < parsed else { return nil }
      validTo = parsed
    }
    let rest = record.prices.dropFirst()
    let hourly: [Double]
    if rest.allSatisfy({ $0 == nil }) {
      hourly = Array(repeating: first, count: 24)
    } else if rest.allSatisfy({ $0 != nil }) {
      hourly = record.prices.map { $0! }
    } else {
      return nil
    }
    guard hourly.allSatisfy({ $0 >= 0 && $0 <= maxPlausibleRate }) else { return nil }
    return TariffSchedule(validFrom: from, validTo: validTo, hourlyExclVAT: hourly)
  }
}

/// Energinet's tariffs and elafgift as the decoder reads them (kr/kWh excl. VAT, sorted by start).
public struct NationalCharges: Sendable, Equatable {
  public let energinetTariffs: [FlatRateSchedule]
  public let electricityTax: [FlatRateSchedule]

  public init(energinetTariffs: [FlatRateSchedule], electricityTax: [FlatRateSchedule]) {
    self.energinetTariffs = energinetTariffs
    self.electricityTax = electricityTax
  }
}
