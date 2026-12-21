import DanishElectricityPrice
import Foundation

// Builds Sources/DanishElectricityPrice/Resources/grid-tariffs-snapshot.json from a raw DatahubPricelist response,
// using the same decoder and allowlist as the package (the curated grid companies plus Energinet's 40000, 41000 and
// EA-001). No network: fetch the input yourself (see README.md).
//
//   swift run tariff-snapshot <pricelist.json> <keep-from yyyy-MM-dd> > snapshot.json

let args = CommandLine.arguments
guard args.count == 3, let keepFrom = LocalDate(args[2]) else {
  FileHandle.standardError.write(Data("usage: tariff-snapshot <pricelist.json> <keep-from yyyy-MM-dd>\n".utf8))
  exit(2)
}
let data = try Data(contentsOf: URL(fileURLWithPath: args[1]))
let schedules = try DatahubPricelistDecoder.schedules(from: data, endingAfter: keepFrom)
let missing = GridCompany.all.filter { schedules[$0.gln] == nil }.map(\.name)
guard missing.isEmpty else {
  FileHandle.standardError.write(Data("no tariff rows for: \(missing.joined(separator: ", "))\n".utf8))
  exit(1)
}
let national = try DatahubPricelistDecoder.nationalCharges(from: data, endingAfter: keepFrom)
let today = Date()
guard national.energinetTariffs.rateExclVAT(at: today) != nil, national.electricityTax.rateExclVAT(at: today) != nil
else {
  FileHandle.standardError.write(Data("no Energinet tariff or elafgift (EA-001) covering today\n".utf8))
  exit(1)
}
let formatter = ISO8601DateFormatter()
let snapshot = TariffSnapshot(
  fetchedAt: formatter.string(from: today), schedulesByGLN: schedules, energinetTariffs: national.energinetTariffs,
  electricityTax: national.electricityTax)
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
FileHandle.standardOutput.write(try encoder.encode(snapshot))
FileHandle.standardOutput.write(Data("\n".utf8))
