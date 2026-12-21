import Foundation
import Testing

@testable import DanishElectricityPrice

/// A Danish local time.
private func dk(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
  DanishTime.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

private func near(_ value: Double?, _ expected: Double) -> Bool {
  guard let value else { return false }
  return abs(value - expected) < 1e-9
}

/// Energinet's tariffs (40000 + 41000) and elafgift (EA-001) from `DatahubPricelist`.
@Suite struct NationalChargesDecoderTests {
  /// Live `DatahubPricelist` rows for Energinet's GLN 5790000432752 (fetched 2026-12-07): 40000, 41000 and EA-001
  /// for 2025–2027, the `P1D` rows with `ChargeOwner: null` and only `Price1`; and rows that must be dropped:
  /// EA-002 (0.008), EA-003 (-0.008), EA-004, TrEA-001 (0.008), the 41004 subscription (D01), two daily 40021 net-loss
  /// rows, plus a 40023 and an EA-007 row shaped like their live siblings.
  func fixture() throws -> Data {
    let url = try #require(
      Bundle.module.url(forResource: "datahub-energinet", withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
  }

  @Test func addsTransmissionAndSystemTariffPerYear() throws {
    let charges = try DatahubPricelistDecoder.nationalCharges(from: fixture())
    let expected: [(String, String, Double)] = [
      ("2025-01-01", "2026-01-01", 0.135), ("2026-01-01", "2027-01-01", 0.115), ("2027-01-01", "2028-01-01", 0.105),
    ]
    #expect(charges.energinetTariffs.count == expected.count)
    for (schedule, (from, to, rate)) in zip(charges.energinetTariffs, expected) {
      #expect(schedule.validFrom.description == from)
      #expect(schedule.validTo?.description == to)
      #expect(near(schedule.rateExclVAT, rate), "\(from): \(schedule.rateExclVAT)")
    }
  }

  @Test func readsTheHouseholdElafgiftFromItsP1DRow() throws {
    let charges = try DatahubPricelistDecoder.nationalCharges(from: fixture())
    #expect(
      charges.electricityTax == [
        FlatRateSchedule(validFrom: LocalDate("2025-01-01")!, validTo: LocalDate("2026-01-01")!, rateExclVAT: 0.72),
        FlatRateSchedule(validFrom: LocalDate("2026-01-01")!, validTo: LocalDate("2028-01-01")!, rateExclVAT: 0.008),
      ])
  }

  @Test func endingAfterDropsPastPeriods() throws {
    let charges = try DatahubPricelistDecoder.nationalCharges(
      from: fixture(), endingAfter: LocalDate(year: 2026, month: 12, day: 7))
    #expect(charges.energinetTariffs.map(\.rateExclVAT) == [0.115, 0.105])
    #expect(charges.electricityTax.map(\.rateExclVAT) == [0.008])
  }

  @Test func rejectsEveryOtherEnerginetCode() throws {
    let all = try JSONDecoder().decode(DatahubPricelistResponse.self, from: fixture()).records
    let others = all.filter { !["40000", "41000", "EA-001"].contains($0.chargeTypeCode) }
    #expect(
      Set(others.map(\.chargeTypeCode))
        == ["EA-002", "EA-003", "EA-004", "EA-007", "TrEA-001", "41004", "40021", "40023"])
    #expect(others.contains { $0.chargeTypeCode == "EA-003" && $0.prices[0] == -0.008 })
    let charges = DatahubPricelistDecoder.nationalCharges(from: others)
    #expect(charges.energinetTariffs.isEmpty)
    #expect(charges.electricityTax.isEmpty)
    // Energinet is no grid company: the nettarif decoder ignores all its rows.
    #expect(DatahubPricelistDecoder.schedules(from: all).isEmpty)
  }

  @Test func onlyOneOfTheTwoTariffsGivesNoEnerginetTariff() throws {
    let all = try JSONDecoder().decode(DatahubPricelistResponse.self, from: fixture()).records
    let charges = DatahubPricelistDecoder.nationalCharges(from: all.filter { $0.chargeTypeCode != "41000" })
    #expect(charges.energinetTariffs.isEmpty)
    #expect(!charges.electricityTax.isEmpty)
  }
}

@Suite struct NationalChargesSnapshotTests {
  let bundled = TariffSnapshot.bundled

  @Test func bundledCopyHasTheVerifiedRates() {
    #expect(near(bundled.energinetTariffExclVAT(at: dk(2026, 12, 4, 14)), 0.115))
    #expect(near(bundled.electricityTaxExclVAT(at: dk(2026, 12, 4, 14)), 0.008))
    #expect(near(bundled.energinetTariffExclVAT(at: dk(2027, 6, 1, 12)), 0.105))
    #expect(near(bundled.electricityTaxExclVAT(at: dk(2027, 12, 31, 23)), 0.008))
    // 2028: no rate is assumed (elafgift snaps back by law); the full price falls back to spot.
    #expect(bundled.electricityTaxExclVAT(at: dk(2028, 1, 1, 0)) == nil)
    #expect(bundled.energinetTariffExclVAT(at: dk(2028, 1, 1, 0)) == nil)
  }

  @Test func newYearMidnightSwitchesEnerginetsTariffInDanishTime() {
    let lastHour = dk(2026, 12, 31, 23, 45)
    let firstHour = dk(2027, 1, 1, 0, 0)
    #expect(near(bundled.energinetTariffExclVAT(at: lastHour), 0.043 + 0.072))
    #expect(near(bundled.energinetTariffExclVAT(at: firstHour), 0.056 + 0.049))
    #expect(near(bundled.electricityTaxExclVAT(at: lastHour), 0.008))
    #expect(near(bundled.electricityTaxExclVAT(at: firstHour), 0.008))
  }

  @Test func bundledNationalChargesMatchTheDecoderOnLiveRows() throws {
    let url = try #require(
      Bundle.module.url(forResource: "datahub-energinet", withExtension: "json", subdirectory: "Fixtures"))
    let charges = try DatahubPricelistDecoder.nationalCharges(
      from: Data(contentsOf: url), endingAfter: LocalDate(year: 2026, month: 12, day: 6))
    #expect(bundled.energinetTariffs == charges.energinetTariffs)
    #expect(bundled.electricityTax == charges.electricityTax)
  }

  /// A snapshot with national charges decodes its own rates and they win over the bundled ones.
  @Test func snapshotWithNationalChargesUsesItsOwnRates() throws {
    let json = #"""
      {"schemaVersion":1,"source":"x","fetchedAt":"2027-12-20T05:00:00Z","schedulesByGLN":{},
       "energinetTariffs":[{"validFrom":"2028-01-01","validTo":"2029-01-01","rateExclVAT":0.2}],
       "electricityTax":[{"validFrom":"2028-01-01","rateExclVAT":0.72}]}
      """#
    let snapshot = try JSONDecoder().decode(TariffSnapshot.self, from: Data(json.utf8))
    #expect(snapshot.electricityTax?.first?.validTo == nil)
    #expect(near(snapshot.energinetTariffExclVAT(at: dk(2028, 1, 1, 0)), 0.2))
    #expect(near(snapshot.electricityTaxExclVAT(at: dk(2028, 3, 1, 12)), 0.72))
    #expect(snapshot.energinetTariffExclVAT(at: dk(2027, 12, 31, 23)) == nil)
    #expect(try JSONDecoder().decode(TariffSnapshot.self, from: JSONEncoder().encode(snapshot)) == snapshot)
  }

  @Test func latestStartWinsWhenPeriodsOverlap() {
    let schedules = [
      FlatRateSchedule(validFrom: LocalDate("2026-01-01")!, validTo: nil, rateExclVAT: 0.1),
      FlatRateSchedule(validFrom: LocalDate("2026-07-01")!, validTo: LocalDate("2026-08-01")!, rateExclVAT: 0.2),
    ]
    #expect(schedules.rateExclVAT(at: dk(2026, 6, 30, 23)) == 0.1)
    #expect(schedules.rateExclVAT(at: dk(2026, 7, 1, 0)) == 0.2)
    #expect(schedules.rateExclVAT(at: dk(2026, 8, 1, 0)) == 0.1)
    #expect(schedules.rateExclVAT(at: dk(2025, 12, 31, 23)) == nil)
  }
}
