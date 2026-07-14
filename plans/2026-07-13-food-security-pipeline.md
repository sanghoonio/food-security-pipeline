---
date: 2026-07-13
status: in-progress
description: R ETL pipeline producing viz-ready country-level tables (food insecurity, weather, prices) published to a public HuggingFace dataset for Tableau, with a daily automated refresh.
---

# Food Security Pipeline (DS5072 — Deliverable 4)

Owner: Sam Park. Repo: `food-security-pipeline` (public, under GitHub user `sanghoonio`).
Repo root on disk: `/Users/sam/Documents/Research/food-security-pipeline/` (sibling of `ds5072/`, so course deliverables never enter the public repo).

## 1. Goal & assignment mapping

Build ETL routines that produce a set of **viz-ready tables** for a Tableau dashboard, with **at least one variable refreshed daily via an automated API call**, as the natural extension of prior deliverables. Deliverables required by the assignment and where each is satisfied:

- **Tables ready for a BI tool** → flat CSVs in `data/`, published to a public HuggingFace dataset.
- **ETL code** → `R/` scripts + `.github/workflows/daily.yml`.
- **One-page README** → `README.md` (explains code + tables, citations, AI-usage disclosure, documented pivots).

## 2. What prior deliverables commit us to (the "logical extension" anchor)

Product: *Food Insecurity, Climate & Fertilizer Dashboard* for the 2026–27 El Niño.

- **Q1 (descriptive):** current global ranking of food-insecure regions + improving/worsening. Named primary source: **IPC**; secondary: HungerMap, FEWS NET.
- **Q2 (descriptive):** historical weather in El Niño-affected areas vs. food insecurity. Sources: **CHIRPS / Open-Meteo**.
- **Predictive:** food-security *deterioration* over the coming El Niño season. Two shock channels — **production** (drought) and **access** (fertilizer/shipping → prices). Selected metrics: **ALPS price-spike anomaly (primary)** and **VHI (confirming)**. Fertilizer (urea/phosphate) prices are central to the premise.

## 3. Architecture

R ETL (scheduled daily via GitHub Actions) → writes flat CSVs → pushes to a **public HuggingFace dataset** → Tableau reads via the **Basic CSV Web Data Connector** (pointing at HF `resolve/main/*.csv` URLs).

**Why HuggingFace + WDC instead of Google Sheets (documented pivot):** Tableau has no connector for an arbitrary HTTPS file URL, but the Basic CSV WDC (works in free Tableau Public) accepts the HF raw-file URL. HuggingFace is a public, versioned repository accessible for grading and clean for code review. The assignment's "daily automated refresh" is carried by the **pipeline** (Open-Meteo API call in the daily GitHub Action), which is what is graded and code-reviewable — independent of how Tableau ingests.

## 4. Grain decision (documented pivot)

**Country level (ISO3).** The descriptive deck aimed at district level via HDX/COD boundaries. We scope down to country level because Tableau geocodes countries natively, whereas district shapefiles are heavy to render in Tableau and violate the class constraint to keep the pipeline simple/readable. Documented as a pivot in the README.

## 5. Tables (all flat CSV, joinable on `iso3` + date/period)

| File | Source | Cadence | Serves | Key columns |
|---|---|---|---|---|
| `weather_daily.csv` — **daily auto-refresh variable** | Open-Meteo (no key; confirmed working) | Daily | Q2, production shock, El Niño premise | date, iso3, country, tmax_c, precip_mm, precip_anomaly (vs recent climatology), forecast_flag |
| `food_insecurity.csv` | IPC Public API v2 (free key) | Periodic (cron runs daily) | Q1 | analysis_date, iso3, country, phase, pop_phase3plus, pct_phase3plus, trend (improving/worsening) |
| `prices_monthly.csv` | World Bank "Pink Sheet" (free, no key) | Monthly | Access shock, fertilizer premise, ALPS metric | month, commodity (urea/DAP/phosphate rock/rice/wheat/maize), price, unit, zscore_anomaly (ALPS-style, computed in R) |
| `country_reference.csv` (static) | Curated | — | Join/dimension | iso3, country, region, el_nino_affected, lat, lon |

**Deferred with a note:** VHI (satellite grid). It is the "confirming" signal in the predictive deck; grid→country conversion is heavy for R+Tableau. Documented as future work, not a silent omission.

**ALPS operationalization:** the ALPS *spirit* (price abnormally above seasonal normal) is implemented as a simple z-score anomaly column computed in R over the Pink Sheet series — a faithful, readable extension rather than a credentialed WFP VAM pull.

## 6. Daily-refresh variable (the rubric requirement)

`weather_daily.csv` from **Open-Meteo**: for each El Niño-monitored country (centroid in `country_reference.csv`), pull recent daily tmax/precip + short forecast and compute a rainfall/temperature anomaly. Open-Meteo needs no key and its forecast changes daily, so the variable genuinely refreshes daily. Confirmed working during planning.

## 7. Repo layout

```
food-security-pipeline/
  R/
    utils.R              # shared helpers: HTTP with retry, safe I/O, ISO3 lookup
    extract_weather.R    # Open-Meteo -> weather_daily.csv
    extract_ipc.R        # IPC API v2 -> food_insecurity.csv
    extract_prices.R     # World Bank Pink Sheet -> prices_monthly.csv
    transform.R          # anomalies, trend flags, joins, tidy output
    run_pipeline.R       # orchestrator: extract -> transform -> write data/
  data/                  # output CSVs (also pushed to HF)
  reference/country_reference.csv
  .github/workflows/daily.yml   # cron: run R pipeline, push CSVs to HF
  plans/2026-07-13-food-security-pipeline.md
  README.md              # one-pager: code, tables, citations, AI disclosure, pivots
```

## 8. R implementation notes

- Packages (all confirmed installed): `httr2`, `jsonlite`, `dplyr`, `readr`, `lubridate`, `readxl`, `tidyr`.
- Apply `/ai-usability-audit` principles to the scripts: clear names, header comment stating each script's contract (inputs/outputs), fail-loud on HTTP/parse errors, **no silent truncation** (log any dropped rows/countries), deterministic output column order.
- IPC key read from env var `IPC_API_KEY` (never committed). Store locally in `.Renviron` (gitignored); in CI as a GitHub Actions secret.

## 9. Automation & publishing

- **GitHub Actions** `daily.yml`, cron daily: checkout → setup R + cache packages → `Rscript R/run_pipeline.R` → push updated CSVs to the HF dataset (via `hf upload`, using a write token in an Actions secret).
- HF token already present locally (`~/.cache/huggingface/token`, `hf` CLI installed); a **write**-scoped token is needed for CI.
- Tableau: connect via Basic CSV WDC to each HF `resolve/main/<file>.csv` URL (documented in README).

## 10. Dependencies / action items for Sam

1. Register a free **IPC API key** at ipcinfo.org → provide it (goes in `.Renviron`, not committed).
2. Create the **public GitHub repo** `sanghoonio/food-security-pipeline` (Sam creates it; I scaffold locally, then we push once reviewed).
3. Confirm/create a **public HuggingFace dataset** repo to publish to, and a **write token** for CI.

## 11. Out of scope (this deliverable)

District-level boundaries (HDX/COD), VHI satellite ingestion, FEWS NET shapefiles, credentialed WFP VAM pull, the Tableau workbook itself (separate frontend deliverable).

## Implementation log

**2026-07-13 — initial build (Claude Code).**

Scaffolded the repo at `/Users/sam/Documents/Research/food-security-pipeline/` (local `git init`, not committed — awaiting explicit go-ahead).

Built and verified end-to-end:
- `R/utils.R`, `R/transform.R` — infrastructure + pure analytics helpers.
- `R/extract_weather.R` — Open-Meteo, 92d history + 7d forecast, trailing-30d anomaly. **Produces `weather_daily.csv` (3,168 rows, 32 countries; the daily-refresh variable).** Confirmed running.
- `R/extract_prices.R` — World Bank Pink Sheet with dynamic URL discovery + ALPS-style z-score. **Produces `prices_monthly.csv` (251 rows, 7 commodities × 36 months).** Confirmed running; sanity-checked bands (Rice z=3.85→Crisis, DAP/Potash→Alert).
- `R/extract_ipc.R` — IPC API v2 `/country`. Written defensively (flexible field mapping, logs raw structure). **Not yet run — needs `IPC_API_KEY`.** Field mapping to be finalized against the live keyed response.
- `R/run_pipeline.R` — orchestrator; IPC skipped gracefully when no key.
- `reference/country_reference.csv` — 32 curated El Niño-affected countries + capital coords.
- `.github/workflows/daily.yml` — daily cron: run pipeline, commit data, publish to HF.
- `README.md` (one-pager) + `AI_USAGE.md` (prompts + disclosure).

**Open items for Sam:** (1) register IPC API key → validate `extract_ipc.R`; (2) create public GitHub repo `sanghoonio/food-security-pipeline` and push; (3) HF dataset is `sanghoonio/food-security-data`; create a write token; set repo secrets `IPC_API_KEY`, `HF_TOKEN` and variable `HF_DATASET_REPO=sanghoonio/food-security-data`; (4) connect Tableau via the Basic CSV WDC to the HF raw URLs.

**2026-07-14 — moved into `ds5072/`, AI-usability audit + config refactor.**

- Relocated the repo to `/Users/sam/Documents/Research/ds5072/food-security-pipeline/` (self-contained `.git`); HF dataset set to `sanghoonio/food-security-data`.
- Ran the `ai-usability-audit` skill (audit mode) against the R scripts → `ai-usability-audit.md`. Applied all four findings:
  - **P2** central config in `config.yml` (loaded by `R/config.R`) for shared paths + tunables (source-specific patterns stay local). Verified identical output and runs from any working directory.
  - **P9** `data/manifest.json` provenance (run timestamp, version, per-table source URL + rows).
  - **P3** single-step runs (`Rscript R/run_pipeline.R weather|prices|ipc`) + per-source resilience (one failure doesn't abort the rest; non-zero exit on any failure).
  - **P5** IPC key redacted from error messages.
- Re-verified: full run, single-step run, bad-arg error, and manifest all correct. Weather 3,168 rows / prices 251 rows unchanged.

**2026-07-14 — house-style alignment (ai-usability guidelines mode).**

Reworked to match the user's reference R pipeline (`seurat-pipeline`), which embodies the databio AI-usability principles. Ran `/ai-usability-audit` in **guidelines mode** → `ai-usability-guidelines.md` (replaces the earlier audit doc). Changes:
- Layout: `R/` → `scripts/`; `config.yml` → `config.yaml`; deleted `config.R` (config loading now lives in `utils.R`).
- `scripts/utils.R`: `parse_args()` (`--config`, `--step`), `load_config()` with required-key validation, `emit_error()` (structured JSON → stderr, exit 1), `log_msg()` → stderr, `%||%`. Roxygen `#'` docstrings.
- Config is passed as `cfg` everywhere — no global `CONFIG`. Extractors take `cfg`.
- Orchestrator is **fail-fast** (emit_error on any source failure; weather written first; manifest rewritten after each success), consistent with the exit-on-error model. `run.sh` wrapper added.
- Verified: `./run.sh`, `--step`, structured errors + exit codes, stdout empty (0 bytes; logs on stderr), manifest correct. Weather 3,168 / prices 251 unchanged.

Pre-flight checklist (P1/P2/P3/P4/P5/P8/P9) all green — see `ai-usability-guidelines.md`.
