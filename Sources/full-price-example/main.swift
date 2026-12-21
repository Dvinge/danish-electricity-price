import DanishElectricityPrice
import Foundation

let radius = GridCompany.company(gln: "5790000705689")!  // Radius Elnet, Copenhagen (DK2)
let start = DanishTime.calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 17))!
let spot = PricePoint(start: start, duration: 3600, area: .dk2, dkkPerMWh: 1_250)  // from DayAheadPrices
let price = GridCharges(company: radius).fullPrice(of: spot, includeVAT: true)!
print(String(format: "%.2f kr/kWh incl. VAT", price.total))
print(String(format: "spot %.2f, grid %.2f, Energinet %.2f, tax %.3f, VAT %.2f", price.spotExclVAT,
  price.gridTariffExclVAT, price.energinetTariffsExclVAT, price.electricityTaxExclVAT, price.vat))
