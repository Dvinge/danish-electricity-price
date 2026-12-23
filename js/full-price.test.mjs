// Expected values are the hand-computed ones in Tests/DanishElectricityPriceTests/FullPriceTests.swift, on the same
// bundled tariffs, so the Swift and the JavaScript calculation cannot drift apart.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { fullPrice, danishTime, periodOn } from './full-price.mjs';

const read = path => readFileSync(new URL(path, import.meta.url), 'utf8');
const tariffs = JSON.parse(read('../Sources/DanishElectricityPrice/Resources/grid-tariffs-snapshot.json'));
const N1 = '5790001089030', RADIUS = '5790000705689';
const near = (actual, expected, msg) => assert.ok(Math.abs(actual - expected) < 1e-9, `${msg}: ${actual} ≠ ${expected}`);
const at = hour => `2026-12-04T${String(hour).padStart(2, '0')}:00:00+01:00`;

// [Danish hour, spot, grid tariff, total incl. VAT] in kr/kWh; the hours are the edges of the night, day and peak bands.
const DK1 = [[3, 0.53, 0.087854, 0.9260675], [5, 0.55, 0.087854, 0.9510675], [6, 0.56, 0.263563, 1.18320375],
  [14, 0.64, 0.263563, 1.28320375], [16, 0.66, 0.263563, 1.30820375], [17, 0.67, 0.79069, 1.9796125],
  [20, 0.70, 0.79069, 2.0171125], [21, 0.71, 0.263563, 1.37070375]];
const DK2 = [[3, 0.83, 0.106175, 1.32396875], [5, 0.85, 0.106175, 1.34896875], [6, 0.86, 0.318524, 1.626905],
  [14, 0.94, 0.318524, 1.726905], [16, 0.96, 0.318524, 1.751905], [17, 0.97, 0.955573, 2.56071625],
  [20, 1.00, 0.955573, 2.59821625], [21, 1.01, 0.318524, 1.814405]];

test('full price in every tariff band, N1 (DK1) and Radius (DK2)', () => {
  for (const [gln, rows] of [[N1, DK1], [RADIUS, DK2]]) for (const [hour, spot, grid, total] of rows) {
    const p = fullPrice({ tariffs, gln, start: at(hour), spotDKKPerMWh: spot * 1000 });
    near(p.spotExclVAT, spot, `${gln} ${hour} spot`);
    near(p.gridTariffExclVAT, grid, `${gln} ${hour} grid`);
    near(p.energinetTariffsExclVAT, 0.115, `${gln} ${hour} Energinet`);
    near(p.electricityTaxExclVAT, 0.008, `${gln} ${hour} tax`);
    near(p.vat, (spot + grid + 0.123) * 0.25, `${gln} ${hour} VAT`);
    near(p.total, total, `${gln} ${hour} total`);
  }
});

test('a real quarter, a markup before VAT and a negative spot price', () => {
  const radius = o => fullPrice({ tariffs, gln: RADIUS, start: at(14), ...o });
  near(radius({ spotDKKPerMWh: 4241.844901 }).total, 5.85421112625, 'quarter');
  near(radius({ spotDKKPerMWh: 1000, markupExclVAT: 0.04 }).total, (1 + 0.318524 + 0.123 + 0.04) * 1.25, 'markup');
  near(radius({ spotDKKPerMWh: -100 }).total, (-0.1 + 0.318524 + 0.123) * 1.25, 'negative');
});

test('the rounded amounts add up to the rounded total, each within 0.01 øre', () => {
  for (const gln of Object.keys(tariffs.schedulesByGLN)) for (let i = 0; i < 24; i++) {
    const p = fullPrice({ tariffs, gln, start: at(i), spotDKKPerMWh: i * 137.123456 - 400, markupExclVAT: i / 700 });
    const { total, ...parts } = p.ore, cents = v => Math.round(v * 100);
    assert.equal(Object.values(parts).reduce((s, v) => s + cents(v), 0), cents(total), `${gln} ${i}`);
    for (const k of Object.keys(p.ore)) assert.ok(Math.abs(p.ore[k] - p[k] * 100) <= 0.01 + 1e-9, `${gln} ${i} ${k}`);
  }
});

test('New Year at midnight Danish time switches the tariff period and Energinet’s rate', () => {
  const total = start => fullPrice({ tariffs, gln: RADIUS, start, spotDKKPerMWh: 1000 }).total;
  near(total('2026-12-31T22:00:00Z'), 1.801905, '31 Dec 23:00');   // (1 + 0.318524 + 0.115 + 0.008) × 1.25
  near(total('2026-12-31T23:00:00Z'), 1.53616625, '1 Jan 00:00');   // (1 + 0.115933 + 0.105 + 0.008) × 1.25
});

test('Danish clock hours when the clocks change', () => {
  assert.deepEqual(['2026-03-29T00:30:00Z', '2026-03-29T01:00:00Z'].map(t => danishTime(t).hour), [1, 3]);
  assert.deepEqual(['2026-10-25T00:00:00Z', '2026-10-25T01:00:00Z'].map(t => danishTime(t).hour), [2, 2]);
  assert.deepEqual(danishTime('2026-12-03T23:00:00Z'), { date: '2026-12-04', hour: 0 });
});

test('null, never a total that lacks a part', () => {
  const ok = { tariffs, gln: RADIUS, start: at(14), spotDKKPerMWh: 800 };
  assert.ok(fullPrice(ok));
  assert.equal(fullPrice({ ...ok, start: '2027-06-04T00:00:00+02:00' }), null);   // Radius's table ends 4 Jun 2027
  assert.equal(fullPrice({ ...ok, gln: '0000000000000' }), null);
  for (const spotDKKPerMWh of [undefined, null, NaN]) assert.equal(fullPrice({ ...ok, spotDKKPerMWh }), null);
  for (const k of ['schedulesByGLN', 'energinetTariffs', 'electricityTax']) assert.equal(fullPrice({ ...ok, tariffs: { ...tariffs, [k]: undefined } }), null, k);
});

test('periods: validTo is exclusive or open, the latest start wins, weekday/weekend beats every day', () => {
  const a = { validFrom: '2026-01-01', validTo: '2027-01-01' }, b = { validFrom: '2026-06-01', validTo: null };
  assert.equal(periodOn([a, b], '2026-05-31'), a);
  assert.equal(periodOn([a, b], '2026-06-01'), b);
  assert.equal(periodOn([a], '2027-01-01'), null);
  const w = { validFrom: '2025-01-01', dayType: 'weekend' };
  assert.equal(periodOn([a, w], '2026-12-05'), w);   // a Saturday
  assert.equal(periodOn([a, w], '2026-12-04'), a);
});

test('the README shows js/example.mjs and what it prints', () => {
  const out = execFileSync(process.execPath, [fileURLToPath(new URL('./example.mjs', import.meta.url))], { encoding: 'utf8' });
  const readme = read('../README.md');
  assert.ok(readme.includes('```js\n' + read('./example.mjs') + '```'));
  assert.ok(readme.includes('```text\n' + out + '```'));
});
