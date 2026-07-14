# transform.R — pure transformation helpers shared by the extractors.
#
# Contract: every function here is a pure function of its inputs (no I/O, no HTTP).
# Keeping the analytics separate from the fetching makes each step testable and
# keeps the extract_*.R files short.

suppressPackageStartupMessages({
  library(dplyr)
})

# trailing_anomaly(): deviation of each value from the mean of the preceding
# `window` values (same series). Used for the daily weather signal: a simple,
# daily-updating "how far from the recent normal" number. Positive = wetter/
# hotter than the recent trend. NA until a full window is available.
# NOTE: this is a trailing-window deviation, not a multi-decade climatological
# normal (that would need the ERA5 archive). Documented as a limitation.
trailing_anomaly <- function(x, window = 30) {
  n <- length(x)
  out <- rep(NA_real_, n)
  for (i in seq_len(n)) {
    if (i > window) {
      out[i] <- x[i] - mean(x[(i - window):(i - 1)], na.rm = TRUE)
    }
  }
  out
}

# rolling_zscore(): z-score of each value against the preceding `window` values.
# This operationalises the ALPS idea (price abnormally above its recent normal)
# in a simple, transparent way for the commodity-price series.
rolling_zscore <- function(x, window = 12) {
  n <- length(x)
  out <- rep(NA_real_, n)
  for (i in seq_len(n)) {
    if (i > window) {
      w <- x[(i - window):(i - 1)]
      s <- stats::sd(w, na.rm = TRUE)
      out[i] <- if (is.na(s) || s == 0) NA_real_ else (x[i] - mean(w, na.rm = TRUE)) / s
    }
  }
  out
}

# alps_label(): map a z-score to WFP ALPS-style bands so Tableau can colour it.
# Thresholds mirror the ALPS alert phases (Normal / Stress / Alert / Crisis).
alps_label <- function(z) {
  cut(z,
      breaks = c(-Inf, 0.25, 1, 2, Inf),
      labels = c("Normal", "Stress", "Alert", "Crisis"),
      right = FALSE)
}

# classify_trend(): compare a current value to a previous one and label the
# direction. Used for the IPC improving/worsening flag (Q1). `higher_is_worse`
# lets the same helper serve metrics where up is bad (food insecurity) or good.
classify_trend <- function(current, previous, higher_is_worse = TRUE) {
  if (is.na(current) || is.na(previous)) return(NA_character_)
  if (current == previous) return("stable")
  worse <- if (higher_is_worse) current > previous else current < previous
  if (worse) "worsening" else "improving"
}
