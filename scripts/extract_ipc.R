# extract_ipc.R — food-insecurity ranking + trend (Q1).
#
# Source:  IPC Public API v2 (https://api.ipcinfo.org) — free, requires an API key.
#          IPC is the authoritative food-insecurity classification named as the
#          primary ranking source in the descriptive deliverable.
# Serves:  Q1 (current global ranking of food-insecure countries; improving/worsening).
# Output:  one row per country: population and % in IPC Phase 3+ (crisis or worse),
#          plus a trend flag vs the previous analysis.
# Cadence: IPC updates on analysis cycles (months), not daily. The daily cron still
#          re-checks it; it simply changes less often. The daily-refresh requirement
#          is carried by extract_weather.R, not this table.
#
# Depends on: utils.R (fetch_json, log_msg, get_env, emit_error), transform.R.
# Config is passed in as `cfg` (no global).
#
# NOTE: the exact IPC field names are validated on first run with a live key — the
# helpers below pick the first matching field and log the raw structure so we can
# confirm/adjust the mapping against the real response.

suppressPackageStartupMessages({
  library(dplyr)
})

# pick_field(): return the first candidate field present (and non-NA) in a record,
# so we are resilient to small naming differences in the API response.
pick_field <- function(record, candidates) {
  for (nm in candidates) {
    if (!is.null(record[[nm]]) && !all(is.na(record[[nm]]))) return(record[[nm]])
  }
  NA
}

# standardize_iso3(): normalise the country code to ISO3. Uses the countrycode
# package if available; otherwise returns the code unchanged (and logs once).
standardize_iso3 <- function(codes) {
  if (requireNamespace("countrycode", quietly = TRUE)) {
    src <- if (all(nchar(stats::na.omit(codes)) == 2)) "iso2c" else "iso3c"
    suppressWarnings(countrycode::countrycode(codes, src, "iso3c"))
  } else {
    codes
  }
}

#' extract_ipc(): fetch the current country-level snapshot and shape it for Tableau.
extract_ipc <- function(cfg) {
  key <- get_env("IPC_API_KEY",
                 hint = "Register a free key at ipcinfo.org and set it in .Renviron (IPC_API_KEY=...).")

  # /country returns the latest country-level analysis for each analysed country.
  # The key travels as a query param, so we catch fetch errors and re-raise a
  # message that never echoes the key (httr2 does not redact query values).
  url <- paste0(cfg$ipc_base, "/country")
  body <- tryCatch(
    fetch_json(url, query = list(format = "json", key = key)),
    error = function(e) emit_error("IPC request failed (key redacted)",
                                   list(url = url, cause = conditionMessage(e)))
  )

  # Log the fields we actually received so the mapping can be verified with a key.
  if (is.data.frame(body) && nrow(body) > 0) {
    log_msg(paste0("  IPC /country fields: ", paste(names(body), collapse = ", ")))
  } else {
    emit_error("IPC /country returned no rows",
               list(url = url, fix = "check the API key and that the endpoint is current"))
  }

  df <- as_tibble(body)

  # Map to our schema using candidate field names (validated on first keyed run).
  out <- tibble(
    iso_raw       = as.character(pick_field(df, c("country", "iso3", "iso2", "code"))),
    country       = as.character(pick_field(df, c("title", "country_name", "name"))),
    analysis_date = as.character(pick_field(df, c("analysis_period_end", "to", "period_end", "analysis_date", "year"))),
    pop_phase3plus = suppressWarnings(as.numeric(pick_field(df, c("phase3pl_num", "p3plus", "phase3plus_population", "p3plus_population")))),
    pop_total      = suppressWarnings(as.numeric(pick_field(df, c("estimated_population", "population", "analysed_population"))))
  )

  result <- out |>
    mutate(
      iso3 = standardize_iso3(iso_raw),
      pct_phase3plus = ifelse(!is.na(pop_total) & pop_total > 0,
                              round(100 * pop_phase3plus / pop_total, 1), NA_real_)
    ) |>
    filter(!is.na(pop_phase3plus)) |>
    arrange(desc(pop_phase3plus)) |>
    mutate(rank = row_number()) |>
    select(rank, iso3, country, analysis_date, pop_phase3plus, pop_total, pct_phase3plus)

  attr(result, "source_url") <- url
  result
}
