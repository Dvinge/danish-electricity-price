import Foundation

/// A Danish calendar date ("2027-01-01") without a time or zone, so tariff periods never drift with the device's
/// time zone. Encoded as `yyyy-MM-dd`.
public struct LocalDate: Codable, Sendable, Equatable, Hashable, Comparable, CustomStringConvertible {
  public let year: Int
  public let month: Int
  public let day: Int

  public init(year: Int, month: Int, day: Int) {
    self.year = year
    self.month = month
    self.day = day
  }

  /// Parses `yyyy-MM-dd`, also with a time after it (`2026-10-01T00:00:00`, as `DatahubPricelist` sends).
  public init?(_ string: String) {
    let parts = string.prefix(10).split(separator: "-")
    guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
      (1...12).contains(m), (1...31).contains(d)
    else { return nil }
    self.init(year: y, month: m, day: d)
  }

  /// The Danish day containing `date`.
  public init(danishDayOf date: Date) {
    let c = DanishTime.calendar.dateComponents([.year, .month, .day], from: date)
    self.init(year: c.year!, month: c.month!, day: c.day!)
  }

  public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

  public static func < (lhs: LocalDate, rhs: LocalDate) -> Bool {
    (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
  }

  public init(from decoder: Decoder) throws {
    let string = try decoder.singleValueContainer().decode(String.self)
    guard let date = LocalDate(string) else {
      throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a date: \(string)"))
    }
    self = date
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(description)
  }
}

/// Which days a schedule applies to (weekday = Monday–Friday, weekend = Saturday–Sunday, Danish calendar).
public enum TariffDayType: String, Codable, Sendable, Equatable {
  case all, weekday, weekend

  /// True when `date` falls on a day of this type.
  public func matches(_ date: Date) -> Bool {
    switch self {
    case .all: return true
    case .weekday, .weekend:
      // Gregorian weekday: 1 = Sunday, 7 = Saturday.
      let weekday = DanishTime.calendar.component(.weekday, from: date)
      let isWeekend = weekday == 1 || weekday == 7
      return self == .weekend ? isWeekend : !isWeekend
    }
  }
}

/// One grid company's hourly tariff for a period, in kr/kWh excluding VAT.
public struct TariffSchedule: Codable, Sendable, Equatable {
  /// First day it applies (inclusive).
  public let validFrom: LocalDate
  /// First day it no longer applies (exclusive); `nil` = until further notice.
  public let validTo: LocalDate?
  public let dayType: TariffDayType
  /// 24 values: index 0 = 00:00–01:00 Danish time … index 23 = 23:00–24:00.
  public let hourlyExclVAT: [Double]

  public init(validFrom: LocalDate, validTo: LocalDate?, dayType: TariffDayType = .all, hourlyExclVAT: [Double]) {
    self.validFrom = validFrom
    self.validTo = validTo
    self.dayType = dayType
    self.hourlyExclVAT = hourlyExclVAT
  }

  enum CodingKeys: String, CodingKey { case validFrom, validTo, dayType, hourlyExclVAT }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    validFrom = try c.decode(LocalDate.self, forKey: .validFrom)
    validTo = try c.decodeIfPresent(LocalDate.self, forKey: .validTo)
    dayType = try c.decodeIfPresent(TariffDayType.self, forKey: .dayType) ?? .all
    hourlyExclVAT = try c.decode([Double].self, forKey: .hourlyExclVAT)
    guard hourlyExclVAT.count == 24 else {
      throw DecodingError.dataCorruptedError(
        forKey: .hourlyExclVAT, in: c, debugDescription: "Expected 24 hourly prices, got \(hourlyExclVAT.count)")
    }
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(validFrom, forKey: .validFrom)
    try c.encodeIfPresent(validTo, forKey: .validTo)
    if dayType != .all { try c.encode(dayType, forKey: .dayType) }
    try c.encode(hourlyExclVAT, forKey: .hourlyExclVAT)
  }

  public func covers(_ day: LocalDate) -> Bool {
    validFrom <= day && (validTo.map { day < $0 } ?? true)
  }
}

/// A rate that is the same every hour of every day in a period, in kr/kWh excl. VAT: Energinet's tariffs and
/// elafgift (`DatahubPricelist` rows with only `Price1`, `ResolutionDuration` "P1D").
public struct FlatRateSchedule: Codable, Sendable, Equatable {
  /// First day it applies (inclusive).
  public let validFrom: LocalDate
  /// First day it no longer applies (exclusive); `nil` = until further notice.
  public let validTo: LocalDate?
  public let rateExclVAT: Double

  public init(validFrom: LocalDate, validTo: LocalDate?, rateExclVAT: Double) {
    self.validFrom = validFrom
    self.validTo = validTo
    self.rateExclVAT = rateExclVAT
  }

  public func covers(_ day: LocalDate) -> Bool {
    validFrom <= day && (validTo.map { day < $0 } ?? true)
  }
}

extension Array where Element == FlatRateSchedule {
  /// The rate for the Danish day containing `date`: of the periods covering it, the latest start wins (as for
  /// nettarif). Nil when none covers it.
  public func rateExclVAT(at date: Date) -> Double? {
    let day = LocalDate(danishDayOf: date)
    return filter { $0.covers(day) }.max { $0.validFrom < $1.validFrom }?.rateExclVAT
  }
}

/// Grid tariffs (nettarif C) for every company in `GridCompany.all`, plus Energinet's own tariffs and elafgift, as
/// published in Energinet's `DatahubPricelist`. A copy ships in this package (`bundled`) so the full price works
/// offline.
public struct TariffSnapshot: Codable, Sendable, Equatable {
  public let schemaVersion: Int
  public let source: String
  /// When the data was read from Energinet (ISO 8601, UTC).
  public let fetchedAt: String
  /// Keyed by the company's GLN (`GridCompany.gln`).
  public let schedulesByGLN: [String: [TariffSchedule]]
  /// Energinet's transmission nettarif (`40000`) + systemtarif (`41000`), summed, excl. VAT. Same everywhere in
  /// Denmark. Optional so a file written before they were added still decodes (`bundled`'s are used then).
  public let energinetTariffs: [FlatRateSchedule]?
  /// Elafgift (`EA-001`, the household rate), excl. VAT. Optional like `energinetTariffs`.
  public let electricityTax: [FlatRateSchedule]?

  public static let currentSchemaVersion = 1
  public static let defaultSource = "Kilde: Energinet (www.energidataservice.dk)"

  public init(
    schemaVersion: Int = TariffSnapshot.currentSchemaVersion, source: String = TariffSnapshot.defaultSource,
    fetchedAt: String, schedulesByGLN: [String: [TariffSchedule]], energinetTariffs: [FlatRateSchedule]? = nil,
    electricityTax: [FlatRateSchedule]? = nil
  ) {
    self.schemaVersion = schemaVersion
    self.source = source
    self.fetchedAt = fetchedAt
    self.schedulesByGLN = schedulesByGLN
    self.energinetTariffs = energinetTariffs
    self.electricityTax = electricityTax
  }

  /// The copy bundled with this package (`Resources/grid-tariffs-snapshot.json`).
  public static let bundled: TariffSnapshot = {
    let url = Bundle.module.url(forResource: "grid-tariffs-snapshot", withExtension: "json")!
    return try! JSONDecoder().decode(TariffSnapshot.self, from: Data(contentsOf: url))
  }()

  /// The nettarif in kr/kWh excl. VAT for the hour containing `date`, or `nil` when the company is unknown or no
  /// schedule covers that day. Hours are Danish local hours: on the autumn DST night both 02:00 hours use
  /// `Price3`, and on the spring night 02:00 does not exist.
  public func rateExclVAT(for gln: String, at date: Date) -> Double? {
    guard let schedules = schedulesByGLN[gln] else { return nil }
    let day = LocalDate(danishDayOf: date)
    let hour = DanishTime.calendar.component(.hour, from: date)
    let candidates = schedules.filter { $0.covers(day) && $0.dayType.matches(date) }
    // A weekday/weekend schedule beats an all-days one; then the most recent start wins.
    let best = candidates.max { a, b in
      let aSpecific = a.dayType != .all
      let bSpecific = b.dayType != .all
      if aSpecific != bSpecific { return !aSpecific }
      return a.validFrom < b.validFrom
    }
    return best?.hourlyExclVAT[hour]
  }

  /// Energinet's tariffs (`40000` + `41000`) in kr/kWh excl. VAT on the Danish day containing `date`; from
  /// `bundled` when this snapshot has none (missing or an empty list). Nil when no period covers that day.
  public func energinetTariffExclVAT(at date: Date) -> Double? {
    Self.nonEmpty(energinetTariffs, else: Self.bundled.energinetTariffs)?.rateExclVAT(at: date)
  }

  /// Elafgift (`EA-001`) in kr/kWh excl. VAT on the Danish day containing `date`; from `bundled` when this snapshot
  /// has none (missing or an empty list). Nil when no period covers that day (never assumed: the rate changes by law,
  /// as on 2028-01-01).
  public func electricityTaxExclVAT(at date: Date) -> Double? {
    Self.nonEmpty(electricityTax, else: Self.bundled.electricityTax)?.rateExclVAT(at: date)
  }

  private static func nonEmpty(_ schedules: [FlatRateSchedule]?, else fallback: [FlatRateSchedule]?)
    -> [FlatRateSchedule]?
  {
    if let schedules, !schedules.isEmpty { return schedules }
    return fallback
  }
}
