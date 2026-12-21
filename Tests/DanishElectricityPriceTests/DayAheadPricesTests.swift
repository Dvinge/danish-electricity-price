import Foundation
import Testing

@testable import DanishElectricityPrice

@Suite struct DayAheadPricesTests {
  @Test func decodesTheRealResponse() throws {
    let points = try DayAheadPrices.points(from: try fixture("dayahead-fixture"))
    #expect(!points.isEmpty)
    #expect(Set(points.map(\.area)) == [.dk1, .dk2])
    #expect(points.allSatisfy { $0.duration == 900 })
    #expect(zip(points, points.dropFirst()).allSatisfy { $0.start <= $1.start })
  }

  /// A repeated (start, area) row counts once; rows without a price, with an unknown area or an absurd price go.
  @Test func dropsDuplicatesAndUnusableRows() throws {
    func row(_ time: String, _ area: String, _ price: Double?) -> String {
      let value = price.map { String($0) } ?? "null"
      return #"{"TimeUTC":"\#(time)","TimeDK":"\#(time)","PriceArea":"\#(area)","DayAheadPriceDKK":\#(value),"DayAheadPriceEUR":null}"#
    }
    let rows = [
      row("2026-12-06T10:00:00", "DK1", 500), row("2026-12-06T10:15:00", "DK1", 501),
      row("2026-12-06T10:00:00", "DK1", 10_000), row("2026-12-06T10:05:00", "DK1", nil),
      row("2026-12-06T10:05:00", "SE3", 500), row("2026-12-06T10:05:00", "DK1", 1e9),
    ]
    let json = #"{"total":6,"dataset":"DayAheadPrices","records":[\#(rows.joined(separator: ","))]}"#
    let points = try DayAheadPrices.points(from: Data(json.utf8))
    #expect(points.map(\.dkkPerMWh) == [500, 501])
    #expect(points.allSatisfy { $0.duration == 900 })
  }

  /// 25 Oct 2026 has 100 quarters and 25 hours on the right UTC hours: none lost, none doubled.
  @Test func autumnDayHas100QuartersAnd25Hours() throws {
    let all = try DayAheadPrices.points(from: try fixture("dst-autumn-fixture"))
    let now = apiUTC("2026-10-25T13:00:00")
    #expect(DanishTime.startOfDay(now) == apiUTC("2026-10-24T22:00:00"))
    #expect(DanishTime.startOfDay(now, addingDays: 1) == apiUTC("2026-10-25T23:00:00"))
    let day = DanishTime.points(all.filter { $0.area == .dk1 }, onDayOf: now)
    #expect(day.count == 100)
    let hourly = PriceMath.hourlyAverages(day)
    #expect(hourly.map(\.start) == (0..<25).map { apiUTC("2026-10-24T22:00:00").addingTimeInterval(Double($0) * 3600) })
    for hour in hourly {
      let four = day.filter { $0.start >= hour.start && $0.start < hour.end }
      #expect(four.count == 4)
      #expect(abs(hour.dkkPerMWh - four.map(\.dkkPerMWh).reduce(0, +) / 4) < 1e-9)
    }
  }

  /// 29 Mar 2026 has 92 quarters and 23 hours.
  @Test func springDayHas92QuartersAnd23Hours() throws {
    let all = try DayAheadPrices.points(from: try fixture("dst-spring"))
    let now = apiUTC("2026-03-29T12:00:00")
    #expect(DanishTime.startOfDay(now) == apiUTC("2026-03-28T23:00:00"))
    #expect(DanishTime.startOfDay(now, addingDays: 1) == apiUTC("2026-03-29T22:00:00"))
    let day = DanishTime.points(all, onDayOf: now)
    #expect(day.count == 92)
    let hourly = PriceMath.hourlyAverages(day)
    #expect(hourly.map(\.start) == (0..<23).map { apiUTC("2026-03-28T23:00:00").addingTimeInterval(Double($0) * 3600) })
  }

  /// The autumn night's two 02:00 hours both use the grid tariff's 02–03 price.
  @Test func bothAutumnTwoOClockHoursUseTheSameGridTariffHour() throws {
    let first = apiUTC("2026-10-25T00:00:00")  // 02:00 CEST
    let second = apiUTC("2026-10-25T01:00:00")  // 02:00 CET
    let snapshot = TariffSnapshot(
      fetchedAt: "2026-10-01T00:00:00Z",
      schedulesByGLN: [
        n1Company.gln: [
          TariffSchedule(
            validFrom: LocalDate(year: 2026, month: 10, day: 1), validTo: nil,
            hourlyExclVAT: (0..<24).map { Double($0) / 100 })
        ]
      ])
    #expect(snapshot.rateExclVAT(for: n1Company.gln, at: first) == 0.02)
    #expect(snapshot.rateExclVAT(for: n1Company.gln, at: second) == 0.02)
  }
}

@Suite struct CheapestWindowTests {
  /// Deterministic pseudo-random numbers (no seeded generator in the standard library).
  struct LCG {
    var state: UInt64
    mutating func next() -> UInt64 {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return state >> 33
    }
    mutating func int(_ range: ClosedRange<Int>) -> Int {
      range.lowerBound + Int(next() % UInt64(range.count))
    }
  }

  /// The obvious answer: try every start hour, keep runs of `hours` points one hour apart, earliest minimum wins.
  static func bruteForce(hours: Int, in points: [PricePoint], notBefore: Date) -> (start: Date, sum: Double)? {
    let byStart = Dictionary(uniqueKeysWithValues: points.map { ($0.start, $0) })
    var best: (start: Date, sum: Double)?
    for first in points.sorted(by: { $0.start < $1.start }) where first.end > notBefore {
      let run = (0..<hours).compactMap { byStart[first.start.addingTimeInterval(Double($0) * 3600)] }
      guard run.count == hours else { continue }
      let sum = run.map(\.dkkPerMWh).reduce(0, +)
      if best == nil || sum < best!.sum - 1e-9 { best = (first.start, sum) }
    }
    return best
  }

  @Test func matchesTheBruteForceMinimumOnRandomDaysWithGaps() {
    var rng = LCG(state: 231)
    let origin = apiUTC("2026-12-03T23:00:00")
    for trial in 0..<300 {
      var points: [PricePoint] = []
      for h in 0..<48 where rng.int(0...9) > 0 {  // about one hour in ten is missing
        let price = Double(rng.int(-200...3000))
        points.append(
          PricePoint(start: origin.addingTimeInterval(Double(h) * 3600), duration: 3600, area: .dk1, dkkPerMWh: price))
      }
      let now = origin.addingTimeInterval(Double(rng.int(0...47 * 60)) * 60)
      let hours = rng.int(1...5)
      var shuffled = points
      for i in shuffled.indices.reversed() where i > 0 { shuffled.swapAt(i, rng.int(0...i)) }
      let found = PriceMath.cheapestWindow(hours: hours, in: shuffled, notBefore: now)
      let expected = Self.bruteForce(hours: hours, in: points, notBefore: now)
      #expect(found?.start == expected?.start, "trial \(trial)")
      if let found, let expected {
        #expect(found.points.count == hours)
        #expect(abs(found.points.map(\.dkkPerMWh).reduce(0, +) - expected.sum) < 1e-6, "trial \(trial)")
        #expect(found.end > now)
        #expect(zip(found.points, found.points.dropFirst()).allSatisfy { $0.end == $1.start })
      }
    }
  }
}

@Suite struct PriceLevelTests {
  /// A day from 0 to 2300 DKK/MWh in steps of 100: the bottom third is cheap, the top third expensive.
  @Test func levelsSplitTheDayInThirds() {
    let start = apiUTC("2026-12-03T23:00:00")
    let hourly = (0..<24).map {
      PricePoint(start: start.addingTimeInterval(Double($0) * 3600), duration: 3600, area: .dk1, dkkPerMWh: Double($0) * 100)
    }
    let levels = PriceMath.levels(hourly)
    #expect(levels[hourly[0].id] == .cheap)
    #expect(levels[hourly[7].id] == .cheap)  // 700 ≤ P33 = 759
    #expect(levels[hourly[8].id] == .normal)
    #expect(levels[hourly[15].id] == .normal)
    #expect(levels[hourly[16].id] == .expensive)  // 1600 ≥ P67 = 1541
    #expect(levels[hourly[23].id] == .expensive)
  }

  /// A day whose P90 − P10 is under 250 DKK/MWh is flat: every hour normal.
  @Test func aFlatDayIsAllNormal() {
    let start = apiUTC("2026-12-03T23:00:00")
    let hourly = (0..<24).map {
      PricePoint(start: start.addingTimeInterval(Double($0) * 3600), duration: 3600, area: .dk1, dkkPerMWh: 500 + Double($0) * 10)
    }
    #expect(Set(PriceMath.levels(hourly).values) == [.normal])
  }
}
