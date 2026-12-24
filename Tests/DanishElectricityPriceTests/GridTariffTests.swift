import Foundation
import Testing

@testable import DanishElectricityPrice

/// A Danish local time.
private func dk(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
  DanishTime.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

private func utc(_ string: String) -> Date { ISO8601DateFormatter().date(from: string)! }

private let radius = "5790000705689"
private let n1 = "5790001089030"
private let trefor = "5790000392261"
private let aal = "5790001095451"
private let elinord = "5790001095277"
private let laesoe = "5790001103460"
private let forsyning = "5790001088309"

/// Rates are published with up to 6 decimals; the brief quotes 4.
private func near(_ value: Double?, _ expected: Double, tolerance: Double = 0.00005) -> Bool {
  guard let value else { return false }
  return abs(value - expected) <= tolerance
}

@Suite struct GridCompanyTests {
  @Test func registryHas32CompaniesInTheRightAreas() {
    let all = GridCompany.all
    #expect(all.count == 32)
    #expect(GridCompany.topTier.count == 8)
    #expect(Set(all.map(\.gln)).count == 32)
    #expect(all.filter { $0.area == .dk2 }.count == 5)
    #expect(all.filter { $0.area == .dk1 }.count == 27)
    #expect(GridCompany.company(gln: "5790001088217")?.area == .dk1)  // Veksel
    #expect(GridCompany.company(gln: trefor)?.area == .dk1)
    #expect(GridCompany.company(gln: "5790000706686")?.area == .dk2)  // TREFOR El-net Øst
    #expect(GridCompany.topTier.map(\.shortName).prefix(3) == ["Radius", "N1", "Cerius"])
    #expect(GridCompany.company(gln: "5799994000107") == nil)
    #expect(all.allSatisfy { !$0.chargeTypeCodes.isEmpty && !$0.regionSummary.isEmpty })
  }

  @Test(arguments: [
    ("Energi Fyn", ["Vores Elnet"]),
    ("SEAS-NVE", ["Cerius"]),
    ("Nakskov", ["Cerius"]),
    ("Thy-Mors", ["Netselskabet Elværk"]),
    ("Bornholm", ["TREFOR El-net Øst"]),
    ("København", ["Radius Elnet"]),
    ("Aarhus", ["Konstant", "Dinel"]),
    ("  aarhus  ", ["Konstant", "Dinel"]),
    ("tasinge", ["FLOW Elnet"]),
    // Split cities list both the local utility and the surrounding company.
    ("Helsingør", ["Radius Elnet", "Elektrus"]),
    ("Viborg", ["N1", "Elnet Midt"]),
  ])
  func searchFindsTownsAndFormerNames(query: String, names: [String]) {
    #expect(GridCompany.search(query).map(\.name) == names)
  }

  /// Towns and islands whose grid company is easy to get wrong, and cities split between several.
  @Test(arguments: [
    ("Samsø", ["Konstant"]),
    ("Ærø", ["N1"]),
    ("Gislev", ["Vores Elnet"]),
    ("Varde", ["N1", "Aal El-Net"]),
    ("Billund", ["N1", "RAH Net"]),
    ("Roskilde", ["Radius Elnet", "Cerius"]),
    ("Svendborg", ["Vores Elnet", "FLOW Elnet"]),
    ("Horsens", ["N1", "Konstant"]),
    ("Vejle", ["N1", "Konstant", "TREFOR El-net"]),
    ("Aalborg", ["N1", "Nord Energi Net"]),
  ])
  func searchFindsEveryCompanyInATown(query: String, names: [String]) {
    #expect(GridCompany.search(query).map(\.name) == names)
  }

  @Test func emptySearchListsEveryone() {
    #expect(GridCompany.search("").count == 32)
    #expect(GridCompany.search("   ").count == 32)
    #expect(GridCompany.search("Østdanmark").count == 5)
    #expect(GridCompany.search("zzz").isEmpty)
  }

  @Test func nordEnergiNetSaysVendsysselInNordjylland() {
    let nordEnergi = GridCompany.all.first { $0.name == "Nord Energi Net" }
    #expect(nordEnergi?.regionSummary == "Vendsyssel i Nordjylland")
    #expect(GridCompany.search("Nordjylland").map(\.name).contains("Nord Energi Net"))
  }
}

@Suite struct TariffSnapshotTests {
  let snapshot = TariffSnapshot.bundled

  @Test func bundledSnapshotCoversEveryCompanyOverNewYear() {
    #expect(snapshot.schemaVersion == 1)
    #expect(snapshot.source == "Kilde: Energinet (www.energidataservice.dk)")
    #expect(Set(snapshot.schedulesByGLN.keys) == Set(GridCompany.all.map(\.gln)))
    for company in GridCompany.all {
      for date in [dk(2026, 12, 4, 12), dk(2027, 1, 1, 0), dk(2027, 1, 31, 23)] {
        #expect(snapshot.rateExclVAT(for: company.gln, at: date) != nil, "\(company.name) at \(date)")
      }
    }
  }

  @Test func everyBundledScheduleIsPlausible() {
    for (gln, schedules) in snapshot.schedulesByGLN {
      for schedule in schedules {
        #expect(schedule.hourlyExclVAT.count == 24)
        #expect(schedule.hourlyExclVAT.allSatisfy { (0...5).contains($0) }, "\(gln)")
        if let validTo = schedule.validTo { #expect(schedule.validFrom < validTo) }
      }
    }
  }

  @Test func unknownCompanyOrUncoveredDayHasNoRate() {
    #expect(snapshot.rateExclVAT(for: "5799994000107", at: dk(2026, 12, 4, 12)) == nil)
    #expect(snapshot.rateExclVAT(for: radius, at: dk(2020, 1, 1, 12)) == nil)
  }

  @Test func radiusAndN1RollOverAtDanishMidnight() {
    #expect(near(snapshot.rateExclVAT(for: radius, at: dk(2026, 12, 31, 23)), 0.3185))
    #expect(near(snapshot.rateExclVAT(for: radius, at: dk(2027, 1, 1, 0)), 0.1159))
    #expect(near(snapshot.rateExclVAT(for: n1, at: dk(2026, 12, 31, 23)), 0.2636))
    #expect(near(snapshot.rateExclVAT(for: n1, at: dk(2027, 1, 1, 0)), 0.0983))
    // 23:59:59 is still the old year, in Danish time whatever the device's zone.
    let lastSecond = dk(2027, 1, 1, 0).addingTimeInterval(-1)
    #expect(near(snapshot.rateExclVAT(for: radius, at: lastSecond), 0.3185))
  }

  @Test func treforMovesTheNightBandIn2027() {
    for hour in 0...2 { #expect(snapshot.rateExclVAT(for: trefor, at: dk(2027, 1, 1, hour)) == 0.1998) }
    for hour in 3...5 { #expect(snapshot.rateExclVAT(for: trefor, at: dk(2027, 1, 1, hour)) == 0.0666) }
    for hour in 17...20 { #expect(snapshot.rateExclVAT(for: trefor, at: dk(2027, 1, 1, hour)) == 0.5994) }
    #expect(snapshot.rateExclVAT(for: trefor, at: dk(2027, 1, 1, 21)) == 0.1998)
    #expect(snapshot.rateExclVAT(for: trefor, at: dk(2026, 12, 4, 0)) == 0.0429)
  }

  /// Aal publishes a row per run of working days or weekend/holiday days, not a weekday rule.
  @Test func aalHasWeekdayWeekendAndHolidayRates() {
    #expect(near(snapshot.rateExclVAT(for: aal, at: dk(2026, 12, 4, 12)), 0.2325))  // Friday
    #expect(near(snapshot.rateExclVAT(for: aal, at: dk(2026, 12, 5, 12)), 0.1163))  // Saturday
    #expect(near(snapshot.rateExclVAT(for: aal, at: dk(2026, 12, 24, 12)), 0.1163))  // Christmas Eve, a Thursday
    #expect(near(snapshot.rateExclVAT(for: aal, at: dk(2027, 1, 1, 17)), 0.2008))
    #expect(near(snapshot.rateExclVAT(for: aal, at: dk(2027, 1, 1, 12)), 0.0669))
  }

  /// Forsyning Elnet's C-kunde sheets: lokal 31,07 + regional 3,75 øre in 2026, 4,71 + 2,09 øre in 2027.
  @Test func forsyningElnetIncludesTheRegionalNettarif() {
    #expect(near(snapshot.rateExclVAT(for: forsyning, at: dk(2026, 12, 4, 18)), 0.3482))
    #expect(near(snapshot.rateExclVAT(for: forsyning, at: dk(2027, 1, 1, 18)), 0.0680))
  }

  @Test func flatTariffsAreTheSameAllDay() {
    for hour in [0, 7, 18, 23] {
      #expect(snapshot.rateExclVAT(for: elinord, at: dk(2026, 12, 4, hour)) == 0.1864)
      #expect(snapshot.rateExclVAT(for: laesoe, at: dk(2027, 1, 1, hour)) == 0.3336)
    }
  }

  @Test func autumnRepeatedTwoOClockUsesPrice3() {
    // 25 Oct 2026: 00:00 UTC is 02:00 summer time, 01:00 UTC is 02:00 winter time.
    let first = snapshot.rateExclVAT(for: radius, at: utc("2026-10-25T00:00:00Z"))
    let second = snapshot.rateExclVAT(for: radius, at: utc("2026-10-25T01:00:00Z"))
    #expect(DanishTime.calendar.component(.hour, from: utc("2026-10-25T00:00:00Z")) == 2)
    #expect(DanishTime.calendar.component(.hour, from: utc("2026-10-25T01:00:00Z")) == 2)
    #expect(near(first, 0.1062))
    #expect(first == second)
  }

  @Test func springDayHas23HoursWithoutShift() {
    let start = dk(2027, 3, 28)
    let end = DanishTime.startOfDay(start, addingDays: 1)
    let hours = stride(from: start, to: end, by: 3600).map { $0 }
    #expect(hours.count == 23)
    #expect(hours.map { DanishTime.calendar.component(.hour, from: $0) } == [0, 1] + Array(3...23))
    let rates = hours.map { snapshot.rateExclVAT(for: radius, at: $0) }
    #expect(rates.allSatisfy { $0 != nil })
    // 03:00–05:59 still night, 06:00 day, 17:00–20:59 peak.
    #expect(near(rates[2], 0.1159))
    #expect(near(rates[5], 0.3478))
    #expect(near(rates[16], 1.0434))
    #expect(near(rates[20], 0.3478))
  }

  @Test func specificDayTypeBeatsAllDays() {
    let all = TariffSchedule(
      validFrom: LocalDate(year: 2026, month: 1, day: 1), validTo: nil, hourlyExclVAT: Array(repeating: 1, count: 24))
    let weekend = TariffSchedule(
      validFrom: LocalDate(year: 2025, month: 1, day: 1), validTo: nil, dayType: .weekend,
      hourlyExclVAT: Array(repeating: 2, count: 24))
    let snapshot = TariffSnapshot(fetchedAt: "x", schedulesByGLN: ["g": [all, weekend]])
    #expect(snapshot.rateExclVAT(for: "g", at: dk(2026, 12, 4, 12)) == 1)  // Friday
    #expect(snapshot.rateExclVAT(for: "g", at: dk(2026, 12, 5, 12)) == 2)  // Saturday
    #expect(snapshot.rateExclVAT(for: "g", at: dk(2026, 12, 6, 23)) == 2)  // Sunday
    #expect(snapshot.rateExclVAT(for: "g", at: dk(2026, 12, 7, 0)) == 1)  // Monday
  }

  @Test func scheduleJSONDefaultsToAllDaysAndRejectsShortDays() throws {
    let json = #"{"validFrom":"2027-01-01","hourlyExclVAT":[\#(Array(repeating: "0.1", count: 24).joined(separator: ","))]}"#
    let schedule = try JSONDecoder().decode(TariffSchedule.self, from: Data(json.utf8))
    #expect(schedule.dayType == .all)
    #expect(schedule.validTo == nil)
    #expect(schedule.validFrom.description == "2027-01-01")
    let short = #"{"validFrom":"2027-01-01","hourlyExclVAT":[0.1]}"#
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(TariffSchedule.self, from: Data(short.utf8)) }
  }

  @Test func bundledSnapshotRoundTrips() throws {
    let data = try JSONEncoder().encode(snapshot)
    #expect(try JSONDecoder().decode(TariffSnapshot.self, from: data) == snapshot)
  }
}

@Suite struct DatahubPricelistDecoderTests {
  /// Real `DatahubPricelist` rows (Elinord and Læsø with both colliding codes, Energinet with `ChargeOwner: null`,
  /// a Radius non-household code), plus a hand-made row for the dummy actor "Sanity" (5.0 kr/kWh, N1's code).
  func fixture() throws -> Data {
    let url = try #require(
      Bundle.module.url(forResource: "datahub-pricelist", withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
  }

  @Test func keepsOnlyTheCuratedHouseholdTariffs() throws {
    let schedules = try DatahubPricelistDecoder.schedules(from: try fixture())
    #expect(Set(schedules.keys) == [elinord, laesoe, radius])
    let elinordRows = try #require(schedules[elinord])
    #expect(elinordRows.count == 1)
    #expect(elinordRows[0].hourlyExclVAT == Array(repeating: 0.1864, count: 24))  // 43300, not 43100 (A lav)
    #expect(elinordRows[0].validFrom == LocalDate(year: 2026, month: 2, day: 1))
    #expect(elinordRows[0].validTo == LocalDate(year: 2027, month: 2, day: 1))
    let laesoeRows = try #require(schedules[laesoe])
    #expect(laesoeRows.count == 1)
    #expect(laesoeRows[0].hourlyExclVAT == Array(repeating: 0.3336, count: 24))  // 43100, not 43300 (indfødning)
    let radiusRows = try #require(schedules[radius])
    #expect(radiusRows.count == 1)
    #expect(radiusRows[0].hourlyExclVAT[17] == 0.955573)
  }

  @Test func dropsUnusableRows() throws {
    let base: [String: Any?] = [
      "GLN_Number": radius, "ChargeType": "D03", "ChargeTypeCode": "DT_C_01", "Note": "Nettarif C",
      "ValidFrom": "2027-01-01T00:00:00", "ValidTo": nil, "ChargeOwner": nil, "VATClass": "D02",
    ]
    func decode(_ prices: [Double?], _ overrides: [String: Any?] = [:]) throws -> TariffSchedule? {
      var row = base.merging(overrides) { $1 }
      for (i, p) in prices.enumerated() { row["Price\(i + 1)"] = p }
      for i in prices.count..<24 { row["Price\(i + 1)"] = nil as Double? }
      let json = try JSONSerialization.data(withJSONObject: ["records": [row.mapValues { $0 ?? NSNull() }]])
      return try DatahubPricelistDecoder.schedules(from: json)[radius]?.first
    }
    let day = Array(repeating: 0.2 as Double?, count: 24)
    #expect(try decode(day)?.validTo == nil)
    #expect(try decode([0.3])?.hourlyExclVAT == Array(repeating: 0.3, count: 24))
    #expect(try decode(Array(day.prefix(12))) == nil)  // Price13…24 missing
    #expect(try decode([-0.1] + day.dropFirst()) == nil)
    #expect(try decode([5.1]) == nil)
    #expect(try decode(day, ["ChargeType": "D02"]) == nil)
    #expect(try decode(day, ["ChargeTypeCode": "DT_C_02"]) == nil)
    #expect(try decode(day, ["ValidTo": "2027-01-01T00:00:00"]) == nil)  // empty period
    let ended = try JSONSerialization.data(withJSONObject: [
      "records": [base.merging(["ValidTo": "2026-11-01T00:00:00", "ValidFrom": "2026-10-01T00:00:00", "Price1": 0.1]) { $1 }
        .mapValues { $0 ?? NSNull() }]
    ])
    #expect(try DatahubPricelistDecoder.schedules(from: ended).count == 1)
    #expect(try DatahubPricelistDecoder.schedules(from: ended, endingAfter: LocalDate("2026-11-01")).isEmpty)
  }

  @Test func addsCodesThatAreChargedTogether() throws {
    func row(_ code: String, _ from: String, _ to: String?, _ rate: Double) -> [String: Any] {
      ["GLN_Number": forsyning, "ChargeType": "D03", "ChargeTypeCode": code, "Note": NSNull(),
       "ValidFrom": from + "T00:00:00", "ValidTo": to.map { $0 + "T00:00:00" } ?? NSNull(), "Price1": rate]
    }
    func decode(_ rows: [[String: Any]]) throws -> [TariffSchedule]? {
      try DatahubPricelistDecoder.schedules(from: JSONSerialization.data(withJSONObject: ["records": rows]))[forsyning]
    }
    let both = try #require(try decode([
      row("STR-NT-03", "2026-01-01", "2027-01-01", 0.3107), row("STR-NT-03", "2027-01-01", "2028-01-02", 0.0471),
      row("STR-NT-02", "2026-01-01", "2027-01-01", 0.0375), row("STR-NT-02", "2027-01-01", "2028-01-02", 0.0209),
      row("STR-NT-01", "2026-01-01", "2027-01-01", 4.0),
    ]))
    #expect(both.map(\.validFrom.description) == ["2026-01-01", "2027-01-01"])
    #expect(both.map { $0.validTo?.description } == ["2027-01-01", "2028-01-02"])
    #expect(both.map(\.hourlyExclVAT) == [Array(repeating: 0.3482, count: 24), Array(repeating: 0.068, count: 24)])
    // Split where either part changes; nothing where one part has no rate.
    let split = try #require(try decode([
      row("STR-NT-03", "2026-01-01", "2027-01-01", 0.30), row("STR-NT-02", "2026-06-01", "2026-12-15", 0.01),
      row("STR-NT-02", "2026-12-15", nil, 0.02),
    ]))
    #expect(split.map(\.validFrom.description) == ["2026-06-01", "2026-12-15"])
    #expect(split.map { $0.validTo?.description } == ["2026-12-15", "2027-01-01"])
    #expect(split.map { $0.hourlyExclVAT[0] } == [0.31, 0.32])
    #expect(try decode([row("STR-NT-03", "2026-01-01", nil, 0.3107)]) == nil)
  }
}
