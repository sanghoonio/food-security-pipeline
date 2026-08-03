# Food Security Pipeline

As of mid-2026, a strong or very strong El Niño is projected for the coming season, bringing extreme heat, drought, and humidity to many parts of the world, while the active conflicts in the Middle East continue to disrupt the shipping and pricing of the fertilizer that global food production depends on. Together these are projected to strain food security across nearly all developing regions this season, and both executives in humanitarian organizations and the government agencies working with them need to see where that strain is building while there is still time to pre-position aid.

This pipeline supports the *Food Insecurity, Climate & Fertilizer Dashboard* by assembling the tables it visualizes. It follows the two channels through which the coming season is most likely to reduce food security: **production** (El Niño drought damaging crops) and **access** (disrupted shipping and elevated fertilizer prices driving up food costs).

## What it produces

Four flat CSVs (written to `data/`), joinable on `iso3` + date, plus a static reference table. They live on a public HuggingFace dataset (canonical, versioned) and are mirrored to a Google Sheet that Tableau reads (see [Connecting Tableau](#connecting-tableau)) — the repo stays code-only: **[huggingface.co/datasets/sanghoonio/food-security-data](https://huggingface.co/datasets/sanghoonio/food-security-data)**.

| Table | Source | Cadence | Answers | Key columns |
|---|---|---|---|---|
| `weather_daily.csv` — **daily auto-refresh** | Open-Meteo API (no key) | **Daily** | Weather in El Niño areas | `date, iso3, tmax_c, precip_mm, precip_anomaly_mm, tmax_anomaly_c, is_forecast` |
| `prices_monthly.csv` | World Bank Pink Sheet | Monthly | Fertilizer + food prices, ALPS-style anomaly | `month, commodity, group, price, price_zscore, alps_band` |
| `hungermap.csv` | WFP HungerMap LIVE API (no key) | Continuous (latest estimate per country) | Global ranking | `rank, iso3, country, analysis_date, data_type, pop_insufficient_food, pct_insufficient_food` |
| `food_insecurity.csv` | IPC API v2 (free key) | Per IPC cycle | Global ranking + trend | `rank, iso3, country, pop_phase3plus, pct_phase3plus, analysis_date` |
| [`reference/country_reference.csv`](reference/country_reference.csv) | Curated | static | Join/dimension | `iso3, country, region, el_nino_affected, lat, lon` |

**The daily-refreshing variable** is `weather_daily.csv`: Open-Meteo needs no key and its 7-day forecast changes every day, so an automated API call updates it daily.

## Code

Plain, readable R (one file per source). Run everything, or one source:

```bash
./run.sh config.yaml            # all sources → CSVs in data/
./run.sh config.yaml weather    # just one: weather | prices | ipc
# equivalently:
Rscript scripts/run_pipeline.R --config config.yaml [--step weather]
```

Conventions follow established AI-usability principles (see [`ai-attribution.md`](ai-attribution.md)): config comes from `--config`; logs go to **stderr** and data/outputs to files (never mixed); failures raise a **structured JSON error on stderr with a non-zero exit** (`emit_error`); config is passed as `cfg`, not a global.

- `config.yaml` — all settings: paths, tunables (anomaly window, price baseline, months kept), and source URLs. **Edit here, not in the R code.**
- `scripts/utils.R` — CLI parsing (`parse_args`), `load_config`, `%||%`, HTTP-with-retry, `log_msg`/`emit_error`, the empty-table guard, and the provenance manifest writer.
- `scripts/transform.R` — pure helpers: trailing-window weather anomaly, seasonal month-of-year effect, ALPS-style price anomaly, ALPS bands, trend flag.
- `scripts/extract_weather.R` — Open-Meteo → `weather_daily.csv` (**the daily variable**).
- `scripts/extract_prices.R` — World Bank Pink Sheet → `prices_monthly.csv`. Auto-discovers the current xlsx link and computes an ALPS-style price anomaly (see [Price anomaly method](#price-anomaly-method)).
- `scripts/extract_hungermap.R` — WFP HungerMap LIVE → `hungermap.csv` (no key). FCS "insufficient food consumption" per country — a different metric than IPC Phase 3+; the tables are complementary and labelled distinctly in the dashboard.
- `scripts/extract_ipc.R` — IPC API → `food_insecurity.csv` (needs `IPC_API_KEY`; the key request is pending, so this table is empty until it arrives — HungerMap carries the ranking meanwhile).
- `scripts/run_pipeline.R` — orchestrator. Runs weather → prices → hungermap → ipc (fail-fast: exits non-zero with a structured error if a source fails; weather is written first). IPC is skipped when no key is set.
- `scripts/publish_sheets.py` — mirrors `data/` + the reference table into the Google Sheet Tableau reads (run by the Action, not the R pipeline).
- `run.sh` — thin wrapper around `scripts/run_pipeline.R`.

Every run writes `data/manifest.json` — the run timestamp, pipeline version, and each table's source URL + row count (provenance), rewritten after each source so it always matches disk.

**Automation:** [`.github/workflows/daily.yml`](.github/workflows/daily.yml) runs the pipeline daily on GitHub's servers (no server to host) and publishes the refreshed tables to HuggingFace and to the Google Sheet Tableau reads (`scripts/publish_sheets.py`) — it does not write back to the repo. Requires repo secrets/variables: `IPC_API_KEY`, `HF_TOKEN`, `HF_DATASET_REPO`, `GSHEETS_SA_JSON` (service-account key; share the sheet with its `client_email` as Editor), `GSHEETS_SPREADSHEET_ID`.

## Connecting Tableau

Tableau Public schedules data refreshes for exactly one source type — Google Sheets, re-read every ~24 h. Everything else (file uploads, web data connectors) is frozen into a static extract at publish time. So the Action mirrors the tables into a [public Google Sheet](https://docs.google.com/spreadsheets/d/16pLgujzrvAuHJe6Iue6EweYhAs5ZHdt147MKuLmAYsE) (one tab per table) via `scripts/publish_sheets.py`, and the dashboard connects to that: Connect → Google Drive → `food-security-data`. HuggingFace remains the canonical, versioned store; the sheet is only the Tableau feed.

(The earlier plan — reading HuggingFace raw URLs through the Basic CSV Web Data Connector — died with Heroku's free tier; legacy WDCs are deprecated in current Tableau and were never auto-refreshed on Tableau Public anyway.)

## Design decisions

- **HuggingFace canonical + Google Sheets feed.** HuggingFace is a public, versioned repo, clean for code review; the sheet exists only because it is the one source Tableau Public will re-read daily. The refresh itself lives in the pipeline (the automated Open-Meteo call), independent of how Tableau ingests.
- **Country grain instead of district.** Tableau geocodes countries natively; district-level would need boundary shapefiles Tableau renders poorly, for little gain here. A scope-down from the earlier district-level plan.
- **VHI (the "confirming" predictive signal) deferred.** Satellite grid → country conversion is heavy for R + Tableau; noted as future work, not silently dropped. The ALPS-style price signal is implemented (as the `price_zscore`/`alps_band` columns).

## Price anomaly method

`price_zscore` answers *how far is this price above its own normal, in standard
deviations*, and `alps_band` cuts that into the published WFP ALPS phases
(Normal < 0.25, Stress 0.25–1, Alert 1–2, Crisis 2+). Two properties are load-bearing:

- **A 5-year baseline** (`price_baseline_months: 60`). The baseline must span a full
  price cycle. A short one measures momentum rather than level, and inverts the alert:
  with the original 12-month window, rice at \$494 read **Crisis** while the same series
  at its \$660 all-time high read **Normal**, because the trailing mean had risen to meet
  the peak and then fallen with the trough. On the 5-year baseline the ordering is
  correct — \$660 is Crisis, \$494 is Normal.
- **De-seasonalised** (`price_deseasonalize: true`). The average month-of-year effect is
  removed before comparing, so a routine harvest-season move is not read as a shock.
  ALPS de-seasonalises by regression; the month-of-year mean used here lands within a
  few percent of a 20-year estimate on these series.

The anomaly is computed over the **full** Pink Sheet history (back to 1960 for most
series) and only then trimmed to `price_months_kept`, so the long baseline costs no
published coverage.

**Known limitations.** This is ALPS-*style*, not WFP ALPS itself: it runs on global
commodity prices from the Pink Sheet rather than market-level staple prices from WFP
VAM (whose full data API is partly credentialed), and it de-seasonalises by month-of-year
mean rather than by regression. It therefore tracks world price pressure, not local
market access — a country whose households mostly eat what they grow will not show up
here. A flat administratively-set series (phosphate rock sat at exactly \$152.5 for 17
months) has no baseline variation; if that ever exceeds the window the band is `NA` and
the extractor logs a warning rather than shipping a blank swatch.

## Sources / citations

- Open-Meteo Forecast API — https://open-meteo.com/en/docs (ERA5-based; CC-BY 4.0).
- World Bank Commodity Markets "Pink Sheet" — https://www.worldbank.org/en/research/commodity-markets
- IPC Public API v2 — https://www.ipcinfo.org/ipc-country-analysis/api/
- WFP HungerMap LIVE — https://hungermap.wfp.org/ (public API; FCS methodology per WFP VAM)
- WFP VAM, *ALPS: Alert for Price Spikes* (2014) — thresholds used for the price bands.
- Country capital coordinates: public-domain geographic references.

---

*Generative AI (Anthropic's Claude, via Claude Code) was used to help design the pipeline, verify data-source availability, and write the R ETL and automation code; see [`ai-attribution.md`](ai-attribution.md) for how it was used and the prompts.*
