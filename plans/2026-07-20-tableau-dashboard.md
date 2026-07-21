---
date: 2026-07-20
status: in-progress
model: Claude Fable 5
description: Deliverable 5 — Tableau dashboard on the food-security pipeline, with a working daily-refresh path (Google Sheets bridge replacing the dead CSV WDC)
---

# Deliverable 5: Food Insecurity, Climate & Fertilizer Dashboard (Tableau)

## Context

The assignment: a Tableau dashboard, intuitive for a non-technical decision maker,
updating daily, extending the prior deliverables. Rubric dimensions: grounded in good
practice (12), relevance (12), completeness (14), presentation (12).

Users (from the requirements doc): executives at humanitarian organizations and leaders
at partner government agencies deciding where to pre-position aid ahead of the El Niño
season. Questions the dashboard must answer:

- **Predictive:** which regions/countries are most likely to see significant reductions
  in food security this season (El Niño + disrupted fertilizer shipping)?
- **Descriptive:** current global ranking of food-insecure countries and whether they
  are improving or worsening; historical weather patterns for El Niño-affected areas.

## Facts verified 2026-07-20

- HF dataset `sanghoonio/food-security-data` is live and the daily Action works —
  last modified 2026-07-20 09:37 UTC.
- Published tables: `weather_daily.csv` (2,595 rows), `prices_monthly.csv` (251 rows),
  `manifest.json`. **`food_insecurity.csv` is missing** — the `IPC_API_KEY` secret is
  evidently not set in the GitHub repo, and the pipeline silently skips IPC without it.
- **The README's Tableau route is dead.** `https://basic-csv-wdc.herokuapp.com/`
  returns 404 (Heroku killed free dynos). Legacy WDC 2.x is also deprecated in current
  Tableau anyway.
- Tableau Public's only scheduled-refresh mechanism is a Google Sheets–backed data
  source, refreshed automatically every 24 h. Everything else is static extracts.

## Architecture: HF stays canonical, Google Sheets becomes the Tableau feed

```
GitHub Action (daily 06:17 UTC)
  └─ R pipeline → data/*.csv
       ├─ hf upload …  (unchanged, canonical/versioned copy)
       └─ NEW: push the 3 CSVs + country_reference into one Google Spreadsheet
            └─ Tableau Public workbook (Google Drive connector) — auto-refreshes every 24 h
```

- One spreadsheet, e.g. `food-security-data`, with 4 tabs: `weather_daily`,
  `prices_monthly`, `food_insecurity`, `country_reference`. Data volume is trivial
  (<3k rows) — far under Sheets limits.
- New Action step after the HF upload: a small Python script (`gspread` +
  service-account JSON in a `GSHEETS_SA_JSON` secret; sheet shared with the service
  account email). ~40 lines, clears + rewrites each tab.
- **Fallback (zero code):** `=IMPORTDATA("https://huggingface.co/…/resolve/main/data/…csv")`
  per tab. Works at this size but re-fetch timing is opaque and HF's 302 redirect makes
  it flaky; use only if the service-account route stalls.
- README "Connecting Tableau" section must be rewritten (currently documents the dead WDC).

## Data model in Tableau

Three fact tables at **different grains** — do not force one join:

- `weather_daily` (country × day) — relate to `country_reference` on `iso3`.
- `food_insecurity` (country × IPC analysis) — relate to `country_reference` on `iso3`.
- `prices_monthly` (global commodity × month) — **no country key; keep it a separate
  data source.** It is global context, not a per-country fact.

Use relationships (not physical joins) for the two country-grain tables, or two data
sources coordinated by dashboard filter actions on `iso3`/`country`.

## Dashboard design (single dashboard, map-centric)

Target ~1400×900 fixed size, four zones:

1. **KPI band (top):** BANs — countries with population in IPC Phase 3+; total people
   in Phase 3+; current urea price vs 5-yr average (ALPS band as colored word, e.g.
   "ALERT"); # El Niño-affected countries with negative precip anomaly in the 7-day
   forecast. Subtitle: "Data through <MAX(date)> · refreshes daily".
2. **Map (center-left, dominant):** filled country map, color = `pct_phase3plus`
   (IPC severity), with an El Niño-affected outline/shape mark. Clicking a country
   filters zones 3–4 (dashboard action). This is the "core map-based interface" the
   requirements doc promised.
3. **Climate pane (right):** selected country's `tmax_anomaly_c` and
   `precip_anomaly_mm` as daily lines/bars, forecast days shaded via `is_forecast`.
   Default (no selection): small multiples or an average over El Niño-affected countries.
4. **Access pane (bottom):** fertilizer (urea, DAP/phosphate) and food (rice, maize,
   wheat) price lines, colored by `alps_band` (Normal/Stress/Alert), 5-yr window.
   Global — unaffected by map clicks; label it so.

Optional second sheet/story point: "Country ranking" — sorted bar of
`pop_phase3plus` with trend arrows (worsening/improving from `analysis_date` deltas),
answering the descriptive ranking question explicitly.

### Non-technical-audience practices (rubric: good practice + presentation)

- IPC official phase palette (Phase 3 orange, 4 red, 5 dark red) — domain-standard,
  recognizable to humanitarian users; colorblind-check it.
- Plain-language tooltips as sentences ("In Malawi, 4.4 M people (22%) are in crisis-level
  food insecurity or worse, per the IPC analysis of May 2026").
- Annotate what ALPS bands and IPC phases mean in a caption/info tooltip; no jargon
  ("z-score") on labels — say "vs. typical price".
- One accent color family per concept (heat = warm, rain deficit = brown/blue,
  IPC = official palette); everything else muted gray.
- Visible "last updated" from the data itself, so daily refresh is demonstrable.

## Steps

1. **Unblock IPC:** set `IPC_API_KEY` secret in the GitHub repo (user has the key);
   manually dispatch the workflow; confirm `food_insecurity.csv` appears on HF.
2. **Sheets bridge:** create GCP service account + `GSHEETS_SA_JSON` secret; create the
   spreadsheet, share with SA email; add `scripts/publish_sheets.py` + workflow step;
   dispatch and verify all 4 tabs populate.
3. **Smoke-test refresh:** connect Tableau (Google Drive connector) → publish a trivial
   viz to Tableau Public → confirm the "keep data in sync / daily refresh" toggle
   appears and works before investing in the real build.
4. **Build the data model + 4 zones** as above (in Tableau Desktop if available via
   student license; else Tableau Public web authoring).
5. **Publish, verify next-day auto-refresh** (compare MAX(date) day over day).
6. **Docs:** rewrite README "Connecting Tableau"; update ai-attribution.md.

## Decisions & ownership

| Decision | Ownership | Notes |
|---|---|---|
| Replace dead CSV-WDC route with Google Sheets bridge | AI-owned, defended | Tableau Public's only auto-refresh mechanism; WDC is 404. No real alternative on a student budget. |
| Push from Action via service account (vs IMPORTDATA formulas) | AI-owned, defended | Deterministic, refresh stays owned by the pipeline; IMPORTDATA kept as documented fallback. |
| Adds a Google credential (service account) to repo secrets | Silently implied → surfaced | New credential surface + a GCP project needed; user must create/own it. |
| Set `IPC_API_KEY` secret (currently missing → no IPC table published) | User-owned, surfaced | Without it the dashboard can't answer the core descriptive ranking question — a completeness hole. |
| Which Google account hosts the sheet | User-owned, surfaced | It becomes a public-ish dependency of a graded artifact. |
| Tableau Desktop (student) vs Public web authoring | User-owned, surfaced | Desktop is far more capable (relationships, layout control); students get it free. |
| Single map-centric dashboard + optional ranking sheet (vs multi-tab story) | AI-owned, default | Matches "core map-based interface" in the requirements; easy to expand to a story later. |
| Prices stay a global pane, not joined per-country | AI-owned, defended | Pink Sheet has no country key; faking a join would be wrong. Labeled as global context. |
| README "Connecting Tableau" section rewritten | Silently implied → surfaced | Current section documents a dead service; deliverable docs must match reality. |

## What this changes elsewhere (blast radius)

- `daily.yml` gains a step + two secrets (`GSHEETS_SA_JSON`, spreadsheet id); a failure
  in the Sheets push should not block the HF upload (order it after, tolerate failure
  loudly in the log).
- The Google Sheet becomes a second copy of the data — HF remains canonical; the sheet
  is a feed, stated in README.
- Once IPC publishes, `food_insecurity.csv` appears in HF + Sheets and the manifest
  gains a third table — no schema changes elsewhere.
- Tableau workbook will hard-depend on tab names/column names — schema changes in the
  pipeline now break a downstream consumer; note in README.

## Implementation log

**2026-07-20 — Sheets bridge implemented (user chose service-account push; Worker/IMPORTDATA variants dropped).**

- Created the Tableau-feed spreadsheet in the user's public Drive folder:
  `food-security-data`, id `16pLgujzrvAuHJe6Iue6EweYhAs5ZHdt147MKuLmAYsE`, 4 tabs
  (`weather_daily`, `prices_monthly`, `country_reference`, `food_insecurity`),
  preloaded with the 2026-07-20 HF data via XLSX import. `food_insecurity` is
  headers-only until `IPC_API_KEY` is set.
- Added `scripts/publish_sheets.py` (gspread; clear+resize+update per tab;
  stderr logs, structured JSON error + non-zero exit per repo conventions;
  `food_insecurity` optional, others required).
- `daily.yml`: new "Publish to Google Sheets (Tableau feed)" step after the HF
  upload, guarded on `GSHEETS_SPREADSHEET_ID`; job env gains `GSHEETS_SA_JSON`
  (secret) + `GSHEETS_SPREADSHEET_ID` (variable).
- README: rewrote "Connecting Tableau" (dead WDC → Sheets feed + why), updated
  automation/secrets, produces-section, design-decisions bullet, script list.
- Left uncommitted per user's git preferences.

**2026-07-20 (later) — HungerMap source added (IPC key never arrived; user chose
to add WFP HungerMap as a separate coexisting table, keeping IPC in place).**

- `scripts/extract_hungermap.R` — WFP HungerMap LIVE public API (no key),
  `data/hungermap.csv`: rank, iso3, country, analysis_date, data_type,
  pop_insufficient_food, pct_insufficient_food (FCS metric — labelled distinct
  from IPC Phase 3+). Per-country 404s skip with a log line; zero-coverage fails.
- Wired as step `hungermap` (weather → prices → hungermap → ipc);
  `hungermap_base` added to config.yaml + required-keys list; publish_sheets.py
  publishes it as a required tab; README updated (tables, scripts, sources).
- Live test: 25/32 reference countries covered; skipped: ZAF, ETH, SDN, MLI,
  COD, IND, PAK (HungerMap coverage gaps — note in dashboard/writeup).
- `hungermap` tab added to the Google Sheet and preloaded with today's 25 rows.

Remaining (user): create GCP service account + `GSHEETS_SA_JSON` secret, set
`GSHEETS_SPREADSHEET_ID=16pLgujzrvAuHJe6Iue6EweYhAs5ZHdt147MKuLmAYsE` variable,
share the sheet with the SA `client_email` as Editor, set `IPC_API_KEY`,
dispatch the workflow, connect Tableau (Google Drive connector), build the
dashboard per the design section.
