# danish-electricity-price

The electricity price a Danish household actually pays per hour, not just the spot price. Give it a spot price from
Energinet and a grid company, and it adds the grid company's hourly tariff, Energinet's tariffs, the electricity tax
(elafgift) and 25 % VAT, for every Danish grid company.

It is the calculation behind [elgpriser.dk](https://elgpriser.dk) and the Elgpriser app. A Swift
package and one JavaScript module, both without dependencies or network code: you fetch the data, they do the
arithmetic.

## Install (Swift)

```swift
.package(url: "https://github.com/Dvinge/danish-electricity-price", from: "0.1.0")
```

and add `"DanishElectricityPrice"` to your target's dependencies. iOS 17 and macOS 14 or later, Swift 6.

## Usage (Swift)

```swift
import DanishElectricityPrice
import Foundation

let radius = GridCompany.company(gln: "5790000705689")!  // Radius Elnet, Copenhagen (DK2)
let start = DanishTime.calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 17))!
let spot = PricePoint(start: start, duration: 3600, area: .dk2, dkkPerMWh: 1_250)  // from DayAheadPrices
let price = GridCharges(company: radius).fullPrice(of: spot, includeVAT: true)!
print(String(format: "%.2f kr/kWh incl. VAT", price.total))
print(String(format: "spot %.2f, grid %.2f, Energinet %.2f, tax %.3f, VAT %.2f", price.spotExclVAT,
  price.gridTariffExclVAT, price.energinetTariffsExclVAT, price.electricityTaxExclVAT, price.vat))
```

This prints:

```text
2.91 kr/kWh incl. VAT
spot 1.25, grid 0.96, Energinet 0.12, tax 0.008, VAT 0.58
```

The example is `Sources/full-price-example/main.swift`; `swift run full-price-example` runs it.

## JavaScript

The same calculation is one ES module, [`js/full-price.mjs`](js/full-price.mjs), for Node, browsers and edge workers.
Copy the file into your project; it is what elgpriser.dk runs.

```js
import { readFileSync } from 'node:fs';
import { fullPrice } from './full-price.mjs';

// The tariffs bundled with the Swift package; https://elgpriser.dk/api/v1/tariffs/latest.json has the same shape.
const file = '../Sources/DanishElectricityPrice/Resources/grid-tariffs-snapshot.json';
const tariffs = JSON.parse(readFileSync(new URL(file, import.meta.url), 'utf8'));

const price = fullPrice({
  tariffs,
  gln: '5790000705689',  // Radius Elnet, Copenhagen (DK2)
  start: '2026-12-04T17:00:00+01:00',
  spotDKKPerMWh: 1250,  // from DayAheadPrices
});
console.log(`${price.total.toFixed(2)} kr/kWh incl. VAT`);
console.log(price.ore);
```

This prints (`ore` is the same price in øre, rounded so that the parts add up to the total):

```text
2.91 kr/kWh incl. VAT
{
  spotExclVAT: 125,
  gridTariffExclVAT: 95.56,
  energinetTariffsExclVAT: 11.5,
  electricityTaxExclVAT: 0.8,
  markupExclVAT: 0,
  vat: 58.21,
  total: 291.07
}
```

`node js/example.mjs` runs it. `start` can be a `Date`, epoch milliseconds or an ISO time, and a 15-minute price works
the same way as an hourly one. The result also has each part unrounded in kr/kWh, with the same names as in Swift. It is
`null` when a tariff is unknown for that hour.

## What is in the number

The total is, per kWh and in kroner:

1. **Spot price**: the day-ahead price for the hour, as Energinet publishes it in DKK/MWh (divided by 1000).
2. **Grid tariff** (nettarif C): the household tariff of the chosen grid company for that Danish clock hour. Most
   companies have a cheap night, a day rate and an expensive 17–21 peak, and many change it with the season.
3. **Energinet's tariffs**: the transmission tariff (`40000`) and the system tariff (`41000`), the same everywhere.
4. **Electricity tax** (elafgift, `EA-001`, the household rate).
5. **Markup**: your retailer's markup, if you pass one (`markupExclVAT`, default 0).
6. **VAT**: 25 % on the sum of all of the above (VAT is paid on the taxes too). In Swift, pass `includeVAT: false` to
   leave it out.

Not in it: fixed monthly subscriptions (grid company and retailer), and reduced tax rates for electric heating.

## What else is in the Swift package

- `DayAheadPrices.points(from:)`: decodes a raw `DayAheadPrices` response into `PricePoint`s (15-minute
  resolution), dropping duplicate and implausible rows.
- `PriceMath.hourlyAverages`: 15-minute prices to whole hours, safe on the 23- and 25-hour days when the clocks
  change.
- `PriceMath.cheapestWindow(hours:in:notBefore:)`: the cheapest run of consecutive hours.
- `PriceMath.levels`: cheap / normal / expensive for each hour relative to its Danish day.
- `GridCharges.applying(to:markupExclVAT:)`: a whole series of spot prices as full prices, all or nothing (nil if
  any hour lacks a tariff), so you can find the cheapest hours on the price you actually pay.
- `GridCompany.all`: the 32 grid companies that cover Denmark's grid areas, with their GLN, price area (DK1/DK2),
  tariff codes and a Danish search (`GridCompany.search("aarhus")`).
- `TariffSnapshot.bundled`: the tariffs, Energinet's tariffs and the electricity tax, bundled as JSON so it works
  offline. `DatahubPricelistDecoder` turns a raw `DatahubPricelist` response into a new snapshot.
- `DanishTime`: Danish calendar days in `Europe/Copenhagen`, whatever the device's time zone.

All times are `Date`s; days and clock hours are Danish local time.

## Data sources

| Data | Source | Licence |
|---|---|---|
| Spot prices | Energinet, Energi Data Service, dataset [DayAheadPrices](https://www.energidataservice.dk/tso-electricity/DayAheadPrices) | [Energinet's terms](https://www.energidataservice.dk/terms-and-conditions); not CC BY 4.0 |
| Grid tariffs, Energinet's tariffs, electricity tax | Energinet, Energi Data Service, dataset [DatahubPricelist](https://www.energidataservice.dk/tso-electricity/DatahubPricelist) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |

Contains tariff data from Energinet (Energi Data Service), CC BY 4.0. The package bundles no spot prices, only the
tariffs; the few spot prices in this repository are test fixtures. Energinet's terms exclude the spot prices from
CC BY 4.0, so read them before you use spot prices commercially.

The API is free and needs no key, but it rate-limits: cache what you fetch, and don't poll it.

## Refreshing the tariff snapshot

Grid companies change their tariffs a few times a year (often on 1 January, 1 April and 1 October). The bundled
snapshot was read on 6 December 2026. To make a new one (one request):

```sh
F=$(python3 -c 'import json,re,urllib.parse; g=sorted(set(re.findall(r"gln: \"(\d+)\"", open("Sources/DanishElectricityPrice/GridCompany.swift").read())) | {"5790000432752"}); print(urllib.parse.quote(json.dumps({"GLN_Number": g, "ChargeType": ["D03"]})))')
curl -s -o /tmp/pricelist.json "https://api.energidataservice.dk/dataset/DatahubPricelist?filter=$F&limit=0"
swift run tariff-snapshot /tmp/pricelist.json 2026-11-01 \
  > Sources/DanishElectricityPrice/Resources/grid-tariffs-snapshot.json
```

The second argument is the first day to keep: periods that ended before it are dropped. The tool refuses to write a
snapshot that misses a grid company, Energinet's tariffs or the electricity tax for today. To use your own copy at run
time, decode it with `JSONDecoder` and pass it to `GridCharges(company:snapshot:)`.

## Tests

```sh
swift test
node --test js/*.test.mjs
```

The tests pin hand-computed full prices for every tariff band in DK1 and DK2, the switch at New Year's midnight, the
23- and 25-hour days, the decoder on real `DayAheadPrices` and `DatahubPricelist` rows, and the cheapest window
against a brute-force search. The JavaScript tests use the same tariffs and the same hand-computed prices.

## License

MIT. See [LICENSE](LICENSE).
