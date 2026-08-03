# utils.R — shared infrastructure: CLI parsing, config, HTTP, logging, I/O.
#
# No source-specific logic lives here so each extractor stays readable. Conventions
# (see ai-attribution.md): structured errors on stderr (emit_error), logs on stderr
# (log_msg), config passed as `cfg`.

suppressPackageStartupMessages({
  library(yaml)
  library(jsonlite)
  library(httr2)
  library(readr)
})

# Null-coalescing operator.
`%||%` <- function(a, b) if (!is.null(a)) a else b

#' Log a timestamped message to stderr (P1/P8: stdout is data, stderr is logs).
log_msg <- function(msg) {
  message(sprintf("[%s] %s", format(Sys.time(), "%H:%M:%S"), msg))
}

#' Emit a structured JSON error to stderr and exit non-zero (P5).
#' `details` should name the offending value and, where possible, the fix.
emit_error <- function(msg, details = list()) {
  err <- list(
    error = msg,
    details = details,
    timestamp = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z")
  )
  write(jsonlite::toJSON(err, pretty = TRUE, auto_unbox = TRUE, null = "null"), stderr())
  quit(status = 1, save = "no")
}

#' Parse command-line arguments (P2/P3).
#' Expects: --config path/to/config.yaml   --step weather|prices|hungermap|ipc|all
parse_args <- function() {
  args <- commandArgs(trailingOnly = TRUE)
  config_path <- "config.yaml"
  step <- "all"
  i <- 1
  while (i <= length(args)) {
    if (args[i] == "--config" && i < length(args)) {
      config_path <- args[i + 1]; i <- i + 2
    } else if (args[i] == "--step" && i < length(args)) {
      step <- args[i + 1]; i <- i + 2
    } else {
      i <- i + 1
    }
  }
  if (!file.exists(config_path)) {
    emit_error("Config file not found",
               list(path = config_path,
                    fix = "pass --config <path>, or run from the repo root where config.yaml lives"))
  }
  list(config_path = config_path, step = step)
}

#' Load and validate config (P2). Returns the config as a named list (`cfg`).
load_config <- function(path) {
  cfg <- yaml::read_yaml(path)
  required <- c("pipeline_version", "data_dir", "reference_file", "manifest_file",
                "open_meteo_url", "weather_past_days", "weather_forecast_days",
                "anomaly_window_days", "pink_sheet_page", "pink_sheet_fallback",
                "price_months_kept", "price_baseline_months", "price_deseasonalize",
                "ipc_base",
                "hungermap_base")
  missing <- setdiff(required, names(cfg))
  if (length(missing) > 0) {
    emit_error("config.yaml missing required keys",
               list(missing = missing, fix = "add them to config.yaml"))
  }
  cfg
}

#' Read a required environment variable, or emit a structured error (P5).
get_env <- function(name, hint = "") {
  val <- Sys.getenv(name, unset = NA)
  if (is.na(val) || val == "") {
    emit_error(sprintf("environment variable %s is not set", name),
               list(variable = name, fix = hint))
  }
  val
}

#' GET a URL and parse JSON, with retries. Fails hard so a broken source is never
#' written as an empty table.
fetch_json <- function(url, query = list(), headers = list(), max_tries = 4) {
  request(url) |>
    req_url_query(!!!query) |>
    req_headers(!!!headers, .redact = "key") |>
    req_user_agent("food-security-pipeline (github.com/sanghoonio)") |>
    req_retry(max_tries = max_tries, backoff = \(i) 2^i) |>
    req_timeout(60) |>
    req_perform() |>
    resp_body_json(simplifyVector = TRUE)
}

#' Stream a binary file (e.g. the Pink Sheet xlsx) to disk, with retries.
download_file <- function(url, dest, max_tries = 4) {
  request(url) |>
    req_user_agent("food-security-pipeline (github.com/sanghoonio)") |>
    req_retry(max_tries = max_tries, backoff = \(i) 2^i) |>
    req_timeout(120) |>
    req_perform(path = dest)
  invisible(dest)
}

#' Write a CSV and log its shape. Refuses to write a 0-row table (P5): an empty
#' output almost always means an upstream failure we want to surface, not publish.
write_table <- function(df, path) {
  if (nrow(df) == 0) {
    emit_error("refusing to write an empty table",
               list(path = path, cause = "upstream source returned no rows"))
  }
  readr::write_csv(df, path, na = "")
  log_msg(sprintf("wrote %s  (%d rows x %d cols)", path, nrow(df), ncol(df)))
  invisible(path)
}

#' Write the provenance manifest (P9): run timestamp, version, per-table source+rows.
#' `tables` is a list of list(name=, source=, rows=) entries.
write_manifest <- function(tables, path, version) {
  manifest <- list(
    pipeline_version = version,
    generated_at     = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
    tables           = tables
  )
  write(jsonlite::toJSON(manifest, pretty = TRUE, auto_unbox = TRUE, null = "null"), path)
  log_msg(sprintf("wrote %s (provenance for %d tables)", path, length(tables)))
  invisible(path)
}
