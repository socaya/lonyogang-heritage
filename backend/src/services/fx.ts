import { createSign } from 'node:crypto';
import { request } from 'undici';
import type { Db } from '../db.js';
import { queryMany, queryOne } from '../db.js';
import type { AppConfig } from '../config.js';

/** A single rate observation. Exposes whole integer UGX per unit for legacy
 *  clients plus optional `ugxPerUnitMicros` (1 UGX = 1,000,000 micros) for
 *  accurate conversion of low-unit currencies (TZS, RWF, KES). */
export interface FxRate {
  currency: string;
  asOf: string; // ISO yyyy-MM-dd
  ugxPerUnit: number;
  ugxPerUnitMicros?: number;
  source: string;
}

export interface FxProvider {
  /** Fetches rates for the supplied currencies at (or just before) `asOf`. */
  fetchRates(currencies: string[], asOf: Date): Promise<FxRate[]>;
}

const SUPPORTED = ['USD', 'EUR', 'GBP', 'KES', 'TZS', 'RWF'];

/**
 * Service used by the `/fx/rates` endpoint. Layered as:
 *   1. Postgres cache (`fx_rates_cache`) keyed on `(currency, as_of)`.
 *   2. Provider lookup for cache misses.
 *   3. Fallback to the most recent cached row when the provider is down.
 */
export class FxService {
  // Three consecutive provider failures trips the breaker for 60s so we
  // stop pounding a dead upstream and serving slow /fx/rates while every
  // request waits for a timeout. Stale cache is always served during the
  // open window.
  private providerFailures = 0;
  private breakerOpenUntil = 0;
  private static readonly FAILURE_THRESHOLD = 3;
  private static readonly BREAKER_COOLDOWN_MS = 60_000;

  constructor(
    private readonly db: Db,
    private readonly provider: FxProvider,
    private readonly config: AppConfig,
  ) {}

  private breakerIsOpen(): boolean {
    return Date.now() < this.breakerOpenUntil;
  }

  private noteProviderFailure(): void {
    this.providerFailures += 1;
    if (this.providerFailures >= FxService.FAILURE_THRESHOLD) {
      this.breakerOpenUntil = Date.now() + FxService.BREAKER_COOLDOWN_MS;
      this.providerFailures = 0;
    }
  }

  private noteProviderSuccess(): void {
    this.providerFailures = 0;
    this.breakerOpenUntil = 0;
  }

  async getRates(options: { currencies?: string[]; asOf?: Date } = {}): Promise<FxRate[]> {
    const asOf = options.asOf ?? new Date();
    const asOfKey = asOf.toISOString().slice(0, 10);
    const requested = (options.currencies ?? SUPPORTED).map((c) => c.toUpperCase());
    const cached = await queryMany<{
      currency: string;
      as_of: Date;
      ugx_per_unit: string;
      ugx_per_unit_micros: string | null;
      source: string;
      cached_at: Date;
    }>(
      this.db,
      `select currency, as_of, ugx_per_unit, ugx_per_unit_micros, source, cached_at
         from fx_rates_cache where currency = any($1) and as_of = $2`,
      [requested, asOfKey],
    );
    const fresh: FxRate[] = cached
      .filter((r) => Date.now() - r.cached_at.getTime() < this.config.FX_CACHE_TTL_SECONDS * 1000)
      .map((r) => ({
        currency: r.currency,
        asOf: r.as_of.toISOString().slice(0, 10),
        ugxPerUnit: Number(r.ugx_per_unit),
        ...(r.ugx_per_unit_micros ? { ugxPerUnitMicros: Number(r.ugx_per_unit_micros) } : {}),
        source: r.source,
      }));
    const missing = requested.filter((c) => !fresh.some((f) => f.currency === c));
    if (missing.length === 0) return fresh;

    if (this.breakerIsOpen()) {
      return [...fresh, ...(await this.staleFallback(missing, asOfKey))];
    }

    try {
      const fetched = await this.provider.fetchRates(missing, asOf);
      this.noteProviderSuccess();
      for (const rate of fetched) {
        await this.db.query(
          `insert into fx_rates_cache (currency, as_of, ugx_per_unit, ugx_per_unit_micros, source, cached_at)
           values ($1, $2, $3, $4, $5, now())
           on conflict (currency, as_of) do update
             set ugx_per_unit = excluded.ugx_per_unit,
                 ugx_per_unit_micros = excluded.ugx_per_unit_micros,
                 source = excluded.source,
                 cached_at = now()`,
          [rate.currency, rate.asOf, rate.ugxPerUnit, rate.ugxPerUnitMicros ?? null, rate.source],
        );
      }
      return [...fresh, ...fetched];
    } catch {
      this.noteProviderFailure();
      return [...fresh, ...(await this.staleFallback(missing, asOfKey))];
    }
  }

  /** Produces a detached Ed25519 signature over the canonical JSON rate list
   *  so clients can verify historical rate provenance. */
  signRates(rates: FxRate[]): string {
    const canonical = JSON.stringify(
      rates.map((r) => ({
        currency: r.currency,
        asOf: r.asOf,
        ugxPerUnit: r.ugxPerUnit,
        ugxPerUnitMicros: r.ugxPerUnitMicros ?? null,
        source: r.source,
      })),
    );
    const sig = createSign('sha256');
    // Ed25519 uses crypto.sign(null, ...) rather than createSign('sha256').
    void sig;
    return createHashOrSignEd25519(canonical, this.config.JWT_PRIVATE_KEY_PEM);
  }

  /** Pulls the most recent cached rate for each requested currency so
   *  `/fx/rates` keeps returning data even when the upstream is down. */
  private async staleFallback(currencies: string[], asOfKey: string): Promise<FxRate[]> {
    const stale = await queryMany<{
      currency: string;
      as_of: Date;
      ugx_per_unit: string;
      ugx_per_unit_micros: string | null;
      source: string;
    }>(
      this.db,
      `select currency, as_of, ugx_per_unit, ugx_per_unit_micros, source
         from fx_rates_cache
         where currency = any($1) and as_of <= $2
         order by as_of desc`,
      [currencies, asOfKey],
    );
    const picked = new Map<string, FxRate>();
    for (const row of stale) {
      if (picked.has(row.currency)) continue;
      picked.set(row.currency, {
        currency: row.currency,
        asOf: row.as_of.toISOString().slice(0, 10),
        ugxPerUnit: Number(row.ugx_per_unit),
        ...(row.ugx_per_unit_micros != null
          ? { ugxPerUnitMicros: Number(row.ugx_per_unit_micros) }
          : {}),
        source: `${row.source} (stale fallback)`,
      });
    }
    return Array.from(picked.values());
  }

  async latest(currency: string): Promise<FxRate | null> {
    const row = await queryOne<{
      currency: string;
      as_of: Date;
      ugx_per_unit: string;
      ugx_per_unit_micros: string | null;
      source: string;
    }>(
      this.db,
      `select currency, as_of, ugx_per_unit, ugx_per_unit_micros, source
         from fx_rates_cache
         where currency = $1
         order by as_of desc limit 1`,
      [currency.toUpperCase()],
    );
    if (!row) return null;
    return {
      currency: row.currency,
      asOf: row.as_of.toISOString().slice(0, 10),
      ugxPerUnit: Number(row.ugx_per_unit),
      ...(row.ugx_per_unit_micros != null
        ? { ugxPerUnitMicros: Number(row.ugx_per_unit_micros) }
        : {}),
      source: row.source,
    };
  }

  static supportedCurrencies(): string[] {
    return [...SUPPORTED];
  }
}

export class ExchangerateHostProvider implements FxProvider {
  constructor(
    private readonly base = 'https://api.exchangerate.host',
    private readonly apiKey?: string,
  ) {}

  async fetchRates(currencies: string[], asOf: Date): Promise<FxRate[]> {
    const dateKey = asOf.toISOString().slice(0, 10);
    const url = this.apiKey
      ? `${this.base}/historical?${new URLSearchParams({
          date: dateKey,
          source: 'UGX',
          currencies: currencies.join(','),
          access_key: this.apiKey,
        }).toString()}`
      : `${this.base}/${dateKey}?${new URLSearchParams({
          base: 'UGX',
          symbols: currencies.join(','),
        }).toString()}`;
    const { statusCode, body } = await request(url, {
      headersTimeout: 10_000,
      bodyTimeout: 15_000,
    });
    if (statusCode < 200 || statusCode >= 300) {
      throw new Error(`exchangerate.host returned HTTP ${statusCode}`);
    }
    const json = (await body.json()) as {
      success?: boolean;
      rates?: Record<string, number>;
      quotes?: Record<string, number>;
      date?: string;
    };
    const map = json.rates ?? json.quotes;
    if (!map) throw new Error('exchangerate.host response missing `rates`');
    const results: FxRate[] = [];
    for (const [rawKey, ugxPerForeignInv] of Object.entries(map)) {
      const currency = rawKey.startsWith('UGX') && rawKey.length === 6 ? rawKey.slice(3) : rawKey;
      if (!currencies.includes(currency.toUpperCase())) continue;
      if (typeof ugxPerForeignInv !== 'number' || ugxPerForeignInv <= 0) continue;
      const exact = 1 / ugxPerForeignInv;
      results.push({
        currency: currency.toUpperCase(),
        asOf: json.date ?? dateKey,
        ugxPerUnit: Math.max(1, Math.round(exact)),
        ugxPerUnitMicros: Math.round(exact * 1_000_000),
        source: 'exchangerate.host',
      });
    }
    return results;
  }
}

export class MockFxProvider implements FxProvider {
  async fetchRates(currencies: string[], asOf: Date): Promise<FxRate[]> {
    const asOfKey = asOf.toISOString().slice(0, 10);
    const table: Record<string, number> = {
      USD: 3850,
      EUR: 4120,
      GBP: 4820,
      KES: 28.5,
      TZS: 1.45,
      RWF: 2.75,
    };
    return currencies
      .filter((c) => table[c.toUpperCase()] !== undefined)
      .map((c) => {
        const exact = table[c.toUpperCase()]!;
        return {
          currency: c.toUpperCase(),
          asOf: asOfKey,
          ugxPerUnit: Math.max(1, Math.round(exact)),
          ugxPerUnitMicros: Math.round(exact * 1_000_000),
          source: 'mock',
        };
      });
  }
}

/** Bank of Uganda adapter. Throws on scrape failure so FxService trips the
 *  circuit breaker and serves genuine stale cache rather than polluting the
 *  database with hardcoded mock rates. */
export class BouProvider implements FxProvider {
  constructor(private readonly endpoint = 'https://www.bou.or.ug/bou/bouwebsite/Statistics/ExchangeRates.html') {}

  async fetchRates(currencies: string[], asOf: Date): Promise<FxRate[]> {
    const todayKey = new Date().toISOString().slice(0, 10);
    const requestedKey = asOf.toISOString().slice(0, 10);
    if (requestedKey !== todayKey) {
      throw new Error('BoU live page only publishes current-day reference rates');
    }
    const { statusCode, body } = await request(this.endpoint, {
      headersTimeout: 10_000,
      bodyTimeout: 15_000,
    });
    if (statusCode < 200 || statusCode >= 300) throw new Error(`HTTP ${statusCode}`);
    const text = await body.text();
    const rates: FxRate[] = [];
    for (const currency of currencies.map((c) => c.toUpperCase())) {
      const regex = new RegExp(`${currency}[^0-9]+(\\d+[.,]?\\d*)`);
      const match = text.match(regex);
      if (!match || !match[1]) continue;
      const value = Number(match[1].replace(/,/g, ''));
      if (!Number.isFinite(value) || value <= 0) continue;
      rates.push({
        currency,
        asOf: todayKey,
        ugxPerUnit: Math.max(1, Math.round(value)),
        ugxPerUnitMicros: Math.round(value * 1_000_000),
        source: 'bou',
      });
    }
    if (rates.length === 0) throw new Error('BoU page returned no rates');
    return rates;
  }
}

export function pickProvider(config: AppConfig): FxProvider {
  switch (config.FX_PROVIDER) {
    case 'bou':
      return new BouProvider();
    case 'mock':
      return new MockFxProvider();
    case 'exchangerate_host':
    default:
      return new ExchangerateHostProvider(undefined, config.FX_API_KEY);
  }
}

import { sign as cryptoSign } from 'node:crypto';

function createHashOrSignEd25519(payload: string, privateKeyPem: string): string {
  return cryptoSign(null, Buffer.from(payload, 'utf8'), privateKeyPem).toString('base64url');
}
