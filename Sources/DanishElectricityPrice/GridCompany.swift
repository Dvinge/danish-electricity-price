import Foundation

/// A Danish grid company (netselskab) and the `DatahubPricelist` row that holds its household tariff
/// (nettarif C). The list is curated: only these `(gln, chargeTypeCode)` pairs are ever read from Energinet.
///
/// 32 companies cover Denmark's active grid areas; N1 and Konstant own several GLNs with identical C tariffs and
/// appear once, under their primary GLN. No company spans both price areas. Forsyning Elnet charges a lokal and a
/// regional nettarif C (two codes, added; its C-kunde tariff sheets 2026 and 2027).
/// `regionSummary` and `searchKeywords` are in Danish.
public struct GridCompany: Codable, Sendable, Equatable, Hashable, Identifiable {
  public let gln: String
  /// Full name, e.g. "Radius Elnet".
  public let name: String
  /// Short label for titles and the price breakdown, e.g. "Radius".
  public let shortName: String
  public let area: PriceArea
  /// The company's nettarif C charge type code(s) in `DatahubPricelist`. Several codes are paid together and added.
  public let chargeTypeCodes: [String]
  /// Danish subtitle for the picker: where the company supplies.
  public let regionSummary: String
  /// Towns, regions and former or merged names people may search for.
  public let searchKeywords: [String]
  /// One of the 8 largest companies (together most Danish households).
  public let isTopTier: Bool

  public var id: String { gln }

  public init(
    gln: String, name: String, shortName: String, area: PriceArea, chargeTypeCodes: [String],
    regionSummary: String, searchKeywords: [String], isTopTier: Bool = false
  ) {
    self.gln = gln
    self.name = name
    self.shortName = shortName
    self.area = area
    self.chargeTypeCodes = chargeTypeCodes
    self.regionSummary = regionSummary
    self.searchKeywords = searchKeywords
    self.isTopTier = isTopTier
  }

  public static func company(gln: String) -> GridCompany? { all.first { $0.gln == gln } }

  /// The 8 largest companies, largest first.
  public static var topTier: [GridCompany] { all.filter(\.isTopTier) }

  /// Companies matching `query` in any name, the region, the area or a keyword; case- and accent-insensitive
  /// ("aarhus", "ENERGI FYN", "Tasinge" for "Tåsinge"). Every word must match. Empty query → `all`.
  public static func search(_ query: String) -> [GridCompany] {
    let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
    guard !terms.isEmpty else { return all }
    let locale = Locale(identifier: "da_DK")
    return all.filter { company in
      let fields =
        [company.name, company.shortName, company.regionSummary, company.area.rawValue, company.area.danishName]
        + company.searchKeywords
      return terms.allSatisfy { term in
        fields.contains { $0.range(of: term, options: [.caseInsensitive, .diacriticInsensitive], locale: locale) != nil }
      }
    }
  }

  // swift-format-ignore
  public static let all: [GridCompany] = [
    // Top 8, largest first.
    GridCompany(
      gln: "5790000705689", name: "Radius Elnet", shortName: "Radius", area: .dk2, chargeTypeCodes: ["DT_C_01"],
      regionSummary: "Hovedstaden, Nordsjælland og dele af Midtsjælland",
      searchKeywords: ["København", "Frederiksberg", "Roskilde", "Hillerød", "Helsingør", "Lyngby", "Gentofte", "Amager", "Ørsted", "DONG"],
      isTopTier: true),
    GridCompany(
      gln: "5790001089030", name: "N1", shortName: "N1", area: .dk1, chargeTypeCodes: ["CD"],
      regionSummary: "Det meste af Jylland",
      searchKeywords: ["Aalborg", "Esbjerg", "Randers", "Viborg", "Herning", "Silkeborg", "Sønderborg", "Aabenraa", "Horsens", "Vejle", "Varde", "Billund", "Ærø", "Vildbjerg", "Norlys", "Eniig", "Syd Energi"],
      isTopTier: true),
    GridCompany(
      gln: "5790000705184", name: "Cerius", shortName: "Cerius", area: .dk2, chargeTypeCodes: ["30TR_C_ET"],
      regionSummary: "Midt-, Nordvest- og Sydsjælland, Lolland-Falster og Møn",
      searchKeywords: ["Næstved", "Køge", "Roskilde", "Holbæk", "Kalundborg", "Slagelse", "Ringsted", "Nakskov", "Nykøbing F", "SEAS-NVE", "NKE", "Andel"],
      isTopTier: true),
    GridCompany(
      gln: "5790000704842", name: "Konstant", shortName: "Konstant", area: .dk1, chargeTypeCodes: ["C_FBTNTR_B"],
      regionSummary: "Østjylland: Aarhus, Djursland og Horsens-egnen",
      searchKeywords: ["Aarhus", "Horsens", "Vejle", "Samsø", "Grenaa", "Ebeltoft", "NRGi"],
      isTopTier: true),
    GridCompany(
      gln: "5790000610976", name: "Vores Elnet", shortName: "Vores Elnet", area: .dk1, chargeTypeCodes: ["TNT1009"],
      regionSummary: "Fyn og omliggende øer",
      searchKeywords: ["Odense", "Nyborg", "Assens", "Faaborg", "Bogense", "Svendborg", "Gislev", "Energi Fyn"],
      isTopTier: true),
    GridCompany(
      gln: "5790000392261", name: "TREFOR El-net", shortName: "TREFOR El-net", area: .dk1, chargeTypeCodes: ["C"],
      regionSummary: "Trekantområdet",
      searchKeywords: ["Kolding", "Vejle", "Fredericia", "Middelfart", "Vejen", "Ewii"],
      isTopTier: true),
    GridCompany(
      gln: "5790000610099", name: "Dinel", shortName: "Dinel", area: .dk1, chargeTypeCodes: ["TCL<100_02"],
      regionSummary: "Østjylland: vest og syd for Aarhus, Odder, Skanderborg og Favrskov",
      searchKeywords: ["Aarhus", "Odder", "Skanderborg", "Favrskov", "AURA"],
      isTopTier: true),
    GridCompany(
      gln: "5790000610877", name: "Nord Energi Net", shortName: "Nord Energi", area: .dk1, chargeTypeCodes: ["TAC"],
      regionSummary: "Vendsyssel i Nordjylland",
      searchKeywords: ["Aalborg", "Hjørring", "Brønderslev", "Frederikshavn", "Skagen", "Løkken"],
      isTopTier: true),

    // The rest.
    GridCompany(
      gln: "5790000681358", name: "Netselskabet Elværk", shortName: "Elværk", area: .dk1, chargeTypeCodes: ["5NCFF"],
      regionSummary: "Thy og Mors", searchKeywords: ["Thisted", "Nykøbing Mors", "Thy-Mors Energi Elnet"]),
    GridCompany(
      gln: "5790000392551", name: "FLOW Elnet", shortName: "FLOW Elnet", area: .dk1, chargeTypeCodes: ["FE1 NT-01"],
      regionSummary: "Sydfyn og Svendborg", searchKeywords: ["Svendborg", "Tåsinge", "SEF Net"]),
    GridCompany(
      gln: "5790000395620", name: "NOE Net", shortName: "NOE Net", area: .dk1, chargeTypeCodes: ["30030"],
      regionSummary: "Nordvestjylland", searchKeywords: ["Holstebro", "Lemvig", "Struer", "Ulfborg"]),
    GridCompany(
      gln: "5790000681327", name: "RAH Net", shortName: "RAH Net", area: .dk1, chargeTypeCodes: ["RAH-C"],
      regionSummary: "Ringkøbing-Skjern", searchKeywords: ["Ringkøbing", "Skjern", "Videbæk", "Billund", "Videbæk Elnet"]),
    GridCompany(
      gln: "5790000706686", name: "TREFOR El-net Øst", shortName: "TREFOR El-net Øst", area: .dk2,
      chargeTypeCodes: ["46"], regionSummary: "Bornholm", searchKeywords: ["Rønne", "Nexø", "Bornholm", "Østkraft"]),
    GridCompany(
      gln: "5790001100520", name: "Elnet Midt", shortName: "Elnet Midt", area: .dk1, chargeTypeCodes: ["T3001"],
      regionSummary: "Viborg by, Hald Ege og Overlund", searchKeywords: ["Viborg", "Energi Viborg"]),
    GridCompany(
      gln: "5790001095277", name: "Elinord", shortName: "Elinord", area: .dk1, chargeTypeCodes: ["43300"],
      regionSummary: "Frederikshavn by, Sæby, Strandby og Elling", searchKeywords: ["Frederikshavn", "Sæby", "Forsyning"]),
    GridCompany(
      gln: "5790001090111", name: "L-Net", shortName: "L-Net", area: .dk1, chargeTypeCodes: ["3000"],
      regionSummary: "Holstebro by", searchKeywords: ["Holstebro", "Vestforsyning"]),
    GridCompany(
      gln: "5790000836239", name: "Elektrus", shortName: "Elektrus", area: .dk2, chargeTypeCodes: ["6000091"],
      regionSummary: "Dele af Helsingør by", searchKeywords: ["Helsingør", "3000", "Forsyning Helsingør"]),
    GridCompany(
      gln: "5790001089375", name: "Zeanet", shortName: "Zeanet", area: .dk2, chargeTypeCodes: ["43110"],
      regionSummary: "Korsør, Halsskov og dele af Slagelse by", searchKeywords: ["Korsør", "Slagelse", "SK Forsyning"]),
    GridCompany(
      gln: "5790001088217", name: "Veksel", shortName: "Veksel", area: .dk1, chargeTypeCodes: ["NT-01"],
      regionSummary: "Langeland, Siø og Strynø", searchKeywords: ["Langeland", "Rudkøbing"]),
    GridCompany(
      gln: "5790000836727", name: "Ravdex", shortName: "Ravdex", area: .dk1, chargeTypeCodes: ["NT-C"],
      regionSummary: "Nordøstfyn og Kerteminde", searchKeywords: ["Kerteminde", "Munkebo"]),
    GridCompany(
      gln: "5790001089023", name: "Midtfyns Elforsyning", shortName: "Midtfyns Elforsyning", area: .dk1,
      chargeTypeCodes: ["TNT15000"], regionSummary: "Midtfyn", searchKeywords: ["Ringe", "Årslev"]),
    GridCompany(
      gln: "5790001088309", name: "Forsyning Elnet", shortName: "Forsyning Elnet", area: .dk1,
      chargeTypeCodes: ["STR-NT-03", "STR-NT-02"], regionSummary: "Struer by", searchKeywords: ["Struer"]),
    GridCompany(
      gln: "5790000682102", name: "Ikast El Net", shortName: "Ikast El Net", area: .dk1, chargeTypeCodes: ["IEV-NT-01"],
      regionSummary: "Ikast by", searchKeywords: ["Ikast"]),
    GridCompany(
      gln: "5790000681105", name: "Grindsted Elnet", shortName: "Grindsted Elnet", area: .dk1,
      chargeTypeCodes: ["GEV-NT-01"], regionSummary: "Grindsted by", searchKeywords: ["Grindsted"]),
    GridCompany(
      gln: "5790001095239", name: "Kimbrer Elnet", shortName: "Kimbrer Elnet", area: .dk1, chargeTypeCodes: ["C-Tarif"],
      regionSummary: "Aars og Hornum", searchKeywords: ["Aars", "Vesthimmerland"]),
    GridCompany(
      gln: "5790001090166", name: "Hammel Elforsyning Net", shortName: "Hammel Elforsyning Net", area: .dk1,
      chargeTypeCodes: ["C-Tarif"], regionSummary: "Hammel", searchKeywords: ["Hammel", "Favrskov"]),
    GridCompany(
      gln: "5790000706419", name: "Tarm Elværk Net", shortName: "Tarm Elværk Net", area: .dk1,
      chargeTypeCodes: ["TEV-NT-01T"], regionSummary: "Tarm", searchKeywords: ["Tarm"]),
    GridCompany(
      gln: "5790000610839", name: "Hurup Elværk Net", shortName: "Hurup Elværk Net", area: .dk1,
      chargeTypeCodes: ["HEV-NT-01T"], regionSummary: "Hurup Thy", searchKeywords: ["Hurup", "Thy"]),
    GridCompany(
      gln: "5790001095444", name: "Sunds Net", shortName: "Sunds Net", area: .dk1, chargeTypeCodes: ["SEF-NT-05"],
      regionSummary: "Sunds", searchKeywords: ["Sunds", "Herning"]),
    GridCompany(
      gln: "5790001095451", name: "Aal El-Net", shortName: "Aal El-Net", area: .dk1, chargeTypeCodes: ["AAL-NT-05"],
      regionSummary: "Oksbøl, Vrøgum og Bordrup", searchKeywords: ["Oksbøl", "Varde Kommune"]),
    GridCompany(
      gln: "5790001103460", name: "Læsø Elnet", shortName: "Læsø Elnet", area: .dk1, chargeTypeCodes: ["43100"],
      regionSummary: "Læsø", searchKeywords: ["Læsø", "Byrum", "Vesterø", "Østerby"]),
    GridCompany(
      gln: "5790001095376", name: "Hjerting Transformatorforening", shortName: "Hjerting", area: .dk1,
      chargeTypeCodes: ["C-Tarif"], regionSummary: "Hjerting", searchKeywords: ["Hjerting", "Esbjerg"]),
  ]
}
