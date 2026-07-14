# AI Usability Guidelines: food-security-pipeline

**Date:** 2026-07-14
**Project type:** pipeline refactor (R ETL)
**Stack:** R + yaml / jsonlite / httr2, run via `Rscript`
**Reference implementation:** `/Users/sam/Documents/Work/lung_sc/seurat-pipeline` (the databio principles already applied to an R pipeline)

These are the principles that apply to this pipeline, made concrete and matched to the reference pipeline's conventions. They are active constraints for the refactor, not a retrospective score.

## P5 — Machine-readable errors (`emit_error`)
**Why:** an agent (or the daily CI) needs to parse *why* a run failed, not scrape a plain-text `stop()`.
**Requirements:**
- Every fatal error goes through `emit_error(msg, details)` → JSON on **stderr** + `quit(status = 1)`.
- No bare `stop()` in pipeline code. `details` names the offending value and the fix.
```r
emit_error("config.yaml missing required keys", list(missing = miss, fix = "add them to config.yaml"))
```

## P1 / P8 — stdout is data, stderr is logs
**Why:** mixing progress logs into stdout corrupts anything parsing the output.
**Requirements:**
- `log_msg()` writes to **stderr** via `message()`, never `cat()` to stdout.
- Machine-facing summaries are written as JSON files, not printed.

## P2 — Config interchangeability (`--config` + `parse_args`)
**Why:** the config file is the methods section; the path must be explicit and reproducible.
**Requirements:**
- `parse_args()` reads `--config <path>` (default `config.yaml`) and `--step <name>`.
- `load_config(path)` lives in `utils.R`, validates required keys (via `emit_error`), returns `cfg`.
- Config is **passed as `cfg`** to every function — no global `CONFIG`.

## P3 — Composable steps (`--step`)
**Why:** agents need to run/inspect/retry one source without the others.
**Requirements:**
- `--step weather|prices|ipc` runs one source; omitted → all.
- **Deliberate divergence from the reference pipeline:** the seurat pipeline uses standalone chained scripts (00→05) because each step reads the previous checkpoint. Here the three sources are **independent** — no chain — so one orchestrator with step selection is the correct shape, not three scripts + a chain runner.

## P4 — Deterministic output
**Why:** agents validate by diffing runs.
**Requirements:** every table sorted on stable keys (iso3+date, commodity+month, rank); no timestamps or hashes in filenames; the run time lives inside the manifest, not the filename.

## P9 — Provenance metadata
**Why:** a consumer/grader must tell when and from where each CSV came.
**Requirements:** `data/manifest.json` per run: `pipeline_version`, `generated_at`, and per table `{name, source, rows}` — mirrors the reference pipeline's `summary_header` + `pipeline_report.json`.

## utils.R conventions (S4 / S5)
- Roxygen `#'` docstrings on helpers (what it does, then args), as in the reference `utils.R`.
- `%||%` null-coalescing operator defined in `utils.R`.
- Errors say what + why + how to fix (`emit_error` details).

## Pre-flight checklist (Step G4)

- [x] **P5** — all failures go through `emit_error` (structured JSON on stderr + exit 1); no bare `stop()` in pipeline code. Verified: bad `--step`, missing config, empty table, IPC failure.
- [x] **P1/P8** — `log_msg` writes to stderr; a run's stdout is empty (verified 0 bytes); provenance is a JSON file.
- [x] **P2** — `--config` via `parse_args`; `load_config` in `utils.R` validates required keys; config passed as `cfg`, no global.
- [x] **P3** — `--step weather|prices|ipc` runs one source; documented why a single orchestrator (not chained scripts) fits independent sources.
- [x] **P4** — every table sorted on stable keys; no timestamps/hashes in filenames.
- [x] **P9** — `data/manifest.json` with version, `generated_at`, per-table source + rows; rewritten after each source.
- [x] **utils conventions** — `%||%` and `load_config` in `utils.R`; roxygen `#'` docstrings on helpers.

Gaps: none blocking. IPC field mapping is still validated against the live keyed response (needs the key); the extractor logs the raw structure on first run for that.
