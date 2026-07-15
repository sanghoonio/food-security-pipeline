# Food Security Pipeline

As of mid-2026, a strong or very strong El Niño is projected for the coming season, bringing extreme heat, drought, and humidity to many parts of the world, while the active conflicts in the Middle East continue to disrupt the shipping and pricing of the fertilizer that global food production depends on. Together these are projected to strain food security across nearly all developing regions this season, and both executives in humanitarian organizations and the government agencies working with them need to see where that strain is building while there is still time to pre-position aid.

This pipeline supports the *Food Insecurity, Climate & Fertilizer Dashboard* by assembling the tables it visualizes. It follows the two channels through which the coming season is most likely to reduce food security: **production** (El Niño drought damaging crops) and **access** (disrupted shipping and elevated fertilizer prices driving up food costs).

## What it produces

Three flat CSVs (written to `data/`), joinable on `iso3` + date, plus a static reference table. They live on a public HuggingFace dataset for Tableau — the repo stays code-only: **[huggingface.co/datasets/sanghoonio/food-security-data](https://huggingface.co/datasets/sanghoonio/food-security-data)**.

| Table | Source | Cadence | Answers | Key columns |
|---|---|---|---|---|
| `weather_daily.csv` — **daily auto-refresh** | Open-Meteo API (no key) | **Daily** | Weather in El Niño areas | `date, iso3, tmax_c, precip_mm, precip_anomaly_mm, tmax_anomaly_c, is_forecast` |
| `prices_monthly.csv` | World Bank Pink Sheet | Monthly | Fertilizer + food prices, ALPS anomaly | `month, commodity, group, price, price_zscore, alps_band` |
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

- `config.yaml` — all settings: paths, tunables (anomaly window, z-score window, months kept), and source URLs. **Edit here, not in the R code.**
- `scripts/utils.R` — CLI parsing (`parse_args`), `load_config`, `%||%`, HTTP-with-retry, `log_msg`/`emit_error`, the empty-table guard, and the provenance manifest writer.
- `scripts/transform.R` — pure helpers: trailing-window anomaly, rolling z-score, ALPS bands, trend flag.
- `scripts/extract_weather.R` — Open-Meteo → `weather_daily.csv` (**the daily variable**).
- `scripts/extract_prices.R` — World Bank Pink Sheet → `prices_monthly.csv`. Auto-discovers the current xlsx link and computes an ALPS-style price z-score.
- `scripts/extract_ipc.R` — IPC API → `food_insecurity.csv` (needs `IPC_API_KEY`).
- `scripts/run_pipeline.R` — orchestrator. Runs weather → prices → ipc (fail-fast: exits non-zero with a structured error if a source fails; weather is written first). IPC is skipped when no key is set.
- `run.sh` — thin wrapper around `scripts/run_pipeline.R`.

Every run writes `data/manifest.json` — the run timestamp, pipeline version, and each table's source URL + row count (provenance), rewritten after each source so it always matches disk.

**Automation:** [`.github/workflows/daily.yml`](.github/workflows/daily.yml) runs the pipeline daily on GitHub's servers (no server to host) and publishes the refreshed tables to HuggingFace — it does not write back to the repo. Requires three repo secrets/variables: `IPC_API_KEY`, `HF_TOKEN`, `HF_DATASET_REPO`.

## Connecting Tableau

Tableau has no connector for a plain HTTPS file URL, so the tables are read through the free **Basic CSV Web Data Connector** (Tableau Public compatible): Connect → Web Data Connector → `https://basic-csv-wdc.herokuapp.com/` → paste the HuggingFace raw URL for each table, e.g. `https://huggingface.co/datasets/sanghoonio/food-security-data/resolve/main/data/weather_daily.csv`.

## Design decisions

- **HuggingFace + WDC instead of Google Sheets.** HuggingFace is a public, versioned repo, clean for code review; the WDC reads its raw CSV URLs. The daily refresh lives in the pipeline (the automated Open-Meteo call), independent of how Tableau ingests.
- **Country grain instead of district.** Tableau geocodes countries natively; district-level would need boundary shapefiles Tableau renders poorly, for little gain here. A scope-down from the earlier district-level plan.
- **VHI (the "confirming" predictive signal) deferred.** Satellite grid → country conversion is heavy for R + Tableau; noted as future work, not silently dropped. The ALPS price signal is implemented (as the `price_zscore`/`alps_band` columns).

## Sources / citations

- Open-Meteo Forecast API — https://open-meteo.com/en/docs (ERA5-based; CC-BY 4.0).
- World Bank Commodity Markets "Pink Sheet" — https://www.worldbank.org/en/research/commodity-markets
- IPC Public API v2 — https://www.ipcinfo.org/ipc-country-analysis/api/
- WFP VAM, *ALPS: Alert for Price Spikes* (2014) — thresholds used for the price bands.
- Country capital coordinates: public-domain geographic references.

---

*Generative AI (Anthropic's Claude, via Claude Code) was used to help design the pipeline, verify data-source availability, and write the R ETL and automation code; see [`ai-attribution.md`](ai-attribution.md) for how it was used and the prompts.*
