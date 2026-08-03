# extract_prices.R — commodity prices (access shock + fertilizer premise).
#
# Source:  World Bank "Pink Sheet" — Commodity Markets Monthly Prices xlsx.
#          Free, no key. https://www.worldbank.org/en/research/commodity-markets
# Serves:  the access-shock half of the project (fertilizer urea/DAP/phosphate,
#          plus staple food prices) and operationalises the ALPS price-spike
#          metric via a rolling z-score computed in R.
# Output:  one row per (month, commodity): price, ALPS-style z-score and band.
#
# Depends on: utils.R (download_file, log_msg), transform.R (price_anomaly_z, alps_label).
# Config is passed in as `cfg` (no global).

suppressPackageStartupMessages({
  library(readxl)
  library(dplyr)
  library(tidyr)
  library(lubridate)
})

# The direct xlsx URL carries a content hash that the World Bank re-generates
# whenever they update the file, so we DISCOVER the current link from the
# commodity-markets page each run (cfg$pink_sheet_page) and fall back to a
# last-known URL (cfg$pink_sheet_fallback) if that fails.

# Commodities we keep (matched case-insensitively against the sheet headers).
# Kept local because these patterns are tightly coupled to the Pink Sheet layout.
# label = the clean name we expose to Tableau; pattern = regex to find the column.
PRICE_COMMODITIES <- tibble::tribble(
  ~label,            ~pattern,          ~group,
  "Urea",            "^Urea",            "Fertilizer",
  "DAP",             "^DAP",             "Fertilizer",
  "Phosphate rock",  "^Phosphate rock",  "Fertilizer",
  "Potassium chloride", "^Potassium chloride", "Fertilizer",
  "Maize",           "^Maize",           "Food staple",
  "Rice (Thai 5%)",  "^Rice, Thai 5",    "Food staple",
  "Wheat (US HRW)",  "^Wheat, US HRW",   "Food staple"
)

#' Discover the current Pink Sheet xlsx URL from the commodity-markets page
#' (the direct link's content hash changes when they update it); fall back to
#' cfg$pink_sheet_fallback if discovery fails.
discover_pink_sheet_url <- function(cfg) {
  html <- tryCatch(
    paste(readLines(cfg$pink_sheet_page, warn = FALSE), collapse = "\n"),
    error = function(e) ""
  )
  hit <- regmatches(html, regexpr("https://[^\"' ]*CMO-Historical-Data-Monthly\\.xlsx", html))
  if (length(hit) == 1 && nzchar(hit)) {
    log_msg(sprintf("  discovered Pink Sheet URL: %s", hit))
    return(hit)
  }
  log_msg("  could not discover Pink Sheet URL; using fallback")
  cfg$pink_sheet_fallback
}

#' extract_prices(): download, parse the "Monthly Prices" sheet, reshape to long,
#' keep our commodities and the most recent cfg$price_months_kept months, add the
#' ALPS-style anomaly. Returns the table with a `source_url` attribute.
extract_prices <- function(cfg) {
  url  <- discover_pink_sheet_url(cfg)
  dest <- tempfile(fileext = ".xlsx")
  download_file(url, dest)

  # Sheet layout: 4 title rows, then a commodity-name row, a units row, then data.
  raw <- read_excel(dest, sheet = "Monthly Prices", skip = 4,
                    col_names = FALSE, .name_repair = "minimal")
  names_row <- as.character(unlist(raw[1, ]))
  units_row <- as.character(unlist(raw[2, ]))
  data <- raw[-c(1, 2), ]

  colnames(data) <- ifelse(is.na(names_row) | names_row == "",
                           paste0("V", seq_along(names_row)), names_row)
  colnames(data)[1] <- "month_code"      # e.g. "1960M01"

  # Match each wanted commodity to exactly one column; log and skip if missing
  # (never silently drop a requested series).
  keep <- list()
  for (i in seq_len(nrow(PRICE_COMMODITIES))) {
    com <- PRICE_COMMODITIES[i, ]
    col <- grep(com$pattern, colnames(data), ignore.case = TRUE, value = TRUE)
    if (length(col) == 0) {
      log_msg(sprintf("  WARNING: commodity '%s' not found in Pink Sheet", com$label))
      next
    }
    col <- col[1]
    unit <- units_row[which(colnames(data) == col)][1]
    keep[[com$label]] <- tibble(
      month_code = data$month_code,
      commodity  = com$label,
      group      = com$group,
      unit       = unit,
      price      = suppressWarnings(as.numeric(data[[col]]))
    )
  }

  long <- bind_rows(keep) |>
    filter(!is.na(month_code), grepl("^[0-9]{4}M[0-9]{2}$", month_code)) |>
    mutate(month = ymd(paste0(sub("M", "-", month_code), "-01"))) |>
    filter(!is.na(price)) |>
    arrange(commodity, month)

  # ALPS-style anomaly on the full history (back to 1960 for most series), then
  # trim to recent months for output — so the 5-year baseline costs no coverage.
  long <- long |>
    group_by(commodity) |>
    mutate(
      price_zscore = price_anomaly_z(price, month,
                                     window        = cfg$price_baseline_months,
                                     deseasonalize = isTRUE(cfg$price_deseasonalize)),
      alps_band    = as.character(alps_label(price_zscore))
    ) |>
    ungroup()

  cutoff <- max(long$month) %m-% months(cfg$price_months_kept - 1)
  out <- long |>
    filter(month >= cutoff) |>
    select(month, commodity, group, unit, price, price_zscore, alps_band)

  # An unlabelled band renders as a blank swatch in Tableau, which reads as
  # "fine" rather than "unknown". Never ship one silently.
  blank <- out |> filter(is.na(alps_band)) |> distinct(commodity) |> pull(commodity)
  if (length(blank) > 0) {
    log_msg(sprintf("  WARNING: no price band for %s (flat or too-short baseline)",
                    paste(blank, collapse = ", ")))
  }

  attr(out, "source_url") <- url
  out
}
