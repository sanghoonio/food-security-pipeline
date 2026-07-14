# AI Usage Disclosure

Generative AI — **Anthropic's Claude, via the Claude Code CLI** — was used as a
coding and design assistant for this deliverable. No other AI tool (e.g. ChatGPT)
was used. This document records how it was used and the prompts given, as required.

## How AI was used

- **Architecture design:** deciding the source → storage → Tableau flow, choosing
  HuggingFace + a CSV Web Data Connector over Google Sheets, and mapping each prior
  deliverable's commitments onto concrete tables.
- **Source verification:** probing the live APIs (Open-Meteo, HungerMap, IPC, World
  Bank Pink Sheet) to confirm which are open/key-free and what their responses look
  like, before any code was written.
- **Code authoring:** writing the R ETL scripts, the transformation helpers, and the
  GitHub Actions workflow, then running the pipeline to confirm the output tables.
- **Direction and correction were human:** the choices below were made by the author
  — R for the pipeline, HuggingFace as the store, country-level grain, IPC as the
  food-security source, and including the GitHub Action for automation.

## Prompts (paraphrased from the session)

1. "New assignment: build the data pipelines for the dashboard from prior
   deliverables — a set of tables ready for Tableau, with an automated daily API
   refresh. Init a public git repo `food-security-pipeline`. We're forced to use
   Tableau, so keep the pipeline code simple/readable. Use R. I don't want to use
   Google Docs/Sheets for storage — can a Tableau dashboard read a file from a
   public HuggingFace dataset?" (+ the full assignment instructions)

2. Storage decision: chose **HuggingFace + Web Data Connector** after being shown the
   trade-offs against Google Sheets/Drive and OneDrive.

3. Food-security source: chose the **IPC API with a free key** (most faithful to the
   named primary source) over retrying the flaky HungerMap API.

4. Automation: chose to **include the GitHub Actions daily cron** to satisfy the
   rubric's automated-refresh requirement.

5. On design decisions (comprehension check): "country level is easier to start with
   and finer grain has more missing data"; "the pipeline should be easily runnable
   daily"; and a clarification that the rubric does require an automated daily refresh
   (worth 7 points), which the pipeline — not Tableau — provides.

## Verification

All AI-written code was executed and its outputs inspected before acceptance. The
weather and price tables were produced and checked; the IPC extractor is validated
against the live API once the author's key is in place.
