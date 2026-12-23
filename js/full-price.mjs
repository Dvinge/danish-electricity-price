// The electricity price a Danish household pays for one hour: spot price, grid tariff, Energinet's tariffs, electricity
// tax and 25 % VAT. The same arithmetic as the Swift package in this repo. No dependencies, no network code; runs in
// Node, browsers and edge workers.

/** Danish VAT (moms), paid on everything, the taxes included. */
export const VAT = 0.25;

// Built once: constructing an Intl formatter costs far more than using it.
const CLOCK = new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/Copenhagen', hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit' });

/** The Danish calendar date ("2026-12-04") and clock hour (0–23) of a moment (Date, epoch ms or ISO time). */
export function danishTime(at) {
  const p = Object.fromEntries(CLOCK.formatToParts(new Date(at)).map(x => [x.type, x.value]));
  return { date: `${p.year}-${p.month}-${p.day}`, hour: Number(p.hour) };
}

const weekend = date => [0, 6].includes(new Date(date + 'T12:00:00Z').getUTCDay());
const oneDayType = e => e.dayType === 'weekday' || e.dayType === 'weekend';

/** Whether a period's `dayType` ("weekday", "weekend", anything else = every day) includes a Danish date. */
export const appliesOn = (e, date) => !oneDayType(e) || (e.dayType === 'weekend') === weekend(date);

/** The period that applies on a Danish date, or null. A period runs from `validFrom` up to, not including, `validTo`
 *  (null or missing: open-ended). A weekday or weekend period beats an every-day one, then the latest start wins. */
export function periodOn(periods, date) {
  return (periods ?? [])
    .filter(e => e.validFrom <= date && (e.validTo == null || date < e.validTo) && appliesOn(e, date))
    .reduce((b, e) => (!b || (oneDayType(e) !== oneDayType(b) ? oneDayType(e) : e.validFrom > b.validFrom) ? e : b), null);
}

/** Amounts in kr as øre with two decimals that add up exactly to the rounded total (largest remainder), so each one
 *  stays within 0.01 øre of its exact value. */
function roundToOre(amounts) {
  const x = amounts.map(v => Math.round(v * 1e8) / 1e4), out = x.map(Math.floor);   // hundredths of an øre, float noise off
  const total = Math.round(x.reduce((s, v) => s + v, 0));
  let missing = total - out.reduce((s, v) => s + v, 0);
  for (const i of x.map((_, i) => i).sort((i, j) => (x[j] - out[j]) - (x[i] - out[i]))) if (missing-- > 0) out[i]++;
  return [...out, total].map(v => v / 100);
}

/**
 * The full price of one kWh in the hour (or quarter) that starts at `start`.
 *
 * tariffs: { schedulesByGLN: { [gln]: [{ validFrom, validTo, hourlyExclVAT: 24 rates }] },
 *            energinetTariffs: [{ validFrom, validTo, rateExclVAT }], electricityTax: [the same] }, all in kr/kWh excl. VAT.
 * gln: the grid company. spotDKKPerMWh: the spot price as Energinet publishes it, excl. VAT.
 * markupExclVAT: your retailer's markup in kr/kWh, if you want it in the price.
 *
 * Returns each part and the total in kr/kWh, and the same amounts in øre rounded so that they add up (`ore`).
 * Returns null when a price or a tariff is unknown, never a total that lacks a part.
 */
export function fullPrice({ tariffs, gln, start, spotDKKPerMWh, markupExclVAT = 0 }) {
  const { date, hour } = danishTime(start);
  const parts = {
    spotExclVAT: spotDKKPerMWh / 1000,
    gridTariffExclVAT: periodOn(tariffs.schedulesByGLN?.[gln], date)?.hourlyExclVAT?.[hour],
    energinetTariffsExclVAT: periodOn(tariffs.energinetTariffs, date)?.rateExclVAT,
    electricityTaxExclVAT: periodOn(tariffs.electricityTax, date)?.rateExclVAT,
    markupExclVAT,
  };
  if (!Number.isFinite(spotDKKPerMWh) || !Object.values(parts).every(Number.isFinite)) return null;
  const exclVAT = Object.values(parts).reduce((s, v) => s + v, 0);
  parts.vat = exclVAT * VAT;
  const rounded = roundToOre(Object.values(parts));
  return { ...parts, total: exclVAT * (1 + VAT), ore: Object.fromEntries([...Object.keys(parts), 'total'].map((k, i) => [k, rounded[i]])) };
}
