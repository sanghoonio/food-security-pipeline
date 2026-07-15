# AI Attribution

## Disclosure

Generative AI — **Anthropic's Claude, via the Claude Code CLI** — was used as a
coding and design assistant for this project. No other AI tool (e.g. ChatGPT) was
used. This document records how it was used, the prompts given, and the design
principles the code follows.

## How AI was used

- **Architecture design:** deciding the source → storage → Tableau flow, choosing
  HuggingFace + a CSV Web Data Connector over Google Sheets, and mapping the
  project's goals onto concrete tables.
- **Source verification:** probing the live APIs (Open-Meteo, HungerMap, IPC, World
  Bank Pink Sheet) to confirm which are open/key-free and what their responses look
  like, before any code was written.
- **Code authoring:** writing the R ETL scripts, the transformation helpers, and the
  GitHub Actions workflow, then running the pipeline to confirm the output tables.
- **Direction and correction were human:** the key choices were made by the author —
  R for the pipeline, HuggingFace as the store, country-level grain, IPC as the
  food-security source, and including the GitHub Action for automation.

## Prompts (paraphrased from the session)

1. "Build the data pipeline for the dashboard: a set of tables ready for Tableau,
   with an automated daily API refresh. Init a public git repo
   `food-security-pipeline`. The frontend is Tableau, so keep the pipeline code
   simple/readable. Use R. I don't want to use Google Docs/Sheets for storage — can
   a Tableau dashboard read a file from a public HuggingFace dataset?"
2. Storage decision: chose **HuggingFace + Web Data Connector** after being shown the
   trade-offs against Google Sheets/Drive and OneDrive.
3. Food-security source: chose the **IPC API with a free key** (the authoritative
   ranking source) over retrying the flaky HungerMap API.
4. Automation: chose to **include the GitHub Actions daily cron** for the automated
   daily refresh.
5. On design decisions: country level is easier to start with and finer grain has
   more missing data; the pipeline should be easily runnable daily.
6. Apply established AI-usability principles to the code (structured errors, stderr
   logging, `--config`, `load_config` in `utils.R`, config passed as `cfg`).

## Design principles the code follows

The pipeline is written to established AI-usability principles for command-line
tools, so the code is easy for both people and agents to run, compose, and parse
(reference: databio's CLI design principles,
<https://github.com/databio/lab.databio.org/discussions/71>).

- **Machine-readable errors:** every fatal error goes through `emit_error()` → a JSON
  object on **stderr** naming the problem and fix, with a non-zero exit. No bare
  `stop()` in pipeline code.
- **stdout is data, stderr is logs:** `log_msg()` writes to stderr; outputs and
  provenance are files, never printed to stdout.
- **Config interchangeability:** `--config <path>` via `parse_args()`; `load_config()`
  in `utils.R` validates required keys; config is passed as `cfg`, never a global.
- **Composable steps:** `--step weather|prices|ipc` runs one source; omitted runs all.
  The three sources are independent, so a single orchestrator with step selection is
  used rather than a chained multi-script runner.
- **Deterministic output:** every table sorted on stable keys; no timestamps or hashes
  in filenames (the run time lives inside the manifest).
- **Provenance:** `data/manifest.json` per run — `pipeline_version`, `generated_at`,
  and per table `{name, source, rows}` — rewritten after each source.
- **utils conventions:** `%||%` and `load_config` in `utils.R`; roxygen `#'`
  docstrings on helpers; error messages say what, why, and how to fix.

## Verification

All AI-written code was executed and its outputs inspected before acceptance. The
weather and price tables were produced and checked; the IPC extractor is validated
against the live API once the author's key is in place.
