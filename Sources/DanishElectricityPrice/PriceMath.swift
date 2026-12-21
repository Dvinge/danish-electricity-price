import Foundation

/// Pure price arithmetic. Tariffs and the electricity tax are added in `FullPrice.swift`.
public enum PriceMath {
  /// Danish VAT (moms).
  public static let vatRate = 0.25

  /// DKK/MWh → kr/kWh, optionally with 25 % VAT.
  public static func krPerKWh(dkkPerMWh: Double, includeVAT: Bool) -> Double {
    let kr = dkkPerMWh / 1000
    return includeVAT ? kr * (1 + vatRate) : kr
  }

  /// Average 15-minute points into whole hours (UTC hour buckets; Danish offsets are whole hours).
  /// An hour with fewer than four quarters is averaged over the quarters it has. Result is sorted by start.
  public static func hourlyAverages(_ points: [PricePoint]) -> [PricePoint] {
    struct Key: Hashable {
      let hour: Date
      let area: PriceArea
    }
    var buckets: [Key: [Double]] = [:]
    for point in points {
      let hour = Date(timeIntervalSince1970: (point.start.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
      buckets[Key(hour: hour, area: point.area), default: []].append(point.dkkPerMWh)
    }
    return buckets
      .map { key, values in
        PricePoint(start: key.hour, duration: 3600, area: key.area, dkkPerMWh: values.reduce(0, +) / Double(values.count))
      }
      .sorted { ($0.start, $0.area.rawValue) < ($1.start, $1.area.rawValue) }
  }

  /// The cheapest run of `hours` consecutive hourly points (by average price) that does not end before `notBefore`'s
  /// hour starts; the window may start in the current hour. Points must be hourly (see `hourlyAverages`) and from one
  /// area. Gaps break a run. Ties keep the earliest window. Nil when no run is long enough.
  public static func cheapestWindow(hours: Int, in points: [PricePoint], notBefore: Date? = nil) -> PriceWindow? {
    guard hours > 0 else { return nil }
    let sorted = points
      .filter { point in notBefore.map { point.end > $0 } ?? true }
      .sorted { $0.start < $1.start }
    guard sorted.count >= hours else { return nil }

    var best: (sum: Double, range: Range<Int>)?
    for startIndex in 0...(sorted.count - hours) {
      let range = startIndex..<(startIndex + hours)
      let run = sorted[range]
      let contiguous = zip(run, run.dropFirst()).allSatisfy { $0.end == $1.start }
      guard contiguous else { continue }
      let sum = run.map(\.dkkPerMWh).reduce(0, +)
      if best == nil || sum < best!.sum { best = (sum, range) }
    }
    return best.map { PriceWindow(points: Array(sorted[$0.range])) }
  }

  /// The point covering `date`, if any.
  public static func current(in points: [PricePoint], at date: Date) -> PricePoint? {
    points.first { $0.contains(date) }
  }
}

/// Danish calendar days, independent of the device's time zone.
public enum DanishTime {
  public static let timeZone = TimeZone(identifier: "Europe/Copenhagen")!

  public static var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    calendar.locale = Locale(identifier: "da_DK")
    return calendar
  }

  public static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

  /// Midnight `days` Danish days after the day containing `date` (handles 23- and 25-hour days).
  public static func startOfDay(_ date: Date, addingDays days: Int) -> Date {
    calendar.date(byAdding: .day, value: days, to: startOfDay(date))!
  }

  /// Points that start on the Danish day containing `date`.
  public static func points(_ points: [PricePoint], onDayOf date: Date) -> [PricePoint] {
    let start = startOfDay(date)
    let end = startOfDay(date, addingDays: 1)
    return points.filter { $0.start >= start && $0.start < end }
  }
}

/// How an hour's price compares with the rest of its Danish calendar day.
public enum PriceLevel: String, CaseIterable, Sendable {
  case cheap
  case normal
  case expensive
}

extension PriceMath {
  /// At or below this percentile of the day is cheap.
  public static let cheapPercentile = 0.33
  /// At or above this percentile of the day is expensive.
  public static let expensivePercentile = 0.67
  /// A day whose P90 − P10 is under this (DKK/MWh excl. VAT, i.e. 0.25 kr/kWh) is flat: every hour is normal.
  public static let flatDaySpreadDKKPerMWh = 250.0

  /// The level of each hourly point, relative to the Danish calendar day it starts on. Computed on the prices as given
  /// (spot, or the full price) excluding VAT, so VAT never changes a level but a grid tariff's evening peak does.
  /// Points must be hourly and from one area.
  public static func levels(_ hourly: [PricePoint]) -> [PricePoint.ID: PriceLevel] {
    let days = Dictionary(grouping: hourly) { DanishTime.startOfDay($0.start) }
    var result: [PricePoint.ID: PriceLevel] = [:]
    for points in days.values {
      let sorted = points.map(\.dkkPerMWh).sorted()
      let flat = percentile(0.9, of: sorted) - percentile(0.1, of: sorted) < flatDaySpreadDKKPerMWh
      let cheapAtOrBelow = percentile(cheapPercentile, of: sorted)
      let expensiveAtOrAbove = percentile(expensivePercentile, of: sorted)
      for point in points {
        result[point.id] =
          if flat { .normal }
          else if point.dkkPerMWh <= cheapAtOrBelow { .cheap }
          else if point.dkkPerMWh >= expensiveAtOrAbove { .expensive }
          else { .normal }
      }
    }
    return result
  }

  /// Linear-interpolated percentile (`p` in 0…1) of ascending, non-empty `sorted` values.
  public static func percentile(_ p: Double, of sorted: [Double]) -> Double {
    let position = p * Double(sorted.count - 1)
    let lower = Int(position.rounded(.down))
    let upper = min(lower + 1, sorted.count - 1)
    return sorted[lower] + (sorted[upper] - sorted[lower]) * (position - Double(lower))
  }
}
