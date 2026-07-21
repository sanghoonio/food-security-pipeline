# run_pipeline.R — the pipeline entry point.
#
# Usage:
#   Rscript scripts/run_pipeline.R --config config.yaml
#   Rscript scripts/run_pipeline.R --config config.yaml --step weather   # one source
#
# Fail-fast: any source failure exits non-zero with a structured error on stderr
# (via emit_error). Sources run weather → prices → hungermap → ipc, so the daily
# variable (weather) is written before any later source could fail. The
# provenance manifest (data/manifest.json) is rewritten after each success, so it
# always describes what is actually on disk. IPC is skipped (not failed) when no
# key is set; hungermap needs no key and always runs.

# --- resolve this script's directory so we can source siblings from any cwd -----
all_args <- commandArgs(trailingOnly = FALSE)
script_path <- sub("^--file=", "", all_args[grep("^--file=", all_args)])
script_dir <- if (length(script_path)) dirname(normalizePath(script_path)) else normalizePath("scripts")

source(file.path(script_dir, "utils.R"))
source(file.path(script_dir, "transform.R"))
source(file.path(script_dir, "extract_weather.R"))
source(file.path(script_dir, "extract_prices.R"))
source(file.path(script_dir, "extract_hungermap.R"))
source(file.path(script_dir, "extract_ipc.R"))

# --- config + args (P2) ---------------------------------------------------------
args <- parse_args()
cfg  <- load_config(args$config_path)
root <- dirname(normalizePath(args$config_path))   # repo root = where config.yaml lives

data_dir <- file.path(root, cfg$data_dir)
dir.create(data_dir, showWarnings = FALSE)
ref <- readr::read_csv(file.path(root, cfg$reference_file), show_col_types = FALSE)

# Registry: step name -> function returning a data frame (with a source_url attr).
# A step may return NULL to mean "skipped, not failed" (IPC when no key is set).
steps <- list(
  weather   = function() extract_weather(ref, cfg),
  prices    = function() extract_prices(cfg),
  hungermap = function() extract_hungermap(ref, cfg),
  ipc       = function() {
    if (Sys.getenv("IPC_API_KEY", "") == "") {
      log_msg("  IPC_API_KEY not set — skipping food_insecurity.csv (other sources still run).")
      return(NULL)
    }
    extract_ipc(cfg)
  }
)
outfile <- list(weather   = "weather_daily.csv",
                prices    = "prices_monthly.csv",
                hungermap = "hungermap.csv",
                ipc       = "food_insecurity.csv")

selected <- if (args$step == "all") names(steps) else args$step
if (!all(selected %in% names(steps))) {
  emit_error("unknown --step", list(got = args$step, valid = c(names(steps), "all")))
}

log_msg("=== food-security pipeline start ===")
manifest_tables <- list()

for (name in selected) {
  log_msg(sprintf("[step] %s", name))
  df <- steps[[name]]()          # emit_error (exit 1) on failure — fail-fast
  if (!is.null(df)) {
    write_table(df, file.path(data_dir, outfile[[name]]))
    manifest_tables[[length(manifest_tables) + 1L]] <- list(
      name   = outfile[[name]],
      source = attr(df, "source_url") %||% NA_character_,
      rows   = nrow(df)
    )
    # Rewrite provenance after each success (P9) so the manifest always matches disk.
    write_manifest(manifest_tables, file.path(data_dir, basename(cfg$manifest_file)),
                   cfg$pipeline_version)
  }
}

log_msg("=== food-security pipeline done ===")
