# extract_hungermap.R — food-insecurity ranking from WFP HungerMap LIVE (Q1).
#
# Source:  WFP HungerMap LIVE public API (https://api.hungermapdata.org) — free,
#          no key. Fills the ranking role while the IPC API key is pending; the
#          two tables coexist (this one always publishes, IPC when keyed).
# Serves:  Q1 (current global ranking of food-insecure countries).
# Output:  one row per covered reference country: population and % with
#          insufficient food consumption (FCS), the estimate's date, and whether
#          it comes from a survey or a model prediction.
# Cadence: continuous — WFP serves the latest estimate per country, but estimate
#          dates vary by country (surface analysis_date in the dashboard). The
#          daily-refresh requirement is carried by extract_weather.R.
#
# NOTE: FCS "insufficient food consumption" is a different (survey/model) metric
# than IPC Phase 3+ — the two tables are complementary, not interchangeable, and
# must be labelled distinctly in the dashboard.
#
# Depends on: utils.R (fetch_json, log_msg, emit_error).
# Config is passed in as `cfg` (no global).

suppressPackageStartupMessages({
  library(dplyr)
})

#' extract_hungermap(): fetch the latest FCS estimate for each reference country.
#' Countries HungerMap does not cover (404/no data) are skipped with a log line,
#' not failed: partial coverage is expected for this source.
extract_hungermap <- function(ref, cfg) {
  base <- sub("/$", "", cfg$hungermap_base)

  fetch_one <- function(iso3) {
    body <- tryCatch(
      fetch_json(sprintf("%s/foodsecurity/country/%s", base, iso3)),
      error = function(e) NULL
    )
    fcs <- body$body$metrics$fcs
    if (is.null(fcs) || is.null(fcs$people)) return(NULL)
    tibble(
      iso3 = iso3,
      country = as.character(body$body$country$name %||% NA_character_),
      analysis_date = as.character(body$body$date %||% NA_character_),
      data_type = as.character(body$body$dataType %||% NA_character_),
      pop_insufficient_food = as.numeric(fcs$people),
      pct_insufficient_food = round(100 * as.numeric(fcs$prevalence), 1)
    )
  }

  rows <- lapply(ref$iso3, fetch_one)
  covered <- dplyr::bind_rows(rows)
  skipped <- setdiff(ref$iso3, covered$iso3)
  if (length(skipped) > 0) {
    log_msg(sprintf("  HungerMap: no data for %d/%d reference countries (%s) — skipped.",
                    length(skipped), nrow(ref), paste(skipped, collapse = ", ")))
  }
  if (nrow(covered) == 0) {
    emit_error("HungerMap returned no data for any reference country",
               list(url = base, fix = "check the API is up and the endpoint path is current"))
  }

  result <- covered |>
    arrange(desc(pop_insufficient_food)) |>
    mutate(rank = row_number()) |>
    select(rank, iso3, country, analysis_date, data_type,
           pop_insufficient_food, pct_insufficient_food)

  attr(result, "source_url") <- base
  result
}
