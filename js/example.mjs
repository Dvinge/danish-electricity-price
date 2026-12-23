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
